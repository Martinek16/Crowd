#!/usr/bin/env bash
#
# Writes DSP config to prod with the SERVICE-ROLE key, never the anon key.
#
#   tools/cfg_write.sh version 1.6.7 '{"bp_tempo_hold": 1}'      # dsp_version_config row
#   tools/cfg_write.sh v2 8 '{"bpm_range_min": 80, "evidence_gate": 0}'   # dsp_config.params
#   tools/cfg_write.sh show                                      # print both, change nothing
#   tools/cfg_write.sh check                                     # row for pubspec's version?
#   tools/cfg_write.sh release                                   # create it by copying the newest
#
# WHERE THE KEY COMES FROM, and nowhere else:
#
#   $SUPABASE_SERVICE_ROLE_KEY, taken from the environment. If it is not set,
#   this script sources ./.env.local — which is untracked (`.gitignore` already
#   covers `.env`, `.env.*` and `*.env`) and must never be committed, never be
#   pasted into a dart_define, and never reach an APK. `dart_defines/prod.json`
#   stays anon-only: that file is compiled into the binary.
#
#   .env.local looks like this, and nothing else belongs in it:
#       SUPABASE_SERVICE_ROLE_KEY=eyJ...   # Project settings -> API -> service_role
#
# The key is never echoed. Only the decoded JWT ROLE is printed, so a wrong key
# fails loudly instead of silently writing nothing (an anon PATCH on a table it
# cannot write returns HTTP 200 with an empty array — it looks like success,
# which is how an hour went missing on 2026-09-28).
set -euo pipefail
cd "$(dirname "$0")/.."

URL=$(python -c "import json;print(json.load(open('dart_defines/prod.json'))['SUPABASE_URL'])")

if [ -z "${SUPABASE_SERVICE_ROLE_KEY:-}" ] && [ -f .env.local ]; then
  set -a; . ./.env.local; set +a
fi
KEY=${SUPABASE_SERVICE_ROLE_KEY:-}
if [ -z "$KEY" ]; then
  echo "SUPABASE_SERVICE_ROLE_KEY is not set and .env.local has none." >&2
  echo "Supabase dashboard -> Project settings -> API -> service_role." >&2
  exit 1
fi

role=$(python - "$KEY" <<'PY'
import base64, json, sys
try:
    p = sys.argv[1].split('.')[1]
    p += '=' * (-len(p) % 4)
    print(json.loads(base64.urlsafe_b64decode(p)).get('role', '?'))
except Exception:
    print('unreadable')
PY
)
if [ "$role" != "service_role" ]; then
  echo "refusing: the key in SUPABASE_SERVICE_ROLE_KEY has role '$role', not service_role." >&2
  echo "An anon key cannot write config and fails silently — that is the bug this guards." >&2
  exit 1
fi

api() { curl -s -H "apikey: $KEY" -H "Authorization: Bearer $KEY" "$@"; }

case "${1:-show}" in
  show)
    echo "dsp_config (v2, first active row by id desc wins):"
    api "$URL/rest/v1/dsp_config?select=id,min_app_version,active,rollout_pct,params&order=id.desc"
    echo
    echo "dsp_version_config rows:"
    api "$URL/rest/v1/dsp_version_config?select=app_version,first_seen_at&order=app_version.desc"
    echo
    ;;
  version)
    ver=${2:?usage: cfg_write.sh version <app_version> <json>}
    body=${3:?usage: cfg_write.sh version <app_version> <json>}
    printf '%s' "$body" > /tmp/cfg_body.json
    api -X PATCH "$URL/rest/v1/dsp_version_config?app_version=eq.$ver" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @/tmp/cfg_body.json
    rm -f /tmp/cfg_body.json
    echo
    ;;
  v2)
    id=${2:?usage: cfg_write.sh v2 <row id> <params json>}
    body=${3:?usage: cfg_write.sh v2 <row id> <params json>}
    # The whole params object is replaced, not merged — the app takes the first
    # matching row's params as a unit, so a partial write silently drops keys.
    python - "$body" > /tmp/cfg_body.json <<'PY'
import json, sys
print(json.dumps({'params': json.loads(sys.argv[1])}))
PY
    api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @/tmp/cfg_body.json
    rm -f /tmp/cfg_body.json
    echo
    ;;
  check)
    # Read-only guard for the release checklist. The app stopped creating its own
    # row on 2026-09-28, so a version with no row runs on Dart defaults and every
    # flag in the table is silently off — the "wrong config row" failure, which
    # looks like a DSP regression and is not one.
    ver=$(grep -m1 '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
    n=$(api "$URL/rest/v1/dsp_version_config?app_version=eq.$ver&select=app_version" \
        | python -c 'import sys,json;print(len(json.load(sys.stdin)))')
    if [ "$n" = "1" ]; then
      echo "OK: dsp_version_config has a row for $ver"
    else
      echo "MISSING: no dsp_version_config row for $ver — run: tools/cfg_write.sh release" >&2
      exit 1
    fi
    ;;
  release)
    # Copy the newest existing row onto pubspec's version. A copy, not a row of
    # defaults: every flag the fleet is running stays running. That is the
    # opposite of what the app's old upsert did — it wrote the Dart default of
    # every column it named over hand-tuned values, on every session start.
    ver=$(grep -m1 '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
    existing=$(api "$URL/rest/v1/dsp_version_config?app_version=eq.$ver&select=app_version" \
        | python -c 'import sys,json;print(len(json.load(sys.stdin)))')
    if [ "$existing" != "0" ]; then
      echo "dsp_version_config already has a row for $ver — nothing to do"
      exit 0
    fi
    api "$URL/rest/v1/dsp_version_config?select=*&order=first_seen_at.desc&limit=1" \
      > /tmp/cfg_src.json
    python tools/cfg_copy_row.py "$ver" < /tmp/cfg_src.json > /tmp/cfg_new.json
    echo "copying config onto $ver ..."
    api -X POST "$URL/rest/v1/dsp_version_config" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @/tmp/cfg_new.json \
      | python -c 'import sys,json;r=json.load(sys.stdin);print("created row for",r[0]["app_version"]) if isinstance(r,list) and r else print("FAILED:",json.dumps(r))'
    rm -f /tmp/cfg_src.json /tmp/cfg_new.json
    ;;
  *)
    echo "usage: cfg_write.sh show | check | release | version <ver> <json> | v2 <id> <params json>" >&2
    exit 1
    ;;
esac

#!/usr/bin/env bash
#
# Writes DSP config to prod with the SERVICE-ROLE key, never the anon key.
#
#   tools/cfg_write.sh set showlog_enabled=1 se_audio_clock=0   # merge keys into the live v2 row
#   tools/cfg_write.sh v2 10 '{...complete params...}'          # replace a v2 row's params
#   tools/cfg_write.sh show                                      # print both tables, change nothing
#   tools/cfg_write.sh check                                     # complete v2 row for pubspec's version?
#
# ONE TABLE (2026-09-30): `dsp_config` (v2) is the single source of truth. The
# live row carries the COMPLETE config plus `cfg_source_v2_only` = 1, and builds
# that know the switch never read `dsp_version_config`. That table is frozen:
# `version` refuses to write it. A new app version needs nothing — the row
# applies to every version >= its min_app_version; a version that must differ
# gets a new row (copy the params, change them, higher min_app_version).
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
KEY=$(printf '%s' "${SUPABASE_SERVICE_ROLE_KEY:-}" | tr -d '\r')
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
    echo "refusing: dsp_version_config is frozen since 2026-09-30 (one config table)." >&2
    echo "Use: tools/cfg_write.sh set key=value ...  (writes the live dsp_config row)" >&2
    exit 1
    ;;
  set)
    shift
    [ $# -gt 0 ] || { echo "usage: cfg_write.sh set key=value [key=value ...]" >&2; exit 1; }
    ver=$(grep -m1 '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
    mkdir -p scratch
    api "$URL/rest/v1/dsp_config?select=id,min_app_version,active,rollout_pct,schema_version,params&order=id.desc" \
      > scratch/cfg_rows.json
    # The row the app picks for pubspec's version (DspConfigV2.selectParams), its
    # params merged with the given keys, written back whole.
    python - "$ver" "$@" > scratch/cfg_body.json <<'PY'
import json, sys
ver, pairs = sys.argv[1], sys.argv[2:]
sv = lambda v: [int(x) if x.isdigit() else 0 for x in v.split('+')[0].split('.')]
rows = json.load(open('scratch/cfg_rows.json', encoding='utf-8'))
row = next(r for r in rows if r['active'] and (r['schema_version'] or 0) <= 1
           and sv(ver) >= sv(r['min_app_version'] or '0') and (r['rollout_pct'] or 100) >= 100)
if not float(row['params'].get('cfg_source_v2_only') or 0) >= 0.5:
    sys.exit(f"row {row['id']} is not a complete single-table row (no cfg_source_v2_only)")
p = dict(row['params'])
for kv in pairs:
    k, v = kv.split('=', 1)
    p[k] = json.loads(v)
print(json.dumps({'id': row['id'], 'body': {'params': p}}))
PY
    id=$(python -c 'import json;print(json.load(open("scratch/cfg_body.json"))["id"])')
    python -c 'import json;print(json.dumps(json.load(open("scratch/cfg_body.json"))["body"]))' > scratch/cfg_patch.json
    api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @scratch/cfg_patch.json \
      | python -c 'import sys,json;r=json.load(sys.stdin);print("updated dsp_config row",r[0]["id"]) if isinstance(r,list) and r else print("FAILED:",json.dumps(r))'
    rm -f scratch/cfg_rows.json scratch/cfg_body.json scratch/cfg_patch.json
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
    # Read-only guard for the release checklist: the row pubspec's version will
    # read must be a complete single-table row, or the build runs on a partial
    # config — the "wrong config row" failure, which looks like a DSP regression.
    # A new version needs no new row: the live one applies to every version >= its
    # min_app_version.
    ver=$(grep -m1 '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
    python tools/eval/pull_config.py "$ver" >/dev/null
    python - "$ver" <<'PY'
import json, sys
d = json.load(open(f"tools/eval/config/{sys.argv[1]}.json"))
if not d["v2_only"]:
    sys.exit(f"MISSING: no complete dsp_config row (cfg_source_v2_only) applies to {sys.argv[1]}")
print(f"OK: dsp_config row {d['dsp_config_v2']['id']} carries the complete config for {sys.argv[1]} ({len(d['merged'])} keys)")
PY
    ;;
  release)
    echo "nothing to do: with one config table a new version reads the live dsp_config row." >&2
    echo "Run: tools/cfg_write.sh check" >&2
    ;;
  *)
    echo "usage: cfg_write.sh show | check | set k=v ... | v2 <id> <params json>" >&2
    exit 1
    ;;
esac

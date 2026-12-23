#!/usr/bin/env bash
#
# Writes DSP config to prod with the SERVICE-ROLE key, never the anon key.
#
#   tools/cfg_write.sh set showlog_enabled=1 se_audio_clock=0   # append a new active v2 row + deactivate prior
#   tools/cfg_write.sh rollback                                  # reactivate prior complete v2 row for version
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
# From build 190 on that can be a build: min_app_version `1.0.0.190`, with a DOT;
# builds up to 189 skip such a row (with a plus they would take it).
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

api() { curl -sS -H "apikey: $KEY" -H "Authorization: Bearer $KEY" "$@"; }
trap 'rm -f scratch/cfg_rows.json scratch/cfg_insert.json scratch/cfg_new.json scratch/cfg_rb.json scratch/cfg_body.json' EXIT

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
    ver=$(sed -nE 's/^version: *([0-9.+]+).*/\1/p' pubspec.yaml)
    mkdir -p scratch
    api "$URL/rest/v1/dsp_config?select=id,min_app_version,active,rollout_pct,schema_version,params&order=id.desc" \
      > scratch/cfg_rows.json
    # Append-only write: validate WCAG safety bounds locally, insert a new
    # active dsp_config row, and only then deactivate the previous row so every
    # fleet change leaves an immutable rollback target.
    python - "$ver" "$@" > scratch/cfg_insert.json <<'PY'
import json, sys
ver, pairs = sys.argv[1], sys.argv[2:]
sv = lambda v: [int(x) if x.isdigit() else 0 for x in v.replace('+', '.').split('.')]
rows = json.load(open('scratch/cfg_rows.json', encoding='utf-8'))
rows.sort(key=lambda r: (sv(r['min_app_version'] or '0'), r['id']), reverse=True)  # as the app picks
row = next(r for r in rows if r['active'] and (r['schema_version'] or 0) <= 1
           and sv(ver) >= sv(r['min_app_version'] or '0') and (r['rollout_pct'] or 100) >= 100)
if not float(row['params'].get('cfg_source_v2_only') or 0) >= 0.5:
    sys.exit(f"row {row['id']} is not a complete single-table row (no cfg_source_v2_only)")
p = dict(row['params'])
for kv in pairs:
    if '=' not in kv:
        sys.exit(f"invalid key=value argument: {kv}")
    k, v = kv.split('=', 1)
    p[k] = json.loads(v)
# Hard WCAG MS-08 validation before remote publish:
def req_num(key):
    v = p[key]
    if isinstance(v, bool) or not isinstance(v, (int, float)) or not __import__('math').isfinite(float(v)):
        sys.exit(f"refusing: {key}={v!r} must be a finite number")
    return float(v)
if 'fl_max_per_s' in p:
    v = req_num('fl_max_per_s')
    if v <= 0 or v > 3:
        sys.exit(f"refusing: fl_max_per_s={v} outside WCAG (0, 3]")
if 'fl_delta_l' in p:
    v = req_num('fl_delta_l')
    if v < 0 or v > 0.10 + 1e-9:
        sys.exit(f"refusing: fl_delta_l={v} outside WCAG [0, 0.10]")
if 'fe_min_toggle_gap_ms' in p:
    v = req_num('fe_min_toggle_gap_ms')
    if v < 334:
        sys.exit(f"refusing: fe_min_toggle_gap_ms={v} below 334ms floor")
new_row = {
    'min_app_version': row.get('min_app_version'),
    'schema_version': row.get('schema_version') or 1,
    'rollout_pct': row.get('rollout_pct') or 100,
    'active': True,
    'params': p,
    'note': f"append from row {row['id']}: {' '.join(pairs)}"[:240],
}
print(json.dumps({'old_id': row['id'], 'new_row': new_row}))
PY
    old_id=$(python -c 'import json;print(json.load(open("scratch/cfg_insert.json"))["old_id"])')
    python -c 'import json;print(json.dumps(json.load(open("scratch/cfg_insert.json"))["new_row"]))' > scratch/cfg_new.json
    new_resp=$(api -X POST "$URL/rest/v1/dsp_config" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @scratch/cfg_new.json)
    new_id=$(printf '%s' "$new_resp" | python -c 'import sys,json;r=json.load(sys.stdin);print(r[0]["id"]) if isinstance(r,list) and r else sys.exit("FAILED POST: "+json.dumps(r))')
    api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$old_id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      -d '{"active":false}' \
      | python -c "import sys,json;r=json.load(sys.stdin);print('appended dsp_config row $new_id (deactivated row $old_id)') if isinstance(r,list) and r else sys.exit('FAILED DEACTIVATE: '+json.dumps(r))"
    ;;
  rollback)
    ver=$(sed -nE 's/^version: *([0-9.+]+).*/\1/p' pubspec.yaml)
    mkdir -p scratch
    api "$URL/rest/v1/dsp_config?select=id,min_app_version,active,rollout_pct,schema_version,params&order=id.desc" \
      > scratch/cfg_rows.json
    python - "$ver" > scratch/cfg_rb.json <<'PY'
import json, sys
ver = sys.argv[1]
sv = lambda v: [int(x) if x.isdigit() else 0 for x in v.replace('+', '.').split('.')]
rows = json.load(open('scratch/cfg_rows.json', encoding='utf-8'))
rows.sort(key=lambda r: (sv(r['min_app_version'] or '0'), r['id']), reverse=True)  # as the app picks
curr = next(r for r in rows if r['active'] and (r['schema_version'] or 0) <= 1
            and sv(ver) >= sv(r['min_app_version'] or '0') and (r['rollout_pct'] or 100) >= 100)
prev = next((r for r in rows if not r['active'] and r['id'] < curr['id']
             and (r.get('min_app_version') or '') == (curr.get('min_app_version') or '')
             and float((r.get('params') or {}).get('cfg_source_v2_only') or 0) >= 0.5), None)
if prev is None:
    sys.exit(f"no prior inactive complete dsp_config row before row {curr['id']}")
print(json.dumps({'curr_id': curr['id'], 'prev_id': prev['id']}))
PY
    curr_id=$(python -c 'import json;print(json.load(open("scratch/cfg_rb.json"))["curr_id"])')
    prev_id=$(python -c 'import json;print(json.load(open("scratch/cfg_rb.json"))["prev_id"])')
    react_resp=$(api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$prev_id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      -d '{"active":true}')
    printf '%s' "$react_resp" \
      | python -c "import sys,json;r=json.load(sys.stdin);sys.exit(0) if isinstance(r,list) and len(r)==1 and r[0].get('active') is True else sys.exit('FAILED REACTIVATE: '+json.dumps(r))"
    api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$curr_id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      -d '{"active":false}' \
      | python -c "import sys,json;r=json.load(sys.stdin);print('rolled back dsp_config row $curr_id -> $prev_id') if isinstance(r,list) and r else sys.exit('FAILED ROLLBACK: '+json.dumps(r))"
    ;;
  v2)
    id=${2:?usage: cfg_write.sh v2 <row id> <params json>}
    body=${3:?usage: cfg_write.sh v2 <row id> <params json>}
    mkdir -p scratch
    # The whole params object is replaced, not merged — the app takes the first
    # matching row's params as a unit, so a partial write silently drops keys.
    python - "$body" > scratch/cfg_body.json <<'PY'
import json, math, sys
p = json.loads(sys.argv[1])
def req_num(key):
    v = p[key]
    if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(float(v)):
        sys.exit(f"refusing: {key}={v!r} must be a finite number")
    return float(v)
if 'fl_max_per_s' in p:
    v = req_num('fl_max_per_s')
    if v <= 0 or v > 3:
        sys.exit(f"refusing: fl_max_per_s={v} outside WCAG (0, 3]")
if 'fl_delta_l' in p:
    v = req_num('fl_delta_l')
    if v < 0 or v > 0.10 + 1e-9:
        sys.exit(f"refusing: fl_delta_l={v} outside WCAG [0, 0.10]")
if 'fe_min_toggle_gap_ms' in p:
    v = req_num('fe_min_toggle_gap_ms')
    if v < 334:
        sys.exit(f"refusing: fe_min_toggle_gap_ms={v} below 334ms floor")
print(json.dumps({'params': p}))
PY
    api -X PATCH "$URL/rest/v1/dsp_config?id=eq.$id" \
      -H "Content-Type: application/json" -H "Prefer: return=representation" \
      --data-binary @scratch/cfg_body.json
    echo
    ;;
  check)
    # Read-only guard for the release checklist: the row pubspec's version will
    # read must be a complete single-table row, or the build runs on a partial
    # config — the "wrong config row" failure, which looks like a DSP regression.
    # A new version needs no new row: the live one applies to every version >= its
    # min_app_version.
    ver=$(sed -nE 's/^version: *([0-9.+]+).*/\1/p' pubspec.yaml)
    python tools/eval/pull_config.py "$ver" >/dev/null
    python - "$ver" <<'PY'
import json, sys
d = json.load(open(f"tools/eval/config/{sys.argv[1].split('+')[0]}.json"))
if not d["v2_only"]:
    sys.exit(f"MISSING: no complete dsp_config row (cfg_source_v2_only) applies to {sys.argv[1]}")
print(f"OK: dsp_config row {d['dsp_config_v2']['id']} carries the complete config for {sys.argv[1]} ({len(d['merged'])} keys)")
# A fresh install without internet runs the bundled copy: it must not drift.
bundled = json.load(open("assets/dsp_config_default.json"))
skip = ("alt_", "tel_", "efx_tel_", "showlog_")  # A/B and logging only
# The row keeps the model's old key names for builds up to 189 (issue-174).
new = lambda k: k.replace("native_btl_", "native_bml_").replace("btl_", "bml_")
live = {new(k): v for k, v in d["merged"].items() if not k.startswith(skip)}
drift = sorted(k for k in live if bundled.get(k) != live[k])
if drift:
    print(f"WARNING: assets/dsp_config_default.json differs from the row in {len(drift)} keys:")
    for k in drift:
        print(f"  {k}: bundled={bundled.get(k, 'missing')} live={live[k]}")
PY
    ;;
  release)
    echo "nothing to do: with one config table a new version reads the live dsp_config row." >&2
    echo "Run: tools/cfg_write.sh check" >&2
    ;;
  *)
    echo "usage: cfg_write.sh show | check | set k=v ... | rollback | v2 <id> <params json>" >&2
    exit 1
    ;;
esac

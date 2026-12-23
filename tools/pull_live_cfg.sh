#!/usr/bin/env bash
#
# Writes tools/results/live_cfg.txt from the live dsp_version_config row of
# <version> (default: pubspec's), with the active dsp_config v2 rows merged on
# top (v2 wins, as in the app). Numeric keys only, `key=value` per line — the
# format replay_show.dart and the probe marker read.
#
#   tools/pull_live_cfg.sh [1.6.7]
set -euo pipefail
cd "$(dirname "$0")/.."
full=${1:-$(sed -nE 's/^version: *([0-9.+]+).*/\1/p' pubspec.yaml)}
ver=${full%%+*}
key=$(python -c "import json;print(json.load(open('dart_defines/prod.json'))['SUPABASE_KEY'])")
url=$(python -c "import json;print(json.load(open('dart_defines/prod.json'))['SUPABASE_URL'])")
mkdir -p tools/results
curl -s "$url/rest/v1/dsp_version_config?app_version=eq.$ver&select=*" \
  -H "apikey: $key" -H "Authorization: Bearer $key" > tools/results/.row.json
curl -s "$url/rest/v1/dsp_config?active=eq.true&select=min_app_version,params" \
  -H "apikey: $key" -H "Authorization: Bearer $key" > tools/results/.v2.json
python - "$full" <<'PY'
import json, sys
ver = tuple(int(x) for x in sys.argv[1].replace('+', '.').split('.'))
row = json.load(open('tools/results/.row.json'))
if not row:
    sys.exit('no dsp_version_config row for that version')
cfg = {k: v for k, v in row[0].items()
       if isinstance(v, (int, float)) and not isinstance(v, bool)}
for r in json.load(open('tools/results/.v2.json')):
    mv = tuple(int(x) for x in (r.get('min_app_version') or '0.0.0').split('.'))
    if mv <= ver:
        cfg.update({k: v for k, v in (r.get('params') or {}).items()
                    if isinstance(v, (int, float)) and not isinstance(v, bool)})
with open('tools/results/live_cfg.txt', 'w') as f:
    for k in sorted(cfg):
        f.write(f'{k}={cfg[k]}\n')
print(f'tools/results/live_cfg.txt: {len(cfg)} keys for {sys.argv[1]}')
PY
rm -f tools/results/.row.json tools/results/.v2.json

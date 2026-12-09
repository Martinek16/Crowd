#!/usr/bin/env bash
#
# In-session A/B for builds WITHOUT `alt_*` (1.0.0+151 and older), work/issue-92.md.
#
# The phone re-reads the live dsp_config row every `cfg_refresh_min` minutes. This script
# flips that row between A (the row as it is) and B (the row + --b overrides) every
# --block-min minutes, so one evening session on one phone carries both arms on the same
# music. Builds with `alt_period_min` / `alt_b` (1.0.0+152) do this on the phone instead.
#
#   tools/cfg_ab_flip.sh --b bph_no_stale_jump=1 --b bank_veto_cooldown_ms=10000 --dry-run
#   tools/cfg_ab_flip.sh --b calm_energy_thresh=0.2 --block-min 10 --refresh-min 2 --hours 3
#
# Writes go through tools/cfg_write.sh (service key from ./.env.local, never echoed), in
# place on the active row (`v2 <id>`), so no row per flip piles up. On exit — normal end,
# Ctrl-C, kill — the row is written back EXACTLY as it was before the script started.
# The flip times go to eval/ab_flip_<UTC>.log (UTC ISO, epoch ms, arm); the phone picks a
# flip up within --refresh-min, so read each block from refresh-min after its flip.
#
# Run from the main checkout (needs .env.local there): CROWD_ROOT=C:/Crowd/crowd.
# A hard kill on Windows can skip the restore: then run `tools/cfg_ab_flip.sh --restore`.
set -euo pipefail
ROOT=${CROWD_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$ROOT"

block_min=10
refresh_min=2
hours=3
dry=0
overrides=()
while [ $# -gt 0 ]; do
  case "$1" in
    --b) overrides+=("$2"); shift 2 ;;
    --block-min) block_min=$2; shift 2 ;;
    --refresh-min) refresh_min=$2; shift 2 ;;
    --hours) hours=$2; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --restore)
      # After a hard kill (Windows does not always run the trap): the row as it was
      # before the last start, from scratch/ab_arms.json.
      id=$(python -c "import json;print(json.load(open('scratch/ab_arms.json'))['id'])")
      bash tools/cfg_write.sh v2 "$id" "$(python -c "import json;print(json.dumps(json.load(open('scratch/ab_arms.json'))['orig']))")" > /dev/null
      echo "restored row $id"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ ${#overrides[@]} -gt 0 ] || { echo "usage: cfg_ab_flip.sh --b key=value [--b ...] [--block-min 10] [--refresh-min 2] [--hours 3] [--dry-run]" >&2; exit 2; }

mkdir -p scratch eval
bash tools/cfg_write.sh show > scratch/ab_show.txt
stamp=$(date -u +%Y%m%dT%H%M%SZ)
python - "$refresh_min" "$block_min" "${overrides[@]}" <<'PY'
import json, sys
refresh, block, pairs = float(sys.argv[1]), float(sys.argv[2]), sys.argv[3:]
s = open('scratch/ab_show.txt', encoding='utf-8').read()
rows, _ = json.JSONDecoder().raw_decode(s[s.index('['):])
row = next(r for r in rows if r.get('active') and float(r['params'].get('cfg_source_v2_only') or 0) >= 0.5)
if not (1 <= refresh <= 60) or block < 2 * refresh:
    sys.exit(f"refusing: refresh {refresh} min must be 1..60 and block {block} min >= 2 x refresh")
orig = row['params']
a = dict(orig, cfg_refresh_min=refresh)
b = dict(a)
for kv in pairs:
    k, v = kv.split('=', 1)
    v = json.loads(v)
    # Same rule as the app's AltSplit: going back to A must be able to undo B.
    if not isinstance(v, (int, float)) or isinstance(v, bool):
        sys.exit(f"refusing: {k}={v!r} is not a number")
    if not isinstance(a.get(k), (int, float)) or isinstance(a.get(k), bool):
        sys.exit(f"refusing: {k} is not a number in row {row['id']} — A could not undo B. "
                 f"Add it first: tools/cfg_write.sh set {k}=<its Dart default>")
    b[k] = v
json.dump({'id': row['id'], 'orig': orig, 'a': a, 'b': b}, open('scratch/ab_arms.json', 'w', encoding='utf-8'))
print(f"row {row['id']}: A = row + cfg_refresh_min={refresh:g}; B = A + " +
      ", ".join(f"{k}: {a.get(k)} -> {b[k]}" for k in b if b[k] != a.get(k)))
PY

id=$(python -c "import json;print(json.load(open('scratch/ab_arms.json'))['id'])")
arm_json() { python -c "import json,sys;print(json.dumps(json.load(open('scratch/ab_arms.json'))[sys.argv[1]]))" "$1"; }
log="eval/ab_flip_${stamp}.log"
end=$(( $(date +%s) + $(python -c "print(int(float('$hours')*3600))") ))
block_s=$(python -c "print(int(float('$block_min')*60))")

if [ "$dry" = 1 ]; then
  echo "dry run: would alternate A/B on row $id every ${block_min} min for ${hours} h, log $log; nothing written."
  exit 0
fi

restore() {
  trap - EXIT INT TERM
  bash tools/cfg_write.sh v2 "$id" "$(arm_json orig)" > /dev/null && echo "restored row $id to its original params" \
    || echo "RESTORE FAILED — run: tools/cfg_write.sh v2 $id \"\$(python -c \"import json;print(json.dumps(json.load(open('scratch/ab_arms.json'))['orig']))\")\"" >&2
  echo "$(date -u +%FT%TZ) $(date +%s)000 restored" >> "$log"
}
trap restore EXIT INT TERM
echo "started; if this window is killed, restore with: CROWD_ROOT=$ROOT bash $0 --restore"

arm=a
while [ "$(date +%s)" -lt "$end" ]; do
  bash tools/cfg_write.sh v2 "$id" "$(arm_json $arm)" > /dev/null
  echo "$(date -u +%FT%TZ) $(date +%s)000 $arm" | tee -a "$log"
  # sleep in the background + wait: a TERM/INT then runs the restore at once, not after the block
  sleep "$block_s" & wait $! || true
  [ "$arm" = a ] && arm=b || arm=a
done

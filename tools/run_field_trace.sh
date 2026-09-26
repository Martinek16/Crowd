#!/usr/bin/env bash
#
# Pull a field trace from the phone and replay it through the real analyzer +
# SwapEffect with any config arm (2026-09-26).
#
#   adb shell touch /sdcard/Android/data/com.crowd.lightshow/files/trace_on
#   (run the show)
#   tools/run_field_trace.sh <name> [EXTRA k=v,k=v]
#
# The trace files (trace_<n>.jsonl, rotated) are concatenated in index order
# into tools/results/<name>.golden.jsonl, then replayed with the live config
# plus EXTRA; the probe-format result lands in
# tools/results/<name>.show.w0.25.<tag>.jsonl (tag = f + a hash of EXTRA).
# The traces are then removed from the phone so the next session starts clean.
set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
cd "$(dirname "$0")/.."
name=${1:?usage: run_field_trace.sh <name> [EXTRA]}
extra=${2:-}
DEVDIR=/sdcard/Android/data/com.crowd.lightshow/files
if ! command -v adb >/dev/null; then
  PATH="$PATH:$HOME/AppData/Local/Android/Sdk/platform-tools"
fi
tmp=$(mktemp -d)
for f in $(adb shell ls "$DEVDIR" | tr -d '\r' | grep -E '^trace_[0-9]+\.jsonl$' | sort -t_ -k2 -n); do
  adb pull "$DEVDIR/$f" "$tmp/$f" >/dev/null
done
ls "$tmp"/trace_*.jsonl >/dev/null 2>&1 || { echo "no trace files on the device"; exit 1; }
mkdir -p tools/results
ls "$tmp"/trace_*.jsonl | sort -t_ -k2 -n | xargs cat > "tools/results/$name.golden.jsonl"
echo "tools/results/$name.golden.jsonl: $(grep -c '"type":"features"' "tools/results/$name.golden.jsonl") frames"
adb shell "rm -f $DEVDIR/trace_*.jsonl"
tag=".f$(printf '%s' "$extra" | cksum | cut -c1-6)"
ARMS=0.25 SIGNALS="$name" TAG="$tag" EXTRA="$extra" flutter test tools/replay_show.dart
echo "replay: tools/results/$name.show.w0.25$tag.jsonl"

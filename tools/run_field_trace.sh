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
# (and, since 2026-09-26, the native audio audio_<n>.pcm is pulled and turned
# into tools/results/<name>.wav for tools/native_sim.dart WAV=…)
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
# adb.exe on Windows cannot resolve an MSYS path like /tmp/..., and path
# conversion is off above (it would mangle the device paths).
host_tmp=$(cygpath -m "$tmp" 2>/dev/null || echo "$tmp")
for f in $(adb shell ls "$DEVDIR" | tr -d '\r' | grep -E '^trace_[0-9]+\.jsonl$' | sort -t_ -k2 -n); do
  adb pull "$DEVDIR/$f" "$host_tmp/$f" >/dev/null
done
ls "$tmp"/trace_*.jsonl >/dev/null 2>&1 || { echo "no trace files on the device"; exit 1; }
mkdir -p tools/results
ls "$tmp"/trace_*.jsonl | sort -t_ -k2 -n | xargs cat > "tools/results/$name.golden.jsonl"
echo "tools/results/$name.golden.jsonl: $(grep -c '"type":"features"' "tools/results/$name.golden.jsonl") frames"
# Native audio (AudioTrace, 2026-09-26): audio_<n>.pcm + .json, when armed.
mkdir -p "tools/results/$name.audio"
for f in $(adb shell ls "$DEVDIR" | tr -d '\r' | grep -E '^audio_[0-9]+\.(pcm|json)$'); do
  adb pull "$DEVDIR/$f" "tools/results/$name.audio/$f" >/dev/null
done
if ls "tools/results/$name.audio"/audio_*.pcm >/dev/null 2>&1; then
  dart run tools/field_audio_to_wav.dart "tools/results/$name.audio" "tools/results/$name.wav"
  echo "native replay: WAV=tools/results/$name.wav flutter test tools/native_sim.dart"
fi
adb shell "rm -f $DEVDIR/trace_*.jsonl $DEVDIR/audio_*.pcm $DEVDIR/audio_*.json"
tag=".f$(printf '%s' "$extra" | cksum | cut -c1-6)"
ARMS=0.25 SIGNALS="$name" TAG="$tag" EXTRA="$extra" flutter test tools/replay_show.dart
echo "replay: tools/results/$name.show.w0.25$tag.jsonl"

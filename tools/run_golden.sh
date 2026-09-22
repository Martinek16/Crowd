#!/usr/bin/env bash
#
# Captures a NATIVE golden trace for each signal — the plugin reads the WAV
# itself, so there is no speaker, no room and no microphone — and replays each
# trace through the real Dart AudioAnalyzer offline.
#
#   tools/run_golden.sh                 all signals
#   tools/run_golden.sh b1 b3           only the signals that match
#   tools/run_golden.sh --cfg bc_kick_weight_prelock=0.45
#
# WHY IT IS TWO STAGES. A file run never posts features to Dart
# (AudioReactivePlugin.kt:1368-1374 — "the screen stays dark on purpose"),
# because it is unthrottled and would drive the live pipeline at ~50x speed. So
# an on-device golden run produces a recording of the NATIVE stage and nothing
# else: no clock state, no colour swaps. Stage 2 puts the Dart stage back on top
# of that recording, offline and deterministic, which is the only way to read
# the BeatClock confirmation split (beat_clock.dart:668) at all — it lives on
# AudioAnalyzer and is not on AnalyzedAudio.
#
# What this measures that the microphone sweep cannot: the pipeline with the
# room removed. What it cannot measure: colour swaps, which only exist on the
# live path.

set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

PKG=com.crowd.lightshow
ACTIVITY="$PKG/.MainActivity"
DEVDIR="/sdcard/Android/data/$PKG/files"

cd "$(dirname "$0")/.."
SIGNALS=tools/signals
RESULTS=tools/results

cfg=""
filters=()
while [ $# -gt 0 ]; do
  case "$1" in
    --cfg) cfg="$2"; shift 2 ;;
    *) filters+=("$1"); shift ;;
  esac
done

if ! command -v adb >/dev/null; then
  PATH="$PATH:$HOME/AppData/Local/Android/Sdk/platform-tools"
  command -v adb >/dev/null || { echo "adb not on PATH"; exit 2; }
fi

wavs=()
while IFS= read -r w; do
  if [ ${#filters[@]} -gt 0 ]; then
    keep=0
    for f in "${filters[@]}"; do case "$(basename "$w")" in *"$f"*) keep=1 ;; esac; done
    [ $keep -eq 1 ] || continue
  fi
  wavs+=("$w")
done < <(find "$SIGNALS" -name '*.wav' | sort)
[ ${#wavs[@]} -gt 0 ] || { echo "no WAVs match"; exit 2; }
mkdir -p "$RESULTS"

cleanup() {
  adb shell rm -f "$DEVDIR/golden_in.wav" "$DEVDIR/golden_out.jsonl" \
    /sdcard/golden_ui.xml >/dev/null 2>&1 || true
  adb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  adb shell svc power stayon false >/dev/null 2>&1 || true
  echo "device cleaned: golden_in.wav removed"
}
trap cleanup EXIT INT TERM

# Same two-tap start as run_probe.sh: the capture thread only opens
# golden_in.wav when the show actually starts.
tap_label() {
  local want="$1" xml bounds nums x1 y1 x2 y2
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    sleep 1
    adb shell uiautomator dump /sdcard/golden_ui.xml >/dev/null 2>&1 || continue
    xml=$(adb shell cat /sdcard/golden_ui.xml 2>/dev/null) || continue
    bounds=$(tr '>' '\n' <<<"$xml" \
      | grep -E "content-desc=\"($want)" \
      | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
    [ -n "$bounds" ] || continue
    nums=$(grep -oE '[0-9]+' <<<"$bounds")
    x1=$(sed -n 1p <<<"$nums"); y1=$(sed -n 2p <<<"$nums")
    x2=$(sed -n 3p <<<"$nums"); y2=$(sed -n 4p <<<"$nums")
    adb shell input tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2))
    return 0
  done
  return 1
}

adb shell svc power stayon usb >/dev/null 2>&1 || true

i=0
for wav in "${wavs[@]}"; do
  i=$((i + 1))
  name=$(basename "$wav" .wav)
  bpm=$(cut -d_ -f2 <<<"$name")
  out="$RESULTS/$name.golden.jsonl"
  echo
  echo "── [$i/${#wavs[@]}] $name ──────────────────────────────────────────"

  adb shell am force-stop "$PKG"
  adb shell rm -f "$DEVDIR/golden_out.jsonl" >/dev/null 2>&1 || true
  # push needs the HOST path unconverted off and the DEVICE path converted off,
  # which MSYS cannot do at once — cd to the file and push a bare name.
  (cd "$SIGNALS" && MSYS_NO_PATHCONV=1 adb push "$name.wav" "$DEVDIR/golden_in.wav" >/dev/null)

  adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
  adb shell am start -n "$ACTIVITY" >/dev/null
  tap_label 'Start the Show|Začni šov' || { echo "   tap 1 failed"; continue; }
  tap_label 'Start Light Show|Zaženi svetlobno šov' || { echo "   tap 2 failed"; continue; }

  # 90 s of audio is consumed in under 2 s; 10 s covers a slow start and the
  # BufferedWriter flush on stop.
  sleep 10
  adb shell am force-stop "$PKG"
  sleep 2

  rm -f "$out"
  if ! adb pull "$DEVDIR/golden_out.jsonl" "$out" >/dev/null 2>&1; then
    echo "   no golden_out.jsonl — the file run did not start"
    continue
  fi
  echo "   $out: $(grep -c '"type":"features"' "$out" || true) frames"

  if [ -n "$cfg" ]; then
    dart run tools/replay_clock.dart "$out" --bpm "$bpm" --cfg "$cfg"
  else
    dart run tools/replay_clock.dart "$out" --bpm "$bpm"
  fi
done

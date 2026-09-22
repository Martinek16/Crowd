#!/usr/bin/env bash
#
# Plays every WAV in tools/signals/ out of this machine's speakers, lets the
# phone hear it on its microphone, pulls the beat probe log for each, and prints
# ONE table comparing them.
#
#   tools/run_probe.sh                  capture all signals, then analyse
#   tools/run_probe.sh --analyze-only   re-print the table from tools/results/
#   tools/run_probe.sh a1_128_accent    capture only the signals that match
#   PROBE_ARMS=0,0.12 tools/run_probe.sh b3 c1 n3
#                                       one capture pass per arm, writing
#                                       bc_confirm_window_frac=<arm> into the
#                                       probe marker so the live config row is
#                                       never touched (beat_probe.dart
#                                       readOverrides). Logs get a .w<arm>
#                                       suffix; unset = one pass, no override.
#
# WHY THE SPEAKER AND NOT THE APP'S OWN FILE CAPTURE. golden_in.wav looks like
# the obvious route and cannot work here: in file mode the plugin writes its
# JSONL and deliberately does NOT post features to Dart, because a file run is
# unthrottled and would drive the live pipeline at ~50x speed
# (AudioReactivePlugin.kt:1367). Measured on SM-G780G: 90 s of audio consumed in
# 1.67 s, with the screen dark and the Dart analyzer left at bpm 0. Colour swaps
# only exist on the microphone path, so that is the path this measures.
#
# THE DEVICE CONTRACT: probe_on in the app's own external files dir — writable
# by adb and by the app, by nobody else — makes BeatProbe write probe_out.jsonl
# (lib/core/beat_probe.dart). It is removed when the script finishes, including
# on Ctrl-C. The operator's default audio endpoint and volume are borrowed the
# same way and put back.
#
# BPM comes from the file name (<id>_<bpm>_<label>.wav) — analyze_probe.dart
# requires it, because the kick period alone is ambiguous on b3_124_house.

set -euo pipefail

# Git Bash rewrites an argument that looks like a Unix path into a Windows one,
# so `adb shell cat /sdcard/x` arrives on the phone as `C:/Program Files/...`.
# Every device-side path below is absolute, so the rewrite has to be off.
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

PKG=com.crowd.lightshow
ACTIVITY="$PKG/.MainActivity"
DEVDIR="/sdcard/Android/data/$PKG/files"
# The speaker the phone listens to, and how loud. `audio_win.ps1 list` prints
# the ids. Default is the JBL Flip 6 that sits next to the phone; override for
# another desk rather than editing the file.
SPEAKER_ID=${PROBE_SPEAKER:-'{0.0.0.00000000}.{C67DF9CC-AECC-47FF-8D34-DD5B39D00616}'}
SPEAKER_VOL="${PROBE_VOL:-0.60}"

cd "$(dirname "$0")/.."
SIGNALS=tools/signals
RESULTS=tools/results

analyze_only=0
filters=()
for arg in "$@"; do
  case "$arg" in
    --analyze-only) analyze_only=1 ;;
    -h|--help) sed -n '3,12p' "$0"; exit 0 ;;
    *) filters+=("$arg") ;;
  esac
done

command -v dart >/dev/null || { echo "dart is not on PATH"; exit 2; }

# adb is not on PATH on every machine. Finding it here rather than failing
# later matters: a "command not found" after the first WAV is pushed leaves the
# phone armed with the microphone bypassed.
if ! command -v adb >/dev/null; then
  for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" \
             "$HOME/AppData/Local/Android/Sdk" "$HOME/Library/Android/sdk" \
             "$HOME/Android/Sdk"; do
    [ -n "$sdk" ] || continue
    if [ -x "$sdk/platform-tools/adb" ] || [ -x "$sdk/platform-tools/adb.exe" ]; then
      PATH="$PATH:$sdk/platform-tools"
      break
    fi
  done
  command -v adb >/dev/null || { echo "adb not on PATH (set ANDROID_HOME)"; exit 2; }
fi

# Collect the signals to work on, sorted so the table order is stable.
wavs=()
while IFS= read -r w; do
  if [ ${#filters[@]} -gt 0 ]; then
    keep=0
    for f in "${filters[@]}"; do case "$(basename "$w")" in *"$f"*) keep=1 ;; esac; done
    [ $keep -eq 1 ] || continue
  fi
  wavs+=("$w")
  # -maxdepth 1: tools/signals/src holds the raw speech recording gen_signals
  # tiles, which is not a signal and would be captured as one.
done < <(find "$SIGNALS" -maxdepth 1 -name '*.wav' | sort)

[ ${#wavs[@]} -gt 0 ] || { echo "no WAVs in $SIGNALS (run: dart run tools/gen_signals.dart)"; exit 2; }
mkdir -p "$RESULTS"

IFS=, read -r -a arms <<<"${PROBE_ARMS:-}"
[ ${#arms[@]} -gt 0 ] || arms=("")

# Log name for one signal on one arm. The unnamed arm keeps the original name
# so an existing results directory stays readable.
log_for() { [ -n "$2" ] && echo "$RESULTS/$1.w$2.jsonl" || echo "$RESULTS/$1.jsonl"; }

# ── capture ────────────────────────────────────────────────────────────────

audio() { powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 "$@"; }

cleanup() {
  # The operator's default output device and volume are borrowed, not taken.
  if [ -n "${saved_audio:-}" ]; then
    audio set "${saved_audio%%|*}" "$(cut -d'|' -f2 <<<"$saved_audio")" >/dev/null 2>&1 || true
    echo "audio restored: ${saved_audio%%|*}"
  fi
  # Never leave the phone with the mic bypassed, the probe armed, or the screen
  # pinned on, whatever happened above — this runs on Ctrl-C too.
  # golden_out.jsonl is the native plugin's own trace, armed by the presence of
  # golden_in.wav. Nothing here reads it, and it is ~2 MB per run.
  adb shell rm -f "$DEVDIR/probe_on" "$DEVDIR/golden_in.wav" \
    "$DEVDIR/golden_out.jsonl" >/dev/null 2>&1 || true
  adb shell am force-stop "$PKG" >/dev/null 2>&1 || true
  adb shell svc power stayon false >/dev/null 2>&1 || true
  adb shell rm -f /sdcard/probe_ui.xml >/dev/null 2>&1 || true
  echo "device cleaned: probe_on, golden_in.wav removed, stayon off"
}

# Taps the widget whose accessibility label starts with $1, waiting up to 12 s
# for it to appear. The bounds come from uiautomator, so this does not hard-code
# a position that would silently tap the wrong thing on a different screen size.
# Flutter publishes its semantics as content-desc and never as text, and a label
# is the whole card ("Start the Show\nTurn music into color"), so the match is a
# prefix rather than an equality.
tap_label() {
  local want="$1" xml bounds nums x1 y1 x2 y2
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    sleep 1
    adb shell uiautomator dump /sdcard/probe_ui.xml >/dev/null 2>&1 || continue
    xml=$(adb shell cat /sdcard/probe_ui.xml 2>/dev/null) || continue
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

# Two screens, two taps: the home card opens setup, and the show only starts —
# and the capture thread only opens golden_in.wav — on the setup button.
tap_start() {
  tap_label 'Start the Show|Začni šov' || return 1
  tap_label 'Start Light Show|Zaženi svetlobno šov' || return 1
  return 0
}

# Seconds between the first and the last timestamped line. A run that was cut
# short by a missed tap or an early force-stop looks exactly like a good one
# until this is checked.
log_span_s() {
  awk -F'"t":' '
    NF > 1 { split($2, a, ","); t = a[1] + 0; if (first == "") first = t; last = t }
    END { if (first == "") print 0; else printf "%d", (last - first) / 1000 }
  ' "$1"
}

# One signal, start to pulled log. Non-zero means the log is missing, silent or
# too short, and the caller retries once.
capture_one() {
  local wav="$1" out="$2" arm="${3:-}" t0

  # Device epoch seconds, read before anything is deleted. The probe stamps
  # every line with the device clock, so a log whose FIRST line predates this
  # is the previous signal's file: the delete below did not take and the pull
  # returned a stale log. That has happened and it silently mislabels a whole
  # arm (two 2026-09-21 runs came back byte-identical to an earlier signal).
  t0=$(adb shell date +%s | tr -d '\r')

  adb shell am force-stop "$PKG"
  # The host path below is repo-relative on purpose: MSYS_NO_PATHCONV also stops
  # the conversion of the HOST side of a push, and adb cannot open a /tmp path
  # on Windows.
  # The marker carries the whole live per-version row, not the arm alone. With
  # only the arm in it every other key stays at its Dart default — ColorMetronome
  # inert, so a swap on every grid tick — which is not what the fleet runs and
  # cannot be compared with it. live_cfg.txt is the numeric dump of
  # dsp_version_config for the build under test.
  adb shell "rm -f $DEVDIR/probe_on" >/dev/null 2>&1 || true
  if [ -f "$RESULTS/live_cfg.txt" ]; then
    adb push "$RESULTS/live_cfg.txt" "$DEVDIR/probe_on" >/dev/null
  fi
  if [ -n "$arm" ]; then
    adb shell "echo bc_confirm_window_frac=$arm >> $DEVDIR/probe_on" >/dev/null
  else
    adb shell touch "$DEVDIR/probe_on" >/dev/null
  fi
  # A stale log from the previous signal must not survive a run that fails
  # to arm — otherwise the table would quietly report the wrong signal.
  adb shell rm -f "$DEVDIR/probe_out.jsonl" >/dev/null 2>&1 || true

  adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
  adb shell am start -n "$ACTIVITY" >/dev/null

  if tap_start; then
    echo "   START tapped automatically"
  else
    printf '   auto-tap failed — tapni START na telefonu, potem Enter: '
    # No tty when the script is driven by a tool rather than a shell. Falling
    # back to a fixed wait keeps the remaining signals running; set -e would
    # otherwise abort the whole sweep on the first missed tap.
    read -r _ < /dev/tty || { echo; echo "   (no tty — 20 s to tap)"; sleep 20; }
  fi

  # The show needs a moment with the room before the signal starts, otherwise
  # the first seconds of every log are the pipeline waking up rather than the
  # signal.
  sleep 4

  echo "   playing $(basename "$wav")..."
  # PlaySync never returns on an endpoint that is present but has nothing
  # attached to it (an empty Realtek jack wedged a whole sweep). The signals are
  # 90 s, so anything past 150 s is that hang and not a slow file.
  if [ -n "${PROBE_NO_AUDIO:-}" ]; then
    # The silence control needs no speaker at all — playing a silent WAV and
    # playing nothing are the same room. This lets it run when the Bluetooth
    # speaker is asleep, which is most of the time.
    sleep 90
  else
    timeout 150 powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 play "$wav" >/dev/null \
      || { echo "   playback did not finish — wrong output device?"; return 1; }
  fi
  sleep 2

  adb shell am force-stop "$PKG"
  rm -f "$out"
  if ! adb pull "$DEVDIR/probe_out.jsonl" "$out" >/dev/null 2>&1; then
    echo "   no probe_out.jsonl — the probe did not arm"
    return 1
  fi

  local kicks swaps span firstT
  firstT=$(head -1 "$out" | sed -n 's/.*"t":\([0-9]*\).*/\1/p')
  if [ -z "$firstT" ] || [ "$((firstT / 1000))" -lt "$t0" ]; then
    echo "   stale log — device file was not rewritten this run"
    rm -f "$out"
    return 1
  fi

  kicks=$(grep -c '"e":"kick"' "$out" || true)
  swaps=$(grep -c '"e":"swap"' "$out" || true)
  span=$(log_span_s "$out")
  echo "   $out: $kicks kicks, $swaps swaps, ${span}s"

  if [ -z "${PROBE_NO_AUDIO:-}" ] && [ "$kicks" -lt 1 ]; then
    echo "   no kicks — was the WAV read at all?"
    return 1
  fi
  # 60, not 80: the negative controls reproducibly end around 70 s while every
  # musical signal gives the full 96 s. Retrying them only burns 2.5 minutes and
  # produces the same 70 s, and 70 s is plenty to read a lock state.
  if [ "$span" -lt 60 ]; then
    echo "   only ${span}s of log, want >= 60s"
    return 1
  fi
  return 0
}

if [ $analyze_only -eq 0 ]; then
  adb get-state >/dev/null 2>&1 || { echo "no device (adb get-state failed)"; exit 2; }
  n_dev=$(adb devices | grep -cw device || true)
  [ "$n_dev" -eq 1 ] || { echo "$n_dev devices attached — connect exactly one"; exit 2; }

  # The probe measures the MICROPHONE, so the signal has to leave a speaker the
  # phone can hear. A headset being the default endpoint is the normal case at a
  # desk, and it makes every signal measure a silent room.
  saved_audio=$(audio get | tr -d '\r')
  echo "default endpoint was ${saved_audio}"
  if [ -n "${PROBE_NO_AUDIO:-}" ]; then
    echo "no-audio run: speaker left alone"
  else
  audio set "$SPEAKER_ID" "$SPEAKER_VOL" >/dev/null
  # A Bluetooth speaker that has gone to sleep is not an endpoint at all, so the
  # set above silently leaves the old default in place and the whole sweep
  # measures a silent room while every log still looks well-formed.
  # Lowercased on both sides: `list` prints the GUID uppercase and `get` prints
  # it lowercase, so a literal compare rejects the speaker that just worked.
  now_audio=$(audio get | tr -d '\r' | tr 'A-Z' 'a-z')
  case "$now_audio" in
    "$(tr 'A-Z' 'a-z' <<<"$SPEAKER_ID")"*) ;;
    *) echo "speaker did not become the default endpoint (now $now_audio)"
       echo "wake it, then rerun"; exit 2 ;;
  esac
  echo "playing through $SPEAKER_ID at $SPEAKER_VOL"
  fi

  trap cleanup EXIT INT TERM

  # A signal is 95 s of screen-on time; without this the device locks mid-run
  # and the capture dies with the foreground activity.
  adb shell svc power stayon usb >/dev/null 2>&1 || true

  i=0
  n=$((${#wavs[@]} * ${#arms[@]}))
  for arm in "${arms[@]}"; do
    for wav in "${wavs[@]}"; do
      i=$((i + 1))
      name=$(basename "$wav" .wav)
      out=$(log_for "$name" "$arm")
      echo
      echo "── [$i/$n] $name${arm:+  w=$arm} ─────────────────────────────────"

      if ! capture_one "$wav" "$out" "$arm"; then
        echo "   retrying $name once"
        capture_one "$wav" "$out" "$arm" \
          || echo "   FAILED twice — $name will show as ? in the table"
      fi
    done
  done
fi

# ── one table for all of them ──────────────────────────────────────────────

# analyze_probe.dart prints a per-log report; everything the table needs is in
# it, so it is parsed rather than duplicated. A field that fails to parse shows
# as "?" — never as a blank cell that reads like a measured zero.
printf '\n%-18s %5s %6s %5s  %-16s %7s %7s  %-23s %s\n' \
  signal w igran zaznan "vir faze" "na dobi" 'na "in"' "razmiki 1/2/3/4 beat" "preskoki faze"
printf '%s\n' "------------------------------------------------------------------------------------------------------------------"

for arm in "${arms[@]}"; do
for wav in "${wavs[@]}"; do
  name=$(basename "$wav" .wav)
  bpm=$(cut -d_ -f2 <<<"$name")
  # The negative controls have no tempo in the name and no tempo at all. The
  # analyser needs a number, so they get a nominal one: their useful columns are
  # the swap count and the clock state, not "on the beat".
  [[ $bpm =~ ^[0-9]+$ ]] || bpm=120
  log=$(log_for "$name" "$arm")

  if [ ! -f "$log" ]; then
    printf '%-18s %5s %6s %5s  %-16s %7s %7s  %-23s %s\n' \
      "$name" "${arm:--}" "$bpm" "-" "-" "-" "-" "-" "no log"
    continue
  fi

  if ! rep=$(dart run tools/analyze_probe.dart "$log" --bpm "$bpm" 2>&1); then
    # `dart run` writes build-hook chatter to stderr before the real message,
    # so the first line is never the reason. Take the last line that is not
    # toolchain noise.
    # `|| true`: under `set -o pipefail` a grep that filters everything out
    # returns 1 and would abort the whole table on the first unreadable log.
    why=$(grep -vE '^(Running build|Built |Resolving|Downloading)' <<<"$rep" \
          | grep -v '^[[:space:]]*$' | tail -1 | cut -c1-44) || true
    printf '%-18s %5s %6s %5s  %-16s %7s %7s  %-23s %s\n' \
      "$name" "${arm:--}" "$bpm" "?" "?" "?" "?" "?" "${why:-analyze failed}"
    continue
  fi

  det=$(grep -oE 'bpm median +[0-9.]+' <<<"$rep" | grep -oE '[0-9.]+$' || true)
  src=$(sed -n 's/^  phase source  *//p' <<<"$rep" | head -1 || true)
  beat=$(sed -n 's/^  on the beat  *\([0-9.]*\) %.*/\1/p' <<<"$rep" | head -1 || true)
  and=$(sed -n 's/^  on the "and"  *\([0-9.]*\) %.*/\1/p' <<<"$rep" | head -1 || true)

  gaps=""
  for b in 1 2 3 4; do
    g=$(sed -n "s/^  $b  *beats  *\([0-9.]*\) %.*/\1/p" <<<"$rep" | head -1 || true)
    gaps="$gaps/${g:-?}"
  done
  gaps=${gaps#/}

  if grep -q 'phase stable' <<<"$rep"; then
    shift_col=stabilna
  else
    shift_col=$(grep -oE '=> [0-9]+ phase shift' <<<"$rep" | grep -oE '[0-9]+' || echo '?')
    shift_col="$shift_col x >1/4 dobe"
  fi

  printf '%-18s %5s %6s %5s  %-16s %6s%% %6s%%  %-23s %s\n' \
    "$name" "${arm:--}" "$bpm" "${det:-?}" "${src:-?}" "${beat:-?}" "${and:-?}" \
    "$gaps" "$shift_col"
done
done

echo
echo "per-signal detail:  dart run tools/analyze_probe.dart $RESULTS/<signal>[.w<arm>].jsonl --bpm <bpm>"

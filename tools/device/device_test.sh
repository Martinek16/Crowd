#!/usr/bin/env bash
#
# make device-test: the corpus through a REAL phone — laptop speaker, room, mic,
# the installed APK — scored with the same metrics as `make eval`.
#
#   tools/device/device_test.sh                 every corpus track
#   TRACKS=a,b tools/device/device_test.sh      a subset
#   BUILD=1 …                                   build + install the APK first
#                                               (CLAUDE.md rule 2: only with the owner's OK)
#   AUDIO_CLOCK=1 …                             run with se_audio_clock on
#   EXTRA_CFG=calm_enabled=1,k=v …              any other arm keys (probe marker only)
#   OUT=eval/device_calm …                      where the results go (default eval/device)
#   PROBE_SPEAKER=default …                     use the Windows default output and volume as set
#
# Per track: the phone gets a probe marker with `showlog_enabled=1` (and the
# audio-clock arm) — beat_probe.dart readOverrides, so the fleet config is
# never touched — the show is started by tapping through the UI, the laptop
# plays the sync marker + the track (tools/device/marker.py), the show is ended
# with BACK so the app flushes and uploads its show log, the parts are pulled
# off the phone with adb (showlog_keep_local keeps them in the external files
# dir after the upload, renamed *.uploaded — no run-as, no service key) and
# scored by tools/device/score_device.py. $OUT/<track>.prefix names the
# session, so the upload is checked with a metadata query on show_logs. Results: eval/device/<track>.score.json and a
# table at the end.
#
# The adb/speaker handling is tools/run_probe.sh's: the same device contract,
# the same audio_win.ps1 endpoint borrowing, the same UI taps.
set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
cd "$(dirname "$0")/../.."

PKG=com.crowd.lightshow
ACTIVITY="$PKG/.MainActivity"
DEVDIR="/sdcard/Android/data/$PKG/files"
SPEAKER_ID=${PROBE_SPEAKER:-'{0.0.0.00000000}.{C67DF9CC-AECC-47FF-8D34-DD5B39D00616}'}
SPEAKER_VOL="${PROBE_VOL:-0.60}"
OUT=${OUT:-eval/device}
if [ -x tools/corpus/.venv/Scripts/python.exe ]; then PY=tools/corpus/.venv/Scripts/python.exe; else PY=tools/corpus/.venv/bin/python; fi

if ! command -v adb >/dev/null; then
  for sdk in "${ANDROID_HOME:-}" "$HOME/AppData/Local/Android/Sdk" "$HOME/Library/Android/sdk"; do
    [ -n "$sdk" ] && [ -e "$sdk/platform-tools/adb" -o -e "$sdk/platform-tools/adb.exe" ] && PATH="$PATH:$sdk/platform-tools" && break
  done
fi
command -v adb >/dev/null || { echo "adb not on PATH (set ANDROID_HOME)"; exit 2; }
# Several devices (an emulator next to the phone): take the first physical one
# unless ANDROID_SERIAL says otherwise.
if [ -z "${ANDROID_SERIAL:-}" ]; then
  ANDROID_SERIAL=$(adb devices | awk 'NR > 1 && $2 == "device" && $1 !~ /^emulator/ {print $1; exit}')
  export ANDROID_SERIAL
fi
[ "$(adb get-state 2>/dev/null)" = device ] || { echo "no phone on adb"; exit 2; }
MODEL=$(adb shell getprop ro.product.model | tr -d '\r')

if [ "${BUILD:-}" = 1 ]; then
  bash scripts/build_apk.sh
  adb install -r build/app/outputs/flutter-apk/app-release.apk
fi

audio() { powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 "$@"; }
# PROBE_SPEAKER=default: play on whatever Windows output and volume the operator
# set by hand — nothing is switched, nothing is restored.
saved_audio=""
[ "$SPEAKER_ID" = default ] || saved_audio=$(audio get 2>/dev/null || true)
cleanup() {
  [ -n "$saved_audio" ] && audio set "${saved_audio%%|*}" "$(cut -d'|' -f2 <<<"$saved_audio")" >/dev/null 2>&1 || true
  adb shell rm -f "$DEVDIR/probe_on" >/dev/null 2>&1 || true
  adb shell svc power stayon false >/dev/null 2>&1 || true
  adb shell rm -f /sdcard/probe_ui.xml >/dev/null 2>&1 || true
}
trap cleanup EXIT
[ "$SPEAKER_ID" = default ] || audio set "$SPEAKER_ID" "$SPEAKER_VOL" >/dev/null
adb shell svc power stayon true >/dev/null

tap_label() {
  local want="$1" xml bounds nums
  for _ in $(seq 12); do
    sleep 1
    adb shell uiautomator dump /sdcard/probe_ui.xml >/dev/null 2>&1 || continue
    xml=$(adb shell cat /sdcard/probe_ui.xml 2>/dev/null) || continue
    bounds=$(tr '>' '\n' <<<"$xml" | grep -E "content-desc=\"($want)" \
      | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
    [ -n "$bounds" ] || continue
    nums=($(grep -oE '[0-9]+' <<<"$bounds"))
    adb shell input tap $(((nums[0] + nums[2]) / 2)) $(((nums[1] + nums[3]) / 2))
    return 0
  done
  return 1
}

mkdir -p "$OUT"
tracks=()
for d in corpus/*/; do
  name=$(basename "$d")
  if [ -n "${TRACKS:-}" ] && [[ ",$TRACKS," != *",$name,"* ]]; then continue; fi
  [ -f "$d/audio.wav" ] && [ -f "$d/reference.json" ] && tracks+=("$name")
done
[ ${#tracks[@]} -gt 0 ] || { echo "no corpus tracks with audio.wav + reference.json"; exit 2; }

for name in "${tracks[@]}"; do
  echo "== $name ($MODEL)"
  played="$OUT/$name.played.wav"
  "$PY" - "$name" "$played" <<'PY'
import sys, soundfile as sf
sys.path.insert(0, "tools/device")
import marker
y, sr = sf.read(f"corpus/{sys.argv[1]}/audio.wav", dtype="float32", always_2d=True)
sf.write(sys.argv[2], marker.played(y.mean(axis=1), sr), sr, subtype="PCM_16")
PY
  adb shell am force-stop "$PKG"
  # A fresh install has no external files dir until the app first asks for it.
  adb shell mkdir -p "$DEVDIR" >/dev/null 2>&1 || true
  # EXTRA_CFG="calm_enabled=1,k=v": an arm for this run only (probe marker).
  { printf 'showlog_enabled=1\nshowlog_keep_local=1\nse_audio_clock=%s\n' "${AUDIO_CLOCK:-0}"
    tr ',' '\n' <<<"${EXTRA_CFG:-}"; } \
    | adb shell "cat > $DEVDIR/probe_on"
  adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
  adb shell am start -n "$ACTIVITY" >/dev/null
  # The colour swaps (and so the show log's swap rows) are the Basic effect's.
  if ! { tap_label 'Start the Show|Začni šov' && tap_label 'Basic|Osnovni'          && tap_label 'Start Light Show|Zaženi svetlobno šov'; }; then
    printf '   auto-tap failed — tap START on the phone, then Enter: '
    read -r _ < /dev/tty || sleep 20
  fi
  sleep 3
  since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  echo "   playing marker + track …"
  audio play "$played" >/dev/null
  sleep 2
  # BACK ends the show the normal way: the app writes the last part and uploads.
  adb shell input keyevent KEYCODE_BACK
  sleep 10
  # The log comes off the phone, not out of Supabase: with showlog_keep_local the
  # app keeps every part in its external files dir after the upload (renamed
  # *.uploaded), which adb reads on a release build. Newest session folder = this run.
  sess=$(adb shell ls -t "$DEVDIR/show_logs" | tr -d '\r' | head -1)
  [ -n "$sess" ] || { echo "   no show log on the phone — did the show start?"; exit 1; }
  rm -rf "$OUT/$name.parts" && mkdir -p "$OUT/$name.parts"
  adb pull "$DEVDIR/show_logs/$sess/." "$OUT/$name.parts" >/dev/null
  echo "$sess" > "$OUT/$name.prefix"
  "$PY" - "$OUT/$name.parts" "$OUT/$name.log.jsonl" <<'PY'
import gzip, sys
from pathlib import Path
parts = sorted(Path(sys.argv[1]).glob("part_*"))
uploaded = sum(p.name.endswith(".uploaded") for p in parts)
text = "".join(gzip.decompress(p.read_bytes()).decode() for p in parts)
Path(sys.argv[2]).write_text(text, encoding="utf-8")
print(f"   {len(parts)} parts ({uploaded} marked uploaded), {text.count(chr(10))} rows")
# The phone heard nothing: speaker off / muted / disconnected. Every later track
# would be silent too, so stop the batch instead of scoring silence
# (2026-10-01: a whole A/B ran with the speaker off).
import json
rms = [r["rms"] for r in map(json.loads, filter(None, text.splitlines()))
       if r.get("why") == "tick" and r.get("rms") is not None]
if rms and sorted(rms)[int(len(rms) * 0.9)] < 0.002:
    print("   NO AUDIO at the phone (raw rms p90 < 0.002) - speaker off or muted? stopping.")
    sys.exit(3)
PY
  "$PY" tools/device/score_device.py --log "$OUT/$name.log.jsonl" --track "corpus/$name" \
    --json "$OUT/$name.score.json" >/dev/null || echo "   SCORING FAILED for $name — log kept in $OUT"
done

"$PY" - "$OUT" "$MODEL" "${tracks[@]}" <<'PY'
import json, sys
out, model, names = sys.argv[1], sys.argv[2], sys.argv[3:]
import os
rows = [json.load(open(f"{out}/{n}.score.json")) for n in names if os.path.exists(f"{out}/{n}.score.json")]
print(f"\ndevice-test on {model}")
for r in rows:
    failed = [k for k, ok in r["gates"].items() if not ok]
    print(f"  {r['track']:32s} {r['score']:6.2f}  {r['status']}{'  (' + ', '.join(failed) + ')' if failed else ''}  lag {r['lag_s']} s")
print(f"TOTAL {sum(r['score'] for r in rows) / len(rows):.2f}  FAIL {sum(r['status'] == 'FAIL' for r in rows)}/{len(rows)}")
PY

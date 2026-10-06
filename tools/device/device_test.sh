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
SPEAKER_VOL="${PROBE_VOL:-0.40}"
# Owner, 2026-10-03: the speaker is never set above 50 % (too loud in the room).
# Cap 0.50 (owner, 2026-10-03); PROBE_VOL_MAX raises it when the owner allows a loud session.
VOL_MAX="${PROBE_VOL_MAX:-0.5}"
SPEAKER_VOL=$(awk -v v="$SPEAKER_VOL" -v m="$VOL_MAX" 'BEGIN { print (v > m ? m : v) }')
OUT=${OUT:-eval/device}
# CORPUS=eval/device_corpus/<cond>: rendered clips (tools/device/matrix.py render).
CORPUS=${CORPUS:-corpus}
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

# One phone, one speaker: a second batch would force-stop the app and play over
# this one (2026-10-02: two orphaned batches ran at once and every log was junk).
LOCK="${TMP:-/tmp}/crowd_device_test.lock"
mkdir "$LOCK" 2>/dev/null || { echo "another device test holds $LOCK (pid $(cat "$LOCK/pid" 2>/dev/null)); stop it or remove the dir"; exit 2; }
echo $$ > "$LOCK/pid"
audio() { powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 "$@"; }
# PROBE_SPEAKER=default: play on whatever Windows output and volume the operator
# set by hand — nothing is switched, nothing is restored.
saved_audio=""
[ "$SPEAKER_ID" = default ] || saved_audio=$(audio get 2>/dev/null || true)
cleanup() {
  rm -rf "$LOCK"
  [ -n "$saved_audio" ] && audio set "${saved_audio%%|*}" "$(cut -d'|' -f2 <<<"$saved_audio")" >/dev/null 2>&1 || true
  adb shell rm -f "$DEVDIR/probe_on" "$DEVDIR/trace_on" >/dev/null 2>&1 || true
  # Back to "stay on while on USB" (the bench default), never false: false let
  # the phone sleep between batches (owner, 2026-10-03).
  adb shell svc power stayon usb >/dev/null 2>&1 || true
  adb shell rm -f /sdcard/probe_ui.xml >/dev/null 2>&1 || true
}
trap cleanup EXIT
if [ "$SPEAKER_ID" != default ]; then
  audio set "$SPEAKER_ID" "$SPEAKER_VOL" >/dev/null
  # A sleeping Bluetooth speaker is no endpoint: the set leaves the old default in
  # place and the run measures a silent room (same check as run_probe.sh).
  now_audio=$(audio get | tr -d '\r' | tr 'A-Z' 'a-z')
  case "$now_audio" in
    "$(tr 'A-Z' 'a-z' <<<"$SPEAKER_ID")"*) ;;
    *) echo "speaker did not become the default endpoint (now $now_audio)"; exit 2 ;;
  esac
fi
echo "speaker: $(audio get 2>/dev/null || echo unknown) (wanted ${SPEAKER_ID} @ ${SPEAKER_VOL})"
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
for d in "$CORPUS"/*/; do
  name=$(basename "$d")
  if [ -n "${TRACKS:-}" ] && [[ ",$TRACKS," != *",$name,"* ]]; then continue; fi
  [ -f "$d/audio.wav" ] && [ -f "$d/reference.json" ] && tracks+=("$name")
done
[ ${#tracks[@]} -gt 0 ] || { echo "no corpus tracks with audio.wav + reference.json"; exit 2; }

# Mic capture by the app, from AudioService's recording event log: the last
# `rec` event for this package. "update"/"start" = capturing, "stop" = not.
rec_events() { adb shell dumpsys audio | tr -d '\r' | grep "pack:$PKG" | grep -E ' rec (update|start|stop) '; }

# Starts the show and returns once the app is capturing from the mic on a NEW
# recording (its riid was not in the log before); 3 tries, then fail.
start_show() {
  local before n
  sessions_before=$(adb shell ls "$DEVDIR/show_logs" 2>/dev/null | tr -d '\r')
  adb shell am force-stop "$PKG"
  sleep 1
  # The event log is a ring buffer: compare recording ids, not line counts.
  before=$(rec_events | tail -1 | grep -o 'riid:[0-9]*' || true)
  # A fresh install has no external files dir until the app first asks for it.
  adb shell mkdir -p "$DEVDIR" >/dev/null 2>&1 || true
  # EXTRA_CFG="calm_enabled=1,k=v": an arm for this run only (probe marker).
  # Pins before EXTRA_CFG (the last line of a key wins): DspLearner nudges these
  # per device after every session >= 40 s and the live row does not carry them,
  # so without the Dart defaults pinned a long batch drifts on its own; ab_split=0
  # keeps the per-session A/B split out of a measurement.
  { printf 'showlog_enabled=1\nshowlog_keep_local=1\nse_audio_clock=%s\n' "${AUDIO_CLOCK:-0}"
    printf '%s\n' ab_split=0 native_osf_beat_thresh=0.55 se_strong_osf=0.78 se_strong_conf=0.55 \
      se_strong_sub_bass=0.30 native_bass_veto_min=0.13 native_refractory_pct=0.60 ps_system_latency_ms=40
    tr ',' '\n' <<<"${EXTRA_CFG:-}"; } \
    | adb shell "cat > $DEVDIR/probe_on"
  # TRACE=1: also record the native feature trace (lib/core/field_trace.dart) of
  # the phone's mic, so a corpus track's truth can be matched to what the phone heard.
  if [ "${TRACE:-}" = 1 ]; then adb shell "touch $DEVDIR/trace_on"; else adb shell rm -f "$DEVDIR/trace_on"; fi
  traces_before=$(adb shell ls "$DEVDIR" | tr -d '\r' | grep -E '^trace_[0-9]+\.jsonl$' || true)
  adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
  adb shell am start -n "$ACTIVITY" >/dev/null
  # The colour swaps (and so the show log's swap rows) are the Basic effect's.
  tap_label 'Start the Show|Začni šov' && tap_label 'Basic|Osnovni' \
    && tap_label 'Start Light Show|Zaženi svetlobno šov' || return 1
  for _ in $(seq 20); do
    sleep 1
    n=$(rec_events | tail -1)
    if grep -qE ' rec (update|start) ' <<<"$n" && [ "$(grep -o 'riid:[0-9]*' <<<"$n")" != "$before" ]; then
      echo "   show running, mic capturing"
      return 0
    fi
  done
  return 1
}

for name in "${tracks[@]}"; do
  echo "== $name ($MODEL)"
  played="$OUT/$name.played.wav"
  "$PY" - "$name" "$played" "$CORPUS" <<'PY'
import sys, soundfile as sf
sys.path.insert(0, "tools/device")
import marker
y, sr = sf.read(f"{sys.argv[3]}/{sys.argv[1]}/audio.wav", dtype="float32", always_2d=True)
sf.write(sys.argv[2], marker.played(y.mean(axis=1), sr), sr, subtype="PCM_16")
PY
  # A measurement counts only when the show was provably listening before the
  # first click and its log covers the whole track (2026-10-02: one run started
  # the show ~28 s into the song, another pulled an 8 s aborted session).
  ok=0
  for attempt in 1 2 3; do
    rm -f "$OUT/$name.score.json"
    start_show || { echo "   show did not start (attempt $attempt)"; continue; }
    sleep 2
    echo "   playing marker + track …"
    # A hung PlaySync (seen on the Realtek endpoint) must not stall the batch.
    t_play=$SECONDS
    timeout 600 powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 play "$played" >/dev/null \
      || { echo "   playback failed or hung (attempt $attempt)"; continue; }
    # PlaySync returns early, with no error, when the Bluetooth speaker drops out
    # mid-file (2026-10-03: the JBL powered off 8 s into a 66 s file). Retrying
    # into a missing speaker is pointless: stop, the caller waits for it.
    want=$("$PY" -c "import soundfile as sf, sys; print(int(sf.info(sys.argv[1]).duration))" "$played")
    if [ $((SECONDS - t_play)) -lt $((want - 3)) ]; then
      echo "   SPEAKER DROPPED: played $((SECONDS - t_play)) s of $want s"
      adb shell input keyevent KEYCODE_BACK
      exit 4
    fi
    sleep 2
    # BACK ends the show the normal way: the app writes the last part and uploads.
    adb shell input keyevent KEYCODE_BACK
    sleep 10
    # The log comes off the phone, not out of Supabase: with showlog_keep_local the
    # app keeps every part in its external files dir after the upload (renamed
    # *.uploaded), which adb reads on a release build. Only a session folder that
    # did not exist before this start is this run; of several, the longest.
    sess=$(comm -13 <(sort <<<"$sessions_before") <(adb shell ls "$DEVDIR/show_logs" | tr -d '\r' | sort) \
      | while read -r d; do [ -n "$d" ] && echo "$(adb shell "cat $DEVDIR/show_logs/$d/part_* 2>/dev/null | wc -c" | tr -d '\r') $d"; done \
      | sort -n | tail -1 | cut -d' ' -f2)
    [ -n "$sess" ] || { echo "   no new show log on the phone (attempt $attempt)"; continue; }
    rm -rf "$OUT/$name.parts" && mkdir -p "$OUT/$name.parts"
    adb pull "$DEVDIR/show_logs/$sess/." "$OUT/$name.parts" >/dev/null
    echo "$sess" > "$OUT/$name.prefix"
    if [ "${TRACE:-}" = 1 ]; then
      rm -f "$OUT/$name.trace.jsonl"
      for f in $(comm -13 <(sort <<<"$traces_before") <(adb shell ls "$DEVDIR" | tr -d '\r' | grep -E '^trace_[0-9]+\.jsonl$' | sort) | sort -t_ -k2 -n); do
        adb pull "$DEVDIR/$f" "$OUT/$name.$f" >/dev/null && cat "$OUT/$name.$f" >> "$OUT/$name.trace.jsonl" && rm -f "$OUT/$name.$f"
        adb shell rm -f "$DEVDIR/$f"
      done
      echo "   trace: $(wc -l < "$OUT/$name.trace.jsonl" 2>/dev/null || echo 0) frames"
    fi
    "$PY" - "$OUT/$name.parts" "$OUT/$name.log.jsonl" <<'PY' || exit 3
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
    "$PY" tools/device/score_device.py --log "$OUT/$name.log.jsonl" --track "$CORPUS/$name" \
      --json "$OUT/$name.score.json" >/dev/null || { echo "   SCORING FAILED (attempt $attempt)"; continue; }
    if "$PY" - "$OUT/$name.log.jsonl" "$OUT/$name.score.json" "$CORPUS/$name/audio.wav" <<'PY'
import json, sys, soundfile as sf
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
sc = json.load(open(sys.argv[2]))
dur = sf.info(sys.argv[3]).duration
ticks = [r for r in rows if r.get("why") == "tick"]
first_loud = next((r["t"] for r in ticks if (r.get("rms") or 0) > 0.005), None)
end = max(r["t"] for r in rows)
lag_ms = sc["lag_s"] * 1000
why = []
if first_loud is None or first_loud < 1000:
    why.append(f"sound already playing when the show started (first loud tick {first_loud} ms)")
if end < lag_ms + dur * 1000 - 1500:
    why.append(f"log ends at {end/1000:.1f} s, track ends at {lag_ms/1000 + dur:.1f} s")
if sc["align_corr"] < 0.5:
    why.append(f"weak marker alignment {sc['align_corr']}")
# The speaker can go silent after the marker (JBL, 2026-10-05/06: p50 -120 dB on a "valid" cell).
p50 = (sc.get("level") or {}).get("p50_db")
if p50 is not None and p50 < -50:
    why.append(f"track silent at the phone (p50 {p50} dB)")
sc["valid"] = not why
sc["invalid_why"] = why
json.dump(sc, open(sys.argv[2], "w"), indent=1)
print("   valid run" if not why else "   INVALID: " + "; ".join(why))
sys.exit(0 if not why else 1)
PY
    then ok=1; break; fi
  done
  [ "$ok" = 1 ] || echo "   GAVE UP on $name after 3 attempts — score (if any) marked invalid"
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

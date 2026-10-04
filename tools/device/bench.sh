#!/usr/bin/env bash
#
# The device bench, unattended: one phone (adb), the JBL, a queue of matrix batches.
#
#   bash tools/device/bench.sh check     # preflight: phone, speaker, lock, queue — fix every FAIL first
#   bash tools/device/bench.sh start     # preflight, then the runner DETACHED (survives the chat session)
#   bash tools/device/bench.sh status    # runner alive?, current cell, queue, last JBL change
#   bash tools/device/bench.sh stop      # stop runner + batch, clear the lock, phone back to normal
#
# Queue: eval/matrix_queue.txt, one `tools/device/matrix.py run` argument line per batch, run top
# to bottom; a batch that fails stays at the top and resumes at its first unfinished cell once the
# speaker is back. After the last batch the runner writes eval/reports/<batch>.md and exits.
# Log: eval/runner.log. The speaker volume is capped at 0.50 in device_test.sh (owner).
set -uo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
cd "$(dirname "$0")/../.."
export PATH="$PATH:$HOME/AppData/Local/Android/Sdk/platform-tools"
JBL_ID='{0.0.0.00000000}.{C67DF9CC-AECC-47FF-8D34-DD5B39D00616}'
JBL_IID="SWD\\MMDEVAPI\\$JBL_ID"
Q=eval/matrix_queue.txt
LOG=eval/runner.log
LOCK="${TMP:-/tmp}/crowd_device_test.lock"
PY=tools/corpus/.venv/Scripts/python.exe; [ -x "$PY" ] || PY=tools/corpus/.venv/bin/python
audio() { powershell -ExecutionPolicy Bypass -File tools/audio_win.ps1 "$@"; }
jbl_ok() { [ "$(powershell -NoProfile -Command "(Get-PnpDevice -InstanceId '$JBL_IID').Status" | tr -d '\r')" = OK ]; }
procs() { powershell -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { \$_.CommandLine -match 'bench.sh loop|matrix.py run|device_test.sh' -and \$_.CommandLine -notmatch 'Get-CimInstance' } | ForEach-Object { \$_.ProcessId }" | tr -d '\r'; }

check() {
  local bad=0
  if [ "$(adb get-state 2>/dev/null)" = device ]; then echo "OK   phone $(adb shell getprop ro.product.model | tr -d '\r') on adb"
  else echo "FAIL phone not on adb (USB cable, USB debugging)"; bad=1; fi
  if jbl_ok; then echo "OK   JBL connected"
  else echo "FAIL JBL not connected — switch it on (on the charger), pair if needed"; bad=1; fi
  if [ -d "$LOCK" ]; then
    if [ -n "$(procs)" ]; then echo "FAIL a device test is running (bench.sh status / stop)"; bad=1
    else rm -r "$LOCK"; echo "OK   stale lock removed"; fi
  else echo "OK   no lock"; fi
  if [ -s "$Q" ]; then echo "OK   queue: $(grep -c . "$Q") batch(es), next: $(head -1 "$Q" | cut -c1-90)"
  else echo "FAIL queue $Q is empty — nothing to run"; bad=1; fi
  [ -n "$(procs)" ] && { echo "FAIL runner already running"; bad=1; }
  return $bad
}

loop() {
  # eval/bench.env (untracked): per-session overrides, e.g. export MATRIX_VOL_SCALE=2.3 PROBE_VOL_MAX=1.0
  [ -f eval/bench.env ] && . eval/bench.env
  local last=0 state="" line b rc
  while true; do
    if jbl_ok; then now=on; else now=off; fi
    [ "$now" != "$state" ] && echo "$(date +%H:%M:%S) JBL $now" && state=$now
    adb shell svc power stayon usb >/dev/null 2>&1
    line=$(head -1 "$Q" 2>/dev/null)
    if [ -z "$line" ]; then
      echo "$(date +%H:%M:%S) QUEUE DONE"
      mkdir -p eval/reports
      for b in $(ls eval/device_matrix); do
        [ -f "eval/reports/$b.md" ] || "$PY" tools/device/matrix.py report --batch "$b" > "eval/reports/$b.md" 2>&1
      done
      adb shell svc power stayon false >/dev/null 2>&1
      exit 0
    fi
    if [ "$now" = on ] && [ ! -d "$LOCK" ]; then
      b=$(awk '{print $2}' <<<"$line")
      echo "$(date +%H:%M:%S) START $line"
      "$PY" tools/device/matrix.py run $line >> "eval/matrix_$b.log" 2>&1
      rc=$?
      echo "$(date +%H:%M:%S) END rc=$rc $b"
      if [ $rc = 0 ]; then
        sed -i '1d' "$Q"
        "$PY" tools/device/matrix.py report --batch "$b" > "eval/reports/$b.md" 2>&1 || true
      fi
      last=$(date +%s)
    elif [ "$now" = on ] && [ $(( $(date +%s) - last )) -ge 60 ]; then
      # The JBL powers off after a few idle minutes: a 1 s, -38 dBFS noise keeps it awake.
      saved=$(audio get | tr -d '\r')
      audio set "$JBL_ID" 0.30 >/dev/null && audio play eval/keepalive.wav >/dev/null
      audio set "${saved%%|*}" "$(cut -d'|' -f2 <<<"$saved")" >/dev/null
      last=$(date +%s)
    fi
    sleep 15
  done
}

case "${1:-}" in
  check) check ;;
  start)
    check || { echo "preflight failed — not started"; exit 1; }
    mkdir -p eval/reports
    [ -f eval/keepalive.wav ] || "$PY" -c "import numpy as np,soundfile as sf;r=np.random.default_rng(0);y=r.standard_normal(48000);y*=10**(-38/20)/np.sqrt(np.mean(y**2));sf.write('eval/keepalive.wav',y.astype('float32'),48000,subtype='PCM_16')"
    adb shell settings put system screen_off_timeout 1800000
    root=$(pwd -W 2>/dev/null || pwd)
    powershell -NoProfile -Command "Start-Process -FilePath 'C:\Program Files\Git\bin\bash.exe' -ArgumentList '-c \"cd ''$root'' && bash tools/device/bench.sh loop >> $LOG 2>&1\"' -WindowStyle Hidden"
    echo "runner started — log $LOG, status: bash tools/device/bench.sh status" ;;
  loop) loop ;;
  status)
    p=$(procs); echo "runner: ${p:+running ($p)}${p:-not running}"
    tail -3 "$LOG" 2>/dev/null
    for f in $(ls -t eval/matrix_*.log 2>/dev/null | head -1); do echo "current: $(grep '^\[' "$f" | tail -1)"; done
    n=$(grep -c . "$Q" 2>/dev/null); echo "queue: ${n:-0} batch(es) left" ;;
  stop)
    for p in $(procs); do powershell -NoProfile -Command "Stop-Process -Id $p -Force -ErrorAction SilentlyContinue"; done
    rm -rf "$LOCK"
    adb shell am force-stop com.crowd.lightshow >/dev/null 2>&1
    adb shell rm -f /sdcard/Android/data/com.crowd.lightshow/files/probe_on /sdcard/Android/data/com.crowd.lightshow/files/trace_on >/dev/null 2>&1
    adb shell settings put system screen_off_timeout 600000 >/dev/null 2>&1
    adb shell svc power stayon false >/dev/null 2>&1
    echo "stopped" ;;
  *) sed -n 3,13p "$0"; exit 2 ;;
esac

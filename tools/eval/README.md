# tools/eval — the offline show, scored against SPEC.md

```
make eval                          # every corpus track -> eval/score.json, eval/report.html
make eval TRACKS=a,b               # a subset
make eval-compare BRANCH=x         # x vs main (BASE=… to change), exits 1 on a regression
make eval-config                   # re-snapshot the live config for pubspec's version
make reference [TRACKS=a,b]        # corpus/<track>/reference.json + .png
make venv                          # tools/corpus/.venv (CPU-only torch), once
```

Needs: GNU make, Flutter, the Android SDK + Flutter engine jars (read from
`android/local.properties`), a JDK 17+ (Android Studio's JBR is picked up
automatically on Windows), `uv`. Nothing here builds or installs the app.

## The chain

```
corpus/<t>/audio.wav
  └─ tools/jvm-harness      AudioReactivePlugin.kt, UNCHANGED, on the JVM   -> trace.runN.jsonl
       └─ tools/eval/run_eval.dart
            AudioAnalyzer (unchanged) -> applyAnalyzedNoiseGate(floor 0.020 or `ng_floor_rms`, as the screen)
            -> SwapEffect.onAnalyzedAudio (unchanged)                         -> events.runN.jsonl
            └─ tools/eval/metrics.py  vs corpus/<t>/reference.json           -> score.json, report.html
```

Every track runs twice, end to end (harness included); `deterministic` is a
byte comparison of the two event logs.

### Event log (= the phone's show log)

Written by `lib/core/show_log.dart` — the SAME class on the phone (`showlog_enabled`) and
here, so a field session and an eval run are scored by `metrics.py` alike and open in
`tools/eval/replay.html`. The first row is `header` (build, config hash, palette, device).
One JSON object per line, every row with the same fields:

| field | meaning |
|---|---|
| `t` | audio time of the frame, ms (the WAV's sample clock) |
| `c` | colour index on screen after this row, 0 = A, 1 = B |
| `b` | panel brightness 0–1 (battery cap 1.0), NaN if the config's brightness path is not modelled |
| `why` | `swap:<path>` (SwapEffect path tag: `bl`, `fs`, `wd`, `tx`, `txm`, `wk`, `cm`, `cmp`, `cg`, `uc`, `ucm`), `beat` (the grid's beat), `tick` (10 Hz brightness sample), `pulse` (in-canvas white pulse), `cfg`, `start` |
| `bpm`, `conf`, `st` | published tempo, `bpmConfidence`, BeatClock state |
| `rms` | raw rms; on `tick` rows the loudest frame since the previous tick |
| `pk` | `tick` rows: `t` of that loudest frame (aligns a phone log to the file) |

Phase 3 puts the same schema on the phone, so a device show log and an eval
log score with the same code.

## Automatic tuning (`tune.sql`)

One setting, one small step, one test at a time, on real shows. Nothing new in the database:
the test is a new `dsp_config` row with `alt_per_session=1` and `alt_b={key: B}`; each phone
runs whole shows as A, B, B, A and logs which. The score is the webapp rating (0-10), compared
within one phone and one effect.

1. Pick a key from `allowed` in `tune.sql` and check the value on the computer
   (`python tools/eval/propose.py key=value`); a value the computer says is worse is not tested.
2. START (needs the owner's or coordinator's yes). Phones on build 193 or newer pick it up at the
   next show; older builds stay on their row.
3. Run VERDICT daily. `KEEP B` -> KEEP B statement. `STOP: ...` -> STOP statement. Then the next key.

Way back: STOP, or after KEEP set `active=false` on the kept row. Flash limits are not in
`allowed` and can never be tested.

What it can show: a show's rating moves about 0.6 between shows with the same config, so a
0.5 difference needs about 25 shows a side, 0.3 needs about 60, and a smaller one is not
findable with one phone. It sees only what the rating sees: not brightness, colour or light delay.

## On a phone: `make device-test`

`tools/device/device_test.sh`: for every track the laptop plays the sync marker
(`tools/device/marker.py`, five clicks at irregular gaps) and then the track; the phone
runs the installed APK with `showlog_enabled=1` and `showlog_keep_local=1` (probe marker,
fleet config untouched); the app keeps its parts in its external files dir after the upload
(renamed `*.uploaded`), `adb pull` takes them off the phone — release build, no `run-as`,
no service key — and `score_device.py` scores them. The upload itself is checked with a
metadata query on `show_logs` (`eval/device/<track>.prefix` names the session).
`fetch_showlog.py` (service key) stays for field sessions, where the phone is not at hand. Alignment is acoustic — the click pattern in the log's `pk`/`rms`
column — so laptop, air and capture latency drop out; what remains between a swap row and
the photon is MEASURED by the phone: decision → rendered frame from Flutter's
`FrameTiming` (`lib/core/display_latency.dart`, p50/p95 in the log's `end` row), plus one
refresh period to scan-out; only the panel response (`panel_response_ms`, 3 ms) is a
constant. Android `Window.FrameMetrics` cannot be used: Flutter draws into its own
SurfaceView, whose frames FrameMetrics does not report. Validated on a simulated phone
log: lag found within 11 ms. `eval.py --model <model>` uses that model's measured loopback
+ display latency (`fetch_showlog.py --latency > tools/eval/device_latency.json`) instead
of the 85 ms constant.

## Fidelity — what is the app, what is modelled

| part | status |
|---|---|
| Native DSP (FFT, bands, OSF, resonator bank, PLL, beat events) | **the app's code.** `tools/jvm-harness` compiles `AudioReactivePlugin.kt`, `WavFileSource.kt`, `OctaveDemotion.kt` and the release `AudioTrace.kt` from `android/app/src` via Gradle sourceSets, and drives the plugin's own golden-file path (`applyConfig` + `processAudioLoop`, sample clock). |
| Android-only dependencies | compiled against the real `android.jar` + `flutter.jar`; at runtime a file run touches only `Handler`, `Looper`, `AudioTimestamp` (field initialisers), `Log`, and `Context`/`AudioManager`/`PowerManager` (the periodic telemetry event, which never reaches the trace). Those seven are shimmed in `tools/jvm-harness/src/shim`. `AudioCaptureService` (androidx) has a compile-only stand-in. Any other Android call on the path would throw "Stub!" and fail the run. No app source was edited. |
| AudioAnalyzer, noise gate, SwapEffect | **the app's code**, called the way VisualizerScreen calls them. |
| Clock | the effect gets the audio time. The phone passes `DateTime.now()` (SPEC G10) — eval shows the audio-clock behaviour. |
| Config | the bundled settings `assets/dsp_config_default.json` (= the live row, `tools/cfg_write.sh check`); `--config` takes another file or a snapshot. Dart side applied at 700 ms (the phone's fetch delay), before that Dart defaults. **Gap:** the native side gets the config from frame 0; the phone runs its first ~0.7 s on registry defaults. |
| Beat model | recorded output per track (`tools/bench/gen_beat_ml.py`, a port of the Android engine), made once from the audio. Not the iPhone's CoreML. |
| Flash | `FlashEffect` driven as the screen drives it (`flash.runN.jsonl`, one `torch` row per switch). Torch strength and the torch's own delay are not modelled. |
| Per-device learned overrides (`DspLearner`), A/B split | not applied — eval is a clean device. |
| `pll_tempo_inject` (Dart → native tempo feedback) | cannot be modelled: native runs before Dart. Off live. |
| Brightness | VisualizerScreen's `brt_env` branch (live), rebuilt from the same pure functions (`brtEnvTarget`, `brtEnvStep`) with the screen's palette floor/ceiling and the effect's `calmBrightnessScale`. The legacy energy-LPF branch, `brt_stepped`, the startup SilenceDetector dim and the battery cap are NOT modelled; with `brt_env` off, `b` is NaN and no brightness metric is scored. Upgrade path: move `_updateAutoBrightness` into a pure class both use. |
| White pulse | logged as `pulse`; counted as an R4 blend only when `se_pulse_gain > 0`. |
| Mic, room, AGC of the phone | not modelled — that is `make device-test` (Phase 3). |

`tools/native_sim.dart` (a hand-written Dart port of the Kotlin) is no longer on
the eval path; it stays as the fallback. Differences to the plugin are not
tracked any more — the harness runs the plugin itself.

## Scoring

Per track, 0–100 per component, weighted mean of the components that apply
(a track without a `no_pulse` segment has no `calm` score). Weights and the
SPEC thresholds live in `scoring.json`; thresholds are owner-confirmed initial
values and change only with the owner's OK.

| component | from | 100 means |
|---|---|---|
| `tempo` | R2 | app tempo within ±4 % of the reference on every 100 ms tick in `pulse` (strict; the octave-tolerant share is reported next to it) |
| `beat_f` | R2 | grid beats match reference beats (F-measure, ±70 ms) in `pulse`, after removing the grid's constant lag (reported as `grid_lag_ms`; the raw F is `beat_f_raw`) |
| `on_beat` | R1 | every swap seen in `pulse` lands within ±70 ms of a reference beat (seen = decision + 85 ms) |
| `stride` | R1 | every pair of consecutive on-beat swaps is 1, 2 or 4 beats apart |
| `calm` | R1/R6 | no calm violation in `no_pulse` (see gates); 0 at 8 violations/min |
| `latency` | R5 | first stable swap (4 on-beat swaps, legal strides) ≤ 2 s after each `pulse` segment starts; 0 at ≥ 5 s |
| `brightness` | R3 | no > 0.08 step per 100 ms (−5 each), no beat-locked modulation > 0.02 (−50), dimmer in `no_pulse` (−50 if not) |
| `colour` | R4 | no visible blend frame |

Weights (owner, 2026-09-30): calm 20, tempo 20, on_beat 15, stride 15, latency 10,
brightness 10, beat_f 5, colour 5.

### Gates

A track that fails a gate is **FAIL** whatever its score (`scoring.json` → `gates`):

| gate | FAIL when |
|---|---|
| `calm` | any `no_pulse` violation after the 2 s grace: a forced path (`wd`, `wk`, `fs`, `tx`, `txm`), a swap more than ¼ beat off the app's grid, or two swaps under 4 of its beats apart (SPEC R1, owner 2026-09-30) |
| `startup` | the first `pulse` segment has no stable swap within 5 s |
| `deterministic` | the two runs differ |

`eval-compare` fails a branch that makes a passing track FAIL.

Total = mean of the track scores. The merge rule (CLAUDE.md): total ≥ base and
no track down by more than 2 points.

## Real music: `field_eval.py`

The corpus is synthetic and has a reference beat; it passed `calm_enabled` (+7) which then failed
on the owner's real music. `python tools/eval/field_eval.py [--set k=v] --name <arm>` replays the
field native traces (`tools/results/field_*.golden.jsonl`, real songs through a phone mic) through
the Dart pipeline and reports, per trace, the NO PULSE share of music time, colour holds > 5 s,
swaps/min and the share of swaps on the app's grid. No reference beat — it cannot judge on-beat
precision, only whether the show behaves like a show. Run it for every arm that changes when or
whether the colour moves.

## Reported, not scored

`score.json` → `summary`, per track `metrics` and `flash`: holds over 4 s in music (stops),
changes where there is no beat and in the 20 s after music, speech tracks, double and half
tempo, and Flash (switch-ons, how early they are asked for and how steadily, light in parts
without a beat, most switch-ons in one second). Score, weights and gates are unchanged.

`shows` replays the real shows of `shows.json` when their logs are in `eval/showlogs/`
(`--shows <dir>`): stops in loud sound and the tempo in named windows, next to what the phone
did. A log has no sound, so it cannot judge the beat; where a window's true tempo was never
measured its `note` says so.

Without the audio, replay recorded traces: `make eval ARGS="--traces <dir> --bml <dir>"`.

## A config proposal in one command: `propose.py`

`python tools/eval/propose.py key=value [key=value ...] [--name x]` runs the corpus arm and the
phone-trace arm, reuses (or runs once) the no-overlay baselines of the same clean commit and config
snapshot, uploads all four to `eval_runs` and prints the verdict: the corpus gate (total ≥ baseline,
no track down more than 2, deterministic, no new FAIL; exit 1 when it fails) and, for the phone
traces, which metrics moved the wrong way past `PHONE_WATCH` (no gate: no reference beat). The webapp
Lab ranks every uploaded arm this way. Never writes `dsp_config`. See work/issue-99.md.

## Results in the webapp: `upload_runs.py`

`python tools/eval/upload_runs.py [run_dir ...]` uploads `eval/score.json` and every
`eval/*/score.json` (kind corpus) and every `eval/field/*/field.json` (kind phone) to the Supabase
table `eval_runs` (idempotent). The webapp Lab tab shows each
arm against the baseline per track. Needs `SUPABASE_SERVICE_ROLE_KEY` (env or `.env.local`).
See work/issue-98.md.

## Real shows, A/B

`ab_sessions.sql` compares whole phone shows per effect: B = the newest run of shows with one
build + config, A = the run before it. Run it read-only on the Supabase project (SQL editor or
connector) after the webapp has analysed the shows. Nothing is switched inside a song.

Protocol: same playlist, order, volume and phone position for A and B; one effect per show,
25 min; at least 3 shows a side before the verdict means anything. A candidate is one
`dsp_config` row (way back: `active=false`) that has passed `make eval`, never more than
3 flashes a second.

`show_response.sql` judges one show on its own, against what it heard: held in silence, back
with the sound, standing still in sound, tempo jumps and long stretches at 150+ BPM, brightness,
closing after silence. Run it after every show; it needs no comparable music.

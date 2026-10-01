# issue-3 — one show leaks into the next in the same process (SPEC R7)

**Status:** change made, dark (`show_fresh_analyzer`), on `fix/issue-3-show-lifecycle`
(from `infra/eval-system` 9ed430f). Needs an APK and a device test (two plays, no restart).

## Symptom

Starting a second show in the same app process can give a different show than the first
one, even on the same audio. Found by the first `make eval` (2026-09-30): two runs of
`synth_break_s2_drums_enter` in one process differed from t = 618 ms (`conf` 0.99 vs 1.0).

## Evidence

The first version of this issue blamed only the static `bpm_range_*` in `BeatDetector`. Two
read-only investigations (2026-10-01) found the leak is the analyzer's lifetime:

1. `audioControllerProvider` (`lib/app/di.dart:25`) is a plain `Provider`, so there is ONE
   `AudioReactiveController` per process, and it owned ONE `AudioAnalyzer` (was `final`).
2. ~320 remote-config fields in ~45 modules are parsed "absent key = keep current", and
   `AudioAnalyzer.reset()` keeps them on purpose: pause/resume and the audio watchdog call
   `stop()`/`start()` mid-show and do NOT re-fetch the row (`visualizer_screen.dart` ~:2205,
   ~:2567). So show 2 ran on show 1's config until its own row arrived (~0.7 s), and for the
   whole show if the fetch came back empty (`_fetchAndApplyRemoteConfig` returns early).
3. Learned state that `reset()` does not clear also crossed over: `_dwell`, `_bex*`,
   `_useNativeBpm`, `_clarity`, `_deviceThresholds`, `_octRelease`, `_bankVeto`, ….
4. `BeatDetector._minBpm/_maxBpm` were `static`, so even a new analyzer inherited them.

## Root cause

Per-show state had a per-process owner. There was no "a show begins" boundary for the
analyzer, only an audio-session boundary (`stop()`/`start()`), which also happens inside a show.

## Rejected: the original proposal

"Reset the range in `BeatDetector`'s constructor or in `AudioAnalyzer.reset()`." The
constructor runs once per process in the app, so it changes nothing; `reset()` runs on resume
and on the watchdog, without a config re-fetch, so the show would drop to 40/192 after every
backgrounding. It also fixes only item 4 of 4.

## Change

1. `bpm_range_*` per `BeatDetector` instance; the analyzer reads `isRailed` (same expression).
   No flag: one detector per analyzer in the app, so behaviour is identical until (2) acts.
2. `AudioReactiveController.beginShow()`: when the OUTGOING analyzer has
   `show_fresh_analyzer` ≥ 0.5, the new show gets a new `AudioAnalyzer` (the old one owns no
   timers or subscriptions; the event callbacks read the field per frame — never two pipelines).
   Called once in `VisualizerScreen.initState`, before audio start and before the
   transient-guard callback. Never on resume, watchdog, permission retry or rejoin.
3. `remote_cfg` logs `sfa` (this show started fresh) and `sfa_cfg` (row value, acts next show).

## Result

- `test/audio/audio_reactive_controller_test.dart`: two/three shows through one controller,
  row at 6 s, 160 BPM track, 150 ceiling (folds to ~79): show 2 == show 1 and runs on the
  compiled 192 ceiling before its own row. Mutation-checked: fails with the range static again;
  3 tests fail when `beginShow` does not swap. Flag off keeps the analyzer (and the leak).
  A mid-show `reset()` keeps the show's config.
- `beat_detector_test`: a new detector does not inherit another's range; `reset()` keeps it.
- verify: analyze clean, 1497 tests green. Eval 51 tracks: 65.97 → 65.97; the run-1 event logs
  are byte-identical base / fix / fix + flag (eval makes one analyzer per run, it cannot see this).
  The base arm reported deterministic=False only because its run-2 log of `synth_song_3` was cut
  off at line 606 (infrastructure, during a parallel test run); both fix arms deterministic=True.
- Adversarial review: no blocker; three majors fixed (org dash excluded, `sfa` logging, docs).

## Not covered (follow-ups)

- Org dash: reads only the frozen v1 config (`fetchDspVersionConfig`, no v2/LKG/`applyMap`)
  and its stop/start is a pause inside one event — needs its own show boundary and config path.
- Process-wide outside the analyzer: `DspParams` registry (incl. learned `DspLearner` values),
  the `clar*` globals in `visualizer_effects.dart`, AbSplit (intended), native plugin config.
- `BeatDetector.reset()` overwrites `thresh_base`, `bpm_decay_default`, `phase_snap_win` with
  defaults, so a mid-show resume drops those three row values (separate bug).
- `visualizer_screen.dart` ~:750 calls `_groupRepo.startBasicClient` before `_groupRepo` is
  assigned (`late final`) — a client with a session should hit `LateInitializationError` (found
  by the reviewer, not verified on a device; older than this change).

## Owner test

APK from this branch, `show_fresh_analyzer`=1 in the row (or the probe file). Play the same file
twice without restarting the app; the second show log should match the first within capture
jitter, and `remote_cfg` should show `sfa`=1 on the second show.

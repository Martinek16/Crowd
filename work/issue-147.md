# issue-147: automatic audio test bench

Tools only (tools/bench/), no app code. Chain: native feature traces (JVM harness,
Android Kotlin) + Beat This! Live replayed in Python (port of BeatThisLiveEngine.kt)
-> real AudioAnalyzer -> noise gate -> Basic / Flash / Pulse.

```
WAV_DIR='<dir>/{track}.wav' python3 tools/bench/gen_btl.py <btl_out> <track> …
BENCH_JOB=job.json flutter test tools/bench/bench.dart      # ~45 s for 78 tracks
python3 tools/bench/score.py <result_dir> <ref_dir> [--split dev|hold] [--group synth|real]
python3 tools/bench/by_drops.py <result_dir> <ref_dir>
```

## Limits (not iPhone proof)
Android native features and ONNX model, not iOS Swift/CoreML; no room/mic path yet;
real tracks' beats come from offline beat_this (correlated errors), so read synth and real apart.

## Held-out (fixed 2026-12-22 before tuning)
real_fotf_straight_to_the_light, real_guitar_strum_heart_on_redial,
real_orch_mountain_king_accel, real_edm_running_breakdown, real_speech_new_may_day,
plus synth tracks with sum(ord(name)) % 4 == 0. The earlier bpm_range_min sweep
looked at real_edm_running_breakdown once.

## Reality check (live config, dev split, not tuned)
Flash odd steps by drops per 10 s window: bench 4.8 / 11.6 / 26.6 %, field (builds 182-184) 7.6 / 13 / 22 %.
Flash 10 s even-rhythm windows: bench 15-22 %, field 17-27 %.
Basic odd steps: bench 2 %, field 7-8 % (bench misses a phone-only source).

## Prediction for the running A/B (bdd_enabled 1 vs 0), written before looking
Flash odd steps: A 17-25 %, B 4-10 %. Pulse odd steps also fall (bench 0.22 -> 0.04).

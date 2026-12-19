# issue-140 — Music / no music: one shared state, precise start and end

## Owner ask (2026-12-18)
"We must know exactly when music is and when it is not — noise is not music." Effects still
react to speech; after the music was turned off Pulse kept going and flipped 2–3 more times;
the last change must be the last beat; start precise (listen first). Brightness should follow
the music on the other effects too. Order approved: 1) a measure first, 2) one shared music
state for all effects, 3) precise end. Dark flags, nothing hard-coded, nothing verified on a
phone until it is.

## Field evidence (1.0.0+167, iPhone13,2, telemetry only — iPhone sessions cannot be replayed)
- bb94d304 Pulse 54 min, webapp 8.5/10; 65641792 Flash 22 min, webapp 8.9/10.
- Clock `locked` in ~99 % of 10 s windows, `avg_conf` pinned at 0.85. Swaps per window with
  `beats` ≤ 5 vs > 15: Flash 9.4 vs 9.5, Pulse 14.3 vs 16.3 — the show does not hear the
  difference. `silence_start` once per session (0.5 s, 3 s). Last Pulse windows after the music
  stopped: 17 swaps with 0–2 beats.

## Step 1 — the measure (this change, tools only)
`tools/eval/metrics.py`, report only (not in the score, no gate):
- `np_rate_ratio` — swaps/min in no_pulse ÷ swaps/min in pulse, all paths. 1.0 = deaf.
- `np_swaps_per_min`.
- `end_tails` / `end_tail_swaps` — for every pulse→no_pulse boundary, swaps SEEN after the last
  main beat (+ half a beat), up to `END_TAIL_WINDOW_S` (8 s) or the end of the no_pulse part.
  Target 0.
Test: `tools/eval/test_metrics_tail.py`.

### Baseline (cloud replay of the staged corpus traces, row 36 snapshot + the 167 flags ≈ live row 39)
Total 65.45 (same as the issue-137 baseline). 50/78 tracks fail the calm gate.
| arm | total | calm FAIL | np_rate_ratio med | end tail swaps (49 parts) | speech swaps/min synth / real / phone n3 | pink/min | field (6 phone traces): calm share max, longest hold |
|---|---|---|---|---|---|---|---|
| live | 65.45 | 50 | 0.75 | 212 | 52.7 / 56.9 / 49.9 | 53.3 | 0.00, 0 s |
| `calm_enabled=1` | 75.83 | 24 | 0.54 | 156 | 22.0 / 26.2 / 22.9 | 10.7 | **0.98, 327 s (freeze)** |
| `evidence_gate=1` | 64.64 | 48 | 0.56 | 173 | 23.3 / 21.8 / 20.4 | 19.9 | 0.00, 13.5 s |
| `bl_coast_ms=2000` | 65.45 | 50 | 0.75 | 212 | unchanged | | unchanged |
Tail and no_pulse swaps are BarCadence (`bl`, 183 of 211 tail swaps; `wd` 17, `blh` 11):
`bl_heard` lets them through because any onset (a word, a note) counts as heard. The coast
length is not what keeps them alive. `calm_enabled` repeats its 2026-10 failure on phone-mic
music (calm 98 % of a clear-beat session). The missing piece is a pulse/no-pulse decision that
works on a PHONE microphone; the corpus traces are harness (clean) audio.

### What the measure still needs
Phone-mic traces with labels: `TRACE=1 make device-test` on the Android phone + speaker (no
build) for the no_pulse corpus tracks, plus new recordings: speech, shouting/cheering, applause,
a song that stops into a quiet room, a song that fades, a pause between two songs.

## Next (steps 2–3, not started)
One music state (MUSIC / NO PULSE / SILENCE) owned by ShowClock, read by every effect, from
the existing pieces (BeatPresence regularity, PulseState, EvidenceGate), calibrated on the
phone-mic traces; the clock confidence drops when beats are not heard; end = no swap after the
last heard beat. Dark flag, eval gate + the field freeze check (`field_eval.py`).

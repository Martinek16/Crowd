# issue-106 — Guest acoustic-lag measurement (groundwork for "Prostor")

Owner direction 2026-12-11 (thread "Izboljšaj svetlobne efekte"): replace Val with an effect
users do not need to be taught; chosen direction "Prostor" — a light wave from the stage to the
back of the crowd, using how much later each phone hears the beat (~2.9 ms per metre). Guests
use the mic only when the host picks Prostor (owner decision card); a guest who refuses falls
back to a downbeat flash.

## Step 1 (this change): silent measurement, dark `alag_enabled`

| Piece | What |
|---|---|
| `lib/audio/acoustic_lag.dart` | Pure module. Reference = host next beat in host time (`syncTick.hostTimeMs + msToNextBeat`), fresh <= 150 ms, host grid locked. Sample = guest onset edge (adaptive threshold on raw onset) mapped to host time minus nearest host beat, wrapped ±½ beat; > 0.35 beat dropped as off-beat. Median + IQR of the last 64. |
| `AudioReactiveController.featuresOnly` | Guest mic frames go to `featuresStream` only; the shared analyzer (fed with the HOST's features on a guest) is untouched. Reset on dispose and on any non-guest start. |
| `visualizer_screen` | Guest with the flag: ask mic, start capture, feed frames + references; stop on pause, restart on resume; session end writes `alag` event. |
| `SessionEventLogger.logAcousticLag` | `alag` event, independent of sync telemetry. |

Design reviewed by technical-architect (2026-12-11): CHANGE applied — anchor not used (drifts
with `hgs_enabled` off); `logSyncSummary` is gated on sync telemetry, so a separate event.

## Known confounds (not corrected in the app)
Per-device mic input latency 10–40 ms (Android partly compensated by native timestamps, iOS
not); one-way clock bias a few ms (turn on `ts2_enabled` for the test); reverberant onset smear
far from speakers. Corrected per model in the webapp from `cap_lat` + model; raw ms only.

## Field test
Host near the speaker. Two guests, same model if possible: one ~2 m, one ~20 m from the
speaker, 10 min of steady 4/4 music, `alag_enabled=1` (+ `ts2_enabled=1`). Then swap the two
guests' positions for 10 min (cancels per-phone latency). Pass: `alag_med_ms` difference
between positions ≈ 50 ms ± 10, IQR < 25 ms.

## Revert
`alag_enabled=0`.

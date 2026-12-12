# issue-110 — published tempo leaves the tempo rails (44 / 211 BPM)

## Field (1.0.0+154, iPhone 12, 2026-12-12)
Session 25996a56 (32 min): published tempo 44.0 BPM from 25:13 to 28:00 (bex voter adopted
after the octave hold, voters [88, 88.8, 44, 176.5]) and 211.3 BPM once at 26:50. Live rails
are `bpm_range_min` 80 / `bpm_range_max` 192. The rails only bound the IOI detector
(`beat_detector.dart`); bex, tc_consensus, bank veto, octave release and tjh can publish any
value. At 44 BPM the colour cadence ran at half the music for ~3 min.

## Change
`lib/audio/tempo_range_fold.dart` (`trf_enabled`, dark): after `jumpHold.onFrame` in
`AudioAnalyzer`, an out-of-range published tempo is folded by octaves into the rails (nearer
rail only if the band is narrower than an octave). Stateless, bit-exact in range / off.
Telemetry: `trf` event {n, bpm} (protected from the event cap), `trf` in `remote_cfg`.

## Not in this change
The IOI detector parking on one value for minutes (183.2 / 176 / 114 in 25996a56, 7756fed7,
4745c20d) is the larger cause of tempo jumps. Not understood well enough for a fix yet; needs a
native trace replay. Out of scope here.

## Tests
`test/audio/tempo_range_fold_test.dart`: off by default, field values, in-range bit-exact,
no-tempo pass-through, extreme values, narrow rails, broken rails, config parsing, reset,
analyzer fan-out.

## Eval
Dark flag, off arm bit-exact, so the eval gate is unaffected with the flag off. `make eval`
with `trf_enabled=1` not run (corpus is only on the owner's PC): UNVERIFIED.

## A/B
B arm `trf_enabled=1`: no `bpm_jump.to` outside 80-192, fewer cadence drops where the tempo had
left the rails. Revert: `trf_enabled=0`.

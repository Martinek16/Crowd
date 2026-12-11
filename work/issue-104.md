# issue-104 — Effects: Flash short blink, sharp Pulse, Val instead of Flow, Half opposite

## Situation (owner, 2026-12-11)
Owner asked for a per-effect redesign after research on concert/crowd lighting
(spec doc: https://claude.ai/artifact/U7jFFxFBVQArXmffGmd1F9). Key finding: from a
distance each phone is one pixel, so only whole-screen colour/brightness reads.
Basic stays as it is (palettes already tuned: dL <= 0.45, 334 ms floor). Colours come later.

## What (all dark, default OFF, one key each)
| Key | Effect | Behaviour when 1 |
|---|---|---|
| `fe_blink` (+ `fe_blink_on_ms` 60–300, def 120; `fe_blink_drop_beats` 0–8, def 4) | Flash | Torch snaps ON ~120 ms on chosen beats, dark between. Every beat < 100 BPM, every 2nd at 100–140, every 4th > 140; energy < 0.3 doubles the stride; a drop blinks every beat for one bar; no pulse / silence = off. Followers blink on the host's rising edge and end the blink themselves (a lost OFF packet cannot hold the torch). |
| `pe_sharp` | Pulse | Plain colour-A background, one thick hard-edged colour-B ring per beat (every 2nd > 140 BPM), max 2 on screen, >= 400 ms between rings, no bloom/gradient; thinner when quiet; no pulse = one dim ring per `pe_ambient_ring_ms`. |
| `val_enabled` | Flow (BarsEffect) | "Val": colour A in the first half of the bar, B in the second (pure function of the shared bar grid, so phones agree); the new colour wipes up from the bottom with a hard edge over half a beat (200–600 ms); drop = flip every beat for one bar; no pulse holds; wipes >= 400 ms apart. |
| `grp_invert_enabled` | group | Shows the "Half opposite" switch under Public on the setup screen (cached config) and arms the behaviour in the show. Host sends the choice in `settingsSync` byte 16 (older guests read <= 16 bytes). Each guest falls in one half at random (host always in the plain half); the inverted half paints A/B swapped; in Flash blink mode it blinks half a blink period after the host, in legacy toggle mode it runs the toggle inverted. |

## Safety
Torch ON edges still pass `VisualSafetySeam.admitTorchToggle` (334 ms hard floor from the
previous OFF): ON-to-ON >= 454 ms, <= 2.2 flashes/s. Sharp rings and Val wipes have a
400 ms floor (<= 2.5/s). Rings and wipes go through `FlashLimiter.clampSafeRed`.
Tests: `test/features/visualizer/effects_v104_test.dart` (19 tests, incl. 200 BPM drops).

## A/B expectation
Field, one evening per arm on the same playlist: Flash `fe_blink=1` — `swap_count` per
minute in Flash drops (fewer, shorter states); owner judges "concert light vs flashlight".
Pulse/Val are looks: owner's visual judgement near and at 5+ m. Half opposite needs >= 3 phones.

## Not done / unverified
No `make eval` (corpus audio is not in the cloud container; Basic and the default paths are
unchanged, so eval scores cannot move with the flags off). Not built, not run on a phone.
Inverted Flash half: during a drop the host blinks every beat but the delayed half still
uses the normal half-period, so it may land on a host blink for that one bar (QA minor 5).
Torch rise time per phone is unmeasured: measure with two phones before `fe_blink=1` for all.

## Revert
Flags to 0 (or remove keys) via `tools/cfg_write.sh`; code: `git revert <merge sha>`.

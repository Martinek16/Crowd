# issue-130 — Visual redesign of Pulse v2 and Flash punch (behind `pe_v2`, `fe_punch`)

## Status
Values written before implementation (owner request 2026-12-14 22:58). Dark: only the
already-dark `pe_v2` / `fe_punch` paths change. With both flags at 0 nothing changes.
Live config is NOT touched (other A/B tests are running there).

## Motivation (owner, 2026-12-14)
- Pulse v2 (issue-129) looks like "a sun with rays": a fixed core in the middle with
  rings coming out of it, plus a pop and an anticipation shrink. Rings stop at
  `0.47·S` and fade with alpha. Goal: simple, smooth, modern; good up close, at 5 m and
  as a group of 100 phones.
- Flash punch (issue-128) fades the torch in visible stairs (4–6 quantised steps).
  Goal: like a concert light: full on the hit, then smoothly to fully off.

## Pulse — chosen values (`pe_v2 = 1`)
Units: `S` = shorter screen side, `Rc` = centre-to-corner distance (half diagonal, in S;
1.19 on a 9:19.5 phone, 0.71 on a square). All times in ms.

1. **No core, no pop, no anticipation, no background mix, no alpha.** `pe_v2_bg` is
   still parsed but has no effect in this design (only colours A and B, opaque).
2. **Ring from nothing.** Outer radius `Ro(t) = Rc · E(u)`, `u = (t − t_birth) / L`.
   While `Ro ≤ w` the ring is a filled disc of radius `Ro`; after that a ring with outer
   edge `Ro`, inner edge `Ro − w`. The ring is removed once its inner edge passes the
   corner (`Ro − w ≥ Rc`) — it has left the screen.
3. **Easing (never stops at the edge).** `E(u) = (1 − (1 − u/U)^p) / (1 − (1 − 1/U)^p)`
   for `u ≤ 1`, linear continuation with the end slope for `u > 1`; `p = 1.5`,
   `U = 1.5625`. Speed at the corner = 0.6 × start speed, the same ratio as the width
   thinning, so the ring never "parks" at the edge.
4. **Width.** `w0` (in S) by section: quiet 0.06, normal 0.10, drop 0.15; × 1.3 on an
   accent (shared `AccentSelector` through `MusicalFrame.isAccentBeat` / drop edge —
   the same source as Flash). Thins with travel: `w(u) = w0 · (1 − 0.4 · min(E, 1))`
   → 0.6 × at the corner. Measured (phone 9:19.5, w0 0.10): lit share of the screen is
   0.1 % at birth, 6 % at u 0.2, **peak 11 % at u ≈ 0.4** (ring touching the long
   edges), 6 % at u 0.8. So from far away the brightest moment is ~0.4·L after the beat,
   not on it — opaque rings that grow cannot peak at birth; thinning only softens the
   late part. Flagged for the phone review at 5 m.
5. **Rhythm from the music.** Ring on every `stride`-th beat of the shared ShowClock
   grid, stride chosen on bar edges only:
   - quiet / normal: stride 1 at ≤ 110 BPM, else 2;
   - drop: stride 1 at ≤ 150 BPM (beat ≥ 400 ms), else 2;
   - interval `I = stride · beat`, hard floor 400 ms (500 ms when B is saturated red).
6. **Travel time.** `k = lerp(2.5, 1.6, (bpm − 70) / 80)` clamped (70 BPM → 2.5,
   150 BPM → 1.6). `L = clamp(k · I, 900, 3200)`, then `L ≥ 1.6 · I`.
7. **Smoothness rule (30 fps).** Owner rule: edge jump per frame at 30 fps ≤ ~2 % S,
   "otherwise slow down or thicken". At `L = 900` on a phone the edge covers 1.2 S in
   0.9 s, i.e. 4–5 % S per 30 fps frame, so 2 % absolute would force `L ≥ 2.3 s` at
   every tempo. Chosen reading: jump ≤ max(2 % S, ½ · current width) — a thick ring
   overlaps itself between frames ("odebeli"). Speed and width both shrink with travel
   (0.6× at the corner) but not in the same ratio mid-way, so the shortest allowed `Ljud`
   is taken over the whole path (sampled; judged at 34 ms for margin).
   Order: first slow down (`L = max(L, Ljud)`) up to `2.6 · I` (keeps ≤ 3 rings); if that
   is still too short, thicken (smallest `w0` that fits, max 0.20). A missed beat that
   would leave no ring on screen within 120 ms gives a fill ring (not a beat: no `pu`).
8. **At most 3 rings.** A 4th birth only replaces the oldest ring if that one has left
   the screen; otherwise the birth is skipped (three rings are on screen anyway). A
   visible ring is never cut mid-flight (QA: after a stride drop old slow rings are still
   out).
9. **Clock-pure.** Ring radius/width are pure functions of `now − t_birth`. The render
   clock is the monotonic session clock plus a slowly slewed offset to the audio clock
   (≤ 2 ms correction per frame, snap if off by > 500 ms) — never a sum of `deltaTime`.
   Same time ⇒ same picture at 30/60/120 fps.
10. **No pulse / silence.** NO PULSE (after the existing 2 s loss hold + 2-bar coast):
    one ring every 4 s, `L = 5000`, width 0.06. Silence: one ring every 8 s,
    `L = 10000`, width 0.06. Never a blink; something always moves slowly.
    Coast keeps the last interval with quiet width. Zero `pu` events outside a
    confident pulse (unchanged).
11. **Safety unchanged.** ≥ 400 ms between births (≥ 500 ms for saturated red B),
    `FlashLimiter.clampSafeRed(B)`, ≤ 3 rings.

## Flash — chosen values (`fe_punch = 1`)
1. **Every hit at full level** (1.0). No energy/downbeat peak scaling, no accent hold
   boost: all hits equal; only how often and how long they fade differs.
2. **Smooth only if the device can.** `steps = torchLevelSteps` (iOS 100 = continuous;
   Android 13+ `FLASH_INFO_STRENGTH_MAXIMUM_LEVEL`; else 1).
   - `steps ≥ 16`: hold at 1.0, then a smooth perceptual fade to 0:
     `level(x) = (1 − x)^2.2`, `x = t_fade / fade` (gamma 2.2 ⇒ perceived brightness
     falls ~linearly). Points every `fe_punch_tick_ms` (default 33, clamp 25–80),
     rounded to the nearest device level, a point is scheduled ONLY when the level
     changes; OFF as soon as the curve rounds to 0 (at the latest at hold + fade), so a
     16-level torch does not sit on its lowest level for a long tail.
   - `steps < 16`: NO fade at all — clean ON (1.0) for `ON = clamp(hold + 0.3·fade,
     150, 300)`, then OFF. A stepped fade is never produced.
3. **Lengths (unchanged formulas).** `gap` = time to the next flash;
   `hold = clamp(0.10·gap, 60, 150)`, `fade = clamp(0.45·gap, 250, 900)`.
4. **When.** Accent positions from the shared `AccentSelector`, else section stride
   (unchanged). Hard floor 360 ms between hits (unchanged).
5. New key: `fe_punch_tick_ms` (25–80, default 33) — update interval of the smooth fade.
   It is a safety lever in case a phone's torch driver dislikes ~30 calls/s.

## Tests (mandatory, per owner)
- Pulse: frame snapshots at 70 / 120 / 170 BPM × 30 / 60 / 120 fps — the same instant
  gives the same ring geometry at every fps.
- Pulse: during a confident pulse at every rendered frame ≥ 1 ring on screen, and at
  every birth the previous ring has not left the screen.
- Pulse: 30 fps edge jump ≤ max(2 % S, ½ w) at every frame; ≤ 3 rings; ≥ 400/500 ms
  between births; zero `pu` in NO PULSE and silence; slow rings in NO PULSE/silence.
- Flash: the level sequence never increases during a fade; with steps < 16 the output
  is only 1.0 and 0.0; all hits start at 1.0; tick spacing ≥ `fe_punch_tick_ms`.
- Flags off: `pe_v2 = 0` / `fe_punch = 0` paths unchanged (existing tests).

## Not verified here (needs the phone)
Looks (close up, 5 m), real torch smoothness on iPhone 12 and on an Android 13+ phone,
torch driver load at ~30 calls/s. `make eval` is not runnable in the cloud (no corpus
audio); this change touches only effect rendering, not the beat pipeline.

## Expected field effect
Webapp rating (0–10) for Pulse/Flash sessions should not drop (beat timing is not
changed); the judgement here is visual and comes from the phone review.

## Revert
`pe_v2 = 0` and/or `fe_punch = 0` in `dsp_config` (old paths), or revert the commit.

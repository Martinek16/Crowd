-- 2026-08-14 — se_color_anchor_fold_ms: make the downbeat-anchor floor
-- tempo-dependent so the colour changes on every tempo beat at normal tempi.
--
-- Field report: "it skips a lot, the change comes every few beats and it looks
-- very strange — it should be on every tempo beat unless the tempo is really so
-- fast that changing that often makes no sense."
--
-- Mechanism. se_color_anchor_downbeat (live since 2026-08-05) routes the colour
-- through anchoredStrideAllows with a hard minStride of 2. That floor applies at
-- EVERY tempo, so the colour has been changing on every other tempo beat for the
-- whole 1.4.4-1.4.7 series: measured swaps-per-beat is 0.45-0.54 in every
-- session, and blocked_share is only 0.9-8.6 %, so the floor — not the phase
-- gate, not the block reasons — is what withholds the swaps.
--
-- The floor was the right fix for its own problem (cov_reg 0.49, session
-- 295ada5b: random 1-or-2-beat gaps from the evidence-first FIRE pattern). Its
-- regularity comes from riding a bar-anchored subdivision, and a stride of 1 is
-- still a bar-anchored subdivision — every fired beat is a swap beat, so the
-- cadence stays regular while the rate doubles.
--
-- se_color_anchor_fold_ms makes the floor conditional on beat length: the floor
-- stays 2 while a beat is shorter than this value, and drops to 1 otherwise.
-- 320 ms = 187.5 BPM. Measured BPM-window distribution over the last 10 days:
-- <150 BPM 79.8 %, 150-165 2.2 %, 165-176 10.8 %, 176-188 2.1 %, 188-200 5.2 %,
-- >=200 0 %. So ~95 % of windows move to colour-on-every-beat, while the
-- 188-200 band — dominated by session 8f6edc9b sitting at exactly 192.0 for
-- 14 min, i.e. a double-tempo octave lock, not real fast music — keeps folding
-- to the true musical beat. Genuinely fast DJ material above 187 BPM also folds,
-- which is the intent: at that rate a colour per beat is not watchable.
--
-- What does NOT change. The half-beat rejection stays: se_color_min_gap_frac
-- (0.9 on the fleet) still rejects any swap closer than 90 % of a beat, so the
-- disturbing off-beat/half-beat changes cannot come back. Consecutive fired
-- grid beats sit a full beat apart, so 0.9 passes them. Evidence-first is
-- untouched —
-- only fired beats reach the gate. The same floor is applied in strideForBpm, so
-- the group shared grid cannot drift from the solo cadence.
--
-- A/B expectation: swaps-per-beat rises from ~0.50 to ~0.9 on sessions whose
-- BPM stays under 187, and stays near 0.5 on octave-locked/fast sessions.
-- Cadence mode should move from 2 beats to 1 beat and mean gap toward ~1.1.
-- goff, sphase and off_mean must NOT move — nothing about WHEN a fire happens
-- changes, only whether a fired beat is allowed to carry a colour.
--
-- REVERT: update public.dsp_version_config set se_color_anchor_fold_ms = 0
--         where app_version = '1.4.7';

alter table public.dsp_version_config
  add column if not exists se_color_anchor_fold_ms double precision;

comment on column public.dsp_version_config.se_color_anchor_fold_ms is
  'Beat length (ms) at or above which the downbeat-anchor stride floor drops '
  'from 2 to 1, i.e. colour on every fired beat. 0/null = legacy fixed floor '
  'of 2 at every tempo. Clamped to [0, 600] in Dart.';

update public.dsp_version_config
  set se_color_anchor_fold_ms = 320
  where app_version = '1.4.7';

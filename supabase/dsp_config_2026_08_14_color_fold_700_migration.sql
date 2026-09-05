-- 2026-08-14 — se_color_fold_min_ms 380 -> 700 (1.4.7). Config only, no build.
-- Owner report: "preveckrat menja, na vsak drug beat; naj na vsakega vecjega,
-- ne te polbete, glede na tempo."
--
-- Measurement (the two sessions on the current build):
--   054ead9d  121 BPM  1.00 swaps/beat  mean colour interval 508 ms
--   ca2d85d9  124 BPM  1.36 swaps/beat  mean colour interval 654 ms
-- Rescue paths are not the cause: wd 5/8, tx 2/1, ucm 0 against ~1000-1700 uc.
--
-- Why the rate is that high: the fold is a millisecond target, stride =
-- ceil(foldMinMs / beatMs). At 380 ms and a 490 ms beat the stride is 1, so the
-- limiter permits a colour change on EVERY beat from 158 BPM downward. The
-- 380 value was chosen on 2026-08-05 to lift the rate off 0.49/beat, which read
-- as skipping; it overshot in the other direction.
--
-- 700 ms puts the stride at 2 across the whole band this material runs:
--   121 BPM (496 ms beat) -> 2 -> 992 ms      170 BPM (353 ms) -> 2 -> 706 ms
--   138 BPM (435 ms)      -> 2 -> 870 ms      190 BPM (316 ms) -> 3 -> 947 ms
-- The interval therefore stays inside [700, 700 + one beat) at every tempo and
-- across the octave — a doubled grid cannot halve it. With
-- se_color_anchor_downbeat = 1 the cadence is anchored to the first beat of the
-- bar, so a stride of 2 lands on beats 1 and 3: the accented beats, which is
-- what "every bigger beat, not these half-beats" asks for.
--
-- se_color_anchor_fold_ms stays at 380. Its clamp is 600 ms, and at these tempi
-- the fold already returns the larger stride, so raising it would change
-- nothing while making two levers move at once.
--
-- A/B expectation: swaps/beat 1.00-1.36 -> ~0.5, mean colour interval 508-654
-- -> 700-1000 ms. avg_bpm, goff, goff_sd and the sphase shape must NOT move —
-- this lever changes HOW OFTEN the colour commits, never where in the beat.
-- Kill signal: the owner reports the colour now stands still / skips, or
-- swap_drought rises.
--
-- REVERT: update public.dsp_version_config
--            set se_color_fold_min_ms = 380 where app_version = '1.4.7';

update public.dsp_version_config
  set se_color_fold_min_ms = 700
  where app_version = '1.4.7';

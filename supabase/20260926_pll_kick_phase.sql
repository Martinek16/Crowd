-- 2026-09-26 — pll_kick_phase: native PLL on the kick-mixed signal (dark; NULL = off).
-- Needs nb_v2. The PLL phase correction, post-break snap and onset beat trigger
-- hear the same kick-mixed input as the v2 bank; the adaptive beat threshold
-- learns on it. Full-band OSF let the PLL settle on the open hat / the "and"
-- (golden b1/b2/t2/x2 mean phase +0.41..+0.49 beat).
-- native_sim, all golden WAVs, full chain with fast_start: swaps on target
-- (-145..-25 ms) 40 % -> 68 %; noise/speech unchanged. Logged remote_cfg.pkp.
alter table dsp_version_config
  add column if not exists pll_kick_phase double precision;
comment on column dsp_version_config.pll_kick_phase is
  'Native PLL on the kick-mixed bank input (needs nb_v2). 0/NULL = off. Logged remote_cfg.pkp.';

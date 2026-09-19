-- 2026-09-19 — G1: the commit window follows the LEAD instead of a fixed
-- fraction of the beat. Four parts, one package, with a mandatory order.
--
-- ROOT CAUSE. The phase-guard commit window is a FRACTION of the beat and the
-- fire lead is MILLISECONDS, so they coincide at exactly one tempo and diverge
-- everywhere else:
--
--     window_ms = prox x 60000 / BPM     <- shrinks with tempo
--     lead_ms  ~= constant 77.7-90.7     <- flat
--     coincide at BPM = 60000 x prox / lead ~= 106
--
-- Locked median is 132.6 BPM, so ~90 % of locked time runs with the lead aimed
-- where the window will not accept it. At 144 BPM the lead aims at phase 0.784
-- and the window opens at 0.850 — 27.5 ms outside. Every such FIRE is parked by
-- construction (75.3 % of locked commits are parked) and then released by
-- whichever comes first: the phase crossing 0.85, landing EARLY in b6, or the
-- isBeat edge at phase ~0, landing LATE in b0. Two release triggers, two peaks,
-- 52-104 ms apart. Build 67 locked: 34.5 % at b6, 32.2 % at b0+b1. That is the
-- owner's "sometimes late, sometimes early" — not instability, two mechanisms
-- disagreeing.
--
-- WHY THIS DIRECTION AND NOT THE OTHER. Making the lead a fraction of the beat
-- was costed and rejected: mic-to-photon is ~70-100 ms and does NOT scale with
-- tempo, so a fractional lead gives 62.5 ms at 192 BPM and puts the show
-- genuinely late — and late is detected ~3x sooner than early (BT.1359, ~45 ms
-- against ~125 ms). The quantity that must stay constant is physical and in ms;
-- the quantity that must adapt is the tolerance. Only this direction removes
-- the divergence instead of relocating which tempo is correct.
--
-- THE PARTS.
--   se_pg_window_lead        1 = derive the early half-width from the EFFECTIVE
--                            lead (not the target — the lead is adaptive and a
--                            window pinned to the target drifts out of contact
--                            with it the moment the loop moves).
--   se_pg_window_margin_ms   how far the window must exceed the lead. Named and
--                            configurable rather than baked in, because it is
--                            the only thing keeping an adaptive lead inside a
--                            window that follows it. Default 10, clamp 0-60.
--   se_pg_lag_skip_parked    1 = a parked commit is excluded from the lag
--                            sample. The park is the guard's own deferral, not
--                            pipeline delay, and feeding it back is circular:
--                            park raises lag, lag raises lead, higher lead aims
--                            further outside the window, which makes more
--                            parks. Measured lag 43-49 ms against
--                            afl_lag_max_ms = 25, so half of it was already
--                            being returned.
--                            *** MUST NOT BE SET WITHOUT se_pg_window_lead. ***
--                            Alone it removes ~25 ms of lead that is crudely
--                            offsetting a real delay and the show lands later.
--   afl_min_lead_ms          positive floor under the adaptive lead. DEFAULT
--                            UNCHANGED AT -80 so this build is inert.
--
-- THE FLOOR IS A TRADE, NOT A FREE GUARD. Two sessions want opposite signs.
-- b9cb988c ran a lead of 6.3-41.5 ms for its whole length (mean 38.1, all 18
-- locked windows under 45) and produced the worst phase in the dataset —
-- 23.4 % before the beat against 67.7 % after, where the fleet is ~60/25. That
-- is 1 session in 15 and it is the owner's complaint in its purest form; it
-- argues for a floor at ~20 ms, the measured cap_lat that is compensated
-- nowhere (se_lat_cal_enabled = 0). But ce25d0f3 is why the floor is negative
-- in the first place: goff pinned at -160 ms, and a [0..] clamp saturated and
-- left every fire ~160 ms early. Set it knowingly.
--
-- KNOWN DEPENDENCY, recorded not solved: the window now follows the lead, and
-- the lead follows emaGoff, which tracks avg_thresh at r = -0.707 — partly a
-- detector artefact. Lead and window now move TOGETHER under a threshold
-- excursion instead of apart. Better than the divergence it replaces, but no
-- longer an independent control. afl_min_lead_ms is the protection.
--
-- PRE-REGISTERED, SPLIT BY TEMPO (a pooled result would hide exactly the
-- failure mode being fixed — that one pair of numbers only works at one tempo).
-- Bands: <106 BPM (11.7 % of locked windows, mean 88.1), 106-140 (45.7 %,
-- mean 122.7), >140 (42.6 %, mean 169.8).
--   primary    sphase b0+b1 late peak must FALL (build 67 32.2 %, build 61
--              20.6 %); b6+b7 must RISE toward the build-61 65.5 %; report all
--              EIGHT buckets, because the claim is that two peaks become one.
--   secondary  parked share must fall materially from 75.3 % locked. If it does
--              not, G1 did not reach the mechanism.
--   secondary  measured lag must fall from 43-49 ms toward ~10 ms once the park
--              is excluded, and the lead must NOT fall with it by more than the
--              floor allows.
--   guard      unlocked behaviour must not move (se_uc_locked_only and
--              se_pg_drifting are both 0, so this should be trivially true —
--              assert it anyway).
--   guard      blocks.abs must not rise. Baseline build 61 locked 0.014 per
--              window, drifting 0.036, searching 0.000.
--
-- KNOWN REGRESSION, visible before rather than after: at 80 BPM a 100 ms window
-- is NARROWER than today's 0.15 x 750 = 112.5 ms, so slow material gets
-- slightly more parking. That population is 11.7 % of locked windows.
--
-- Logged as pgw / pgm / pgl2 / aml — se_* and afl_* parse their own prefixes,
-- so remote_cfg.n can never show any of them arrived.
--
-- Dark launch: NULL / 0 everywhere = today's behaviour, byte-identical.
-- Revert: se_pg_window_lead = 0 (the others are inert without it).
alter table dsp_version_config
  add column if not exists se_pg_window_lead double precision,
  add column if not exists se_pg_window_margin_ms double precision,
  add column if not exists se_pg_lag_skip_parked double precision,
  add column if not exists afl_min_lead_ms double precision;

comment on column dsp_version_config.se_pg_window_lead is
  'Phase-guard commit window derived from the effective fire lead in ms instead '
  'of a fixed fraction of the beat. 0/NULL = fixed fraction (se_phase_guard_prox). '
  'Fixes the window/lead unit divergence that coincides only near 106 BPM.';
comment on column dsp_version_config.se_pg_window_margin_ms is
  'How far the commit window must exceed the effective lead, ms. Default 10, '
  'clamp 0-60. Only meaningful with se_pg_window_lead = 1.';
comment on column dsp_version_config.se_pg_lag_skip_parked is
  'Exclude parked commits from the AdaptiveFireLead lag sample. 0/NULL = legacy. '
  'MUST NOT be set without se_pg_window_lead = 1.';
comment on column dsp_version_config.afl_min_lead_ms is
  'Positive floor under the adaptive fire lead, ms. Default -80 (unchanged). '
  'Clamp -80..60. A trade: protects b9cb988c, re-risks ce25d0f3.';

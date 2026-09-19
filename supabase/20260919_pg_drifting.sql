-- 2026-09-19 — `se_pg_drifting`: the mid-beat guard judges a drifting grid too.
--
-- The pre-lock defect is the PHASE, not the rate. Measured on 1.6.2+61 (four
-- sessions of 2026-09-18, 204 min locked):
--
--   * unlocked cadence 51.6 commits/min against the locked 44.2 — the start-up
--     is NOT faster than the settled show;
--   * 24.9 % of drifting swaps land in the middle half of the beat (sphase
--     b3+b4) against 2.0 % locked.
--
-- Every damper that would fix that is locked-only — this guard, the colour fold
-- (`se_fold_locked_only`), the downbeat anchor — so before the lock there is
-- nothing at all between a chain FIRE and a colour swap.
--
-- `se_uc_locked_only` attacked the rate instead and was reverted the same day:
-- session d09df513 (29 s, never locked, bpmConfidence 0.563 -> 0.776 without
-- crossing) left the watchdog as the only colour producer, sgap_ms_p50 = 4500.
-- This flag moves a mid-beat colour to the next grid edge rather than removing
-- it: the park always commits, at the edge or at the bounded expiry, and the
-- brightness still pulses where it was parked.
--
-- NEVER searching, at any setting, enforced in code and asserted in tests. Swap
-- phase by state, share in the two on-grid buckets b6+b7 where chance is 25 %:
-- locked 65.5 %, drifting 49.4 % (clearly above chance), searching 29.3 %
-- (indistinguishable from uniform, n = 75). Withholding on a searching phase is
-- withholding on noise, which is exactly how the previous flag went dead.
--
-- The expiry runs from the FIRST park, not the last. A mid-beat run re-arms the
-- branch on every FIRE, and refreshing the clock each time would push the
-- never-freeze expiry out for as long as the run lasted. Locked keeps the
-- legacy refresh, so the flag cannot move it. Bound either way: expiry is
-- 1.5 beats and the live bpm range is 80-192, so 469-1125 ms — far under the
-- 4500 ms watchdog.
--
-- PRE-REGISTERED MEASUREMENT:
--   primary    sphase b3+b4 share in windows with clock != locked.
--              Baseline 24.9 % drifting / 22.7 % searching; target toward the
--              locked 2.0 %. Searching must NOT move — it is out of scope.
--   secondary  swaps/min in unlocked windows must NOT fall materially
--              (baseline 51.6 drifting / 15.5 searching). A fall means the
--              colour was moved out again in a new disguise, and that is a
--              failure whatever the phase did.
--   secondary  sgap_ms[0] (<250 ms) and sgap_ms[1] (250-350 ms) — this adds one
--              entry path to the known boundary double-swap (a drifting park
--              released exactly as the lock lands, then `cm`). Build-61
--              baseline: b0 = 0 of 8963 locked gaps, 0 of 206 drifting, 0 of 84
--              searching; b1 = 12 locked (0.13 %), 31 drifting. Any b0 at all
--              is new. NOT gap_p05 — that field is built from _visualGapsMs and
--              counts brightness pulses, so 97.6 % of locked windows already
--              read under the 334 ms colour floor and it cannot answer this.
--   guard      locked windows unchanged: cm+cmp share 98.31-99.56 %,
--              swap_interval_cv 0.178-0.237, sphase b3+b4 0.85-3.12 %.
--   Sessions that NEVER lock are first-class data, reported separately every
--   time: d09df513 is the case the previous flag turned into a dead screen and
--   the case this one has to serve.
--
-- Parses its own `se_` prefix, so `remote_cfg.n` cannot show it arrived. Logged
-- explicitly as `pgd`.
--
-- Dark launch: NULL / 0 = locked-only, as today. Revert: 0 or NULL.
alter table dsp_version_config
  add column if not exists se_pg_drifting double precision;

comment on column dsp_version_config.se_pg_drifting is
  'Mid-beat phase guard also judges a DRIFTING grid (never searching). '
  '0/NULL = locked-only, as today. 1 = a mid-beat chain FIRE parks its colour '
  'for the next grid edge while drifting instead of committing off-beat; the '
  'park always commits, at the edge or at the 1.5-beat expiry. '
  'Logged as remote_cfg.pgd.';

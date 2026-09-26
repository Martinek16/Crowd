-- 2026-09-26 — native PLL follows the published Dart tempo (dark; NULL = off).
-- pll_tempo_inject  Kotlin/Swift: PLL period blends (0.04/hop) toward the tempo
--                   Dart sends via setPublishedTempo while it is < 3 s old, not
--                   toward the bank winner / memorisedBpm. Phase still from onsets.
-- Telemetry (always): beat_sample.pbpm (PLL tempo), pll_sd (PLL phase sd at
-- BarCadence swaps); remote_cfg.pti.
alter table dsp_version_config
  add column if not exists pll_tempo_inject double precision;
comment on column dsp_version_config.pll_tempo_inject is
  'Native PLL period follows the Dart-published tempo. 0/NULL = off. Logged remote_cfg.pti.';

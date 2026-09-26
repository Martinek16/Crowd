-- 2026-09-26 — BarCadence source-consistency gate (dark; NULL = off).
-- bl_src_consistency  when the native PLL tempo and the arbiter tempo disagree by
--                     more than bl_src_tol and not by an octave (2:1 / 1:2 ±3 %),
--                     ignore the grid's phase and run the flywheel on the arbiter
--                     tempo (golden t1/t2: native locks 85 = 128 × 2/3).
-- bl_src_tol          default 0.03, clamp 0.01-0.2
-- The `src_mismatch` event {r, ms} is logged regardless of the flag.
alter table dsp_version_config
  add column if not exists bl_src_consistency double precision,
  add column if not exists bl_src_tol double precision;
comment on column dsp_version_config.bl_src_consistency is
  'BarCadence ignores PLL phase while native tempo != arbiter tempo (not octave). 0/NULL = off. Logged remote_cfg.blsc.';
comment on column dsp_version_config.bl_src_tol is
  'Tempo disagreement tolerance for bl_src_consistency. Default 0.03, clamp 0.01-0.2.';

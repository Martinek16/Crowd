-- 2026-09-26 — fast_start: one start instead of two (dark; NULL = off).
-- Colour A holds until the first Dart IOI tempo (0.3-1.9 s offline), then
-- BarCadence runs on the Dart tempo/phase; when the clock comes into scope the
-- same flywheel continues under the grid (no reset). The wake swap and the
-- beat-less path stand aside until the chain leaves its regime debounce.
-- Never-freeze: no Dart tempo within 5 s -> the old start (watchdog) runs.
-- Swaps of the fast start log path 'fs'. Logged remote_cfg.fst.
alter table dsp_version_config
  add column if not exists fast_start double precision;
comment on column dsp_version_config.fast_start is
  'Start BarCadence on the Dart IOI tempo, hold colour A until then. 0/NULL = off. Logged remote_cfg.fst.';

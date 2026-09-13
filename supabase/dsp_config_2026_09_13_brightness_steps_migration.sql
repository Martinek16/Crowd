-- §18.1-a — screen brightness in steps, not continuously.
--
-- Seven keys, all read by lib/features/visualizer/brightness_steps.dart.
-- Every value here is IDENTICAL to the module's compile-time default, which is
-- the point of §12.6: the row is how the value is MOVED for an A/B, never how
-- it becomes correct. A build that reads no config must behave the same as one
-- that reads this row unchanged.
--
-- `brt_stepped = 0` everywhere: dark launch. The write gate (`brt_write_eps`)
-- runs in BOTH modes, so `brt_writes_min` / `brt_dhist` have an A arm from the
-- first session, before the mode is ever switched on.
--
-- Column names are `brt_*`, matching the existing `brt` telemetry field.
-- NOT `br_*`: `brand_enabled` / `brand_amplitude` already own that prefix and a
-- prefix match would collide.

alter table public.dsp_version_config
  add column if not exists brt_stepped      double precision,
  add column if not exists brt_levels       double precision,
  add column if not exists brt_level_low    double precision,
  add column if not exists brt_hysteresis   double precision,
  add column if not exists brt_dwell_ms     double precision,
  add column if not exists brt_ramp_ms      double precision,
  add column if not exists brt_write_eps    double precision;

comment on column public.dsp_version_config.brt_stepped is
  '18.1-a: 1 = brightness moves in discrete levels, 0 = continuous tracker (default)';
comment on column public.dsp_version_config.brt_levels is
  '18.1-a: how many discrete levels the floor->ceiling range is cut into (2..8)';
comment on column public.dsp_version_config.brt_level_low is
  '18.1-a: where the lowest level sits, as a fraction of the range (0.05..0.95)';
comment on column public.dsp_version_config.brt_hysteresis is
  '18.1-a: dead band around each level edge, in level01 units (0..0.30)';
comment on column public.dsp_version_config.brt_dwell_ms is
  '18.1-a: minimum time on a level before another move is allowed (0..60000)';
comment on column public.dsp_version_config.brt_ramp_ms is
  '18.1-a: duration of the move between two adjacent levels (0..10000)';
comment on column public.dsp_version_config.brt_write_eps is
  '18.1-a: setApplicationScreenBrightness is skipped below this |delta| from the last WRITTEN value (0..0.10)';

update public.dsp_version_config
   set brt_stepped    = 0,
       brt_levels     = 4,
       brt_level_low  = 0.35,
       brt_hysteresis = 0.08,
       brt_dwell_ms   = 12000,
       brt_ramp_ms    = 3000,
       brt_write_eps  = 0.005;

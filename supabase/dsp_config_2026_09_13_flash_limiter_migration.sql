-- FlashLimiter — photosensitivity guard at the end of the render chain.
--
-- Motivation (docs/lighting/ANALIZA.md §4.1-§4.6): there is no global flash
-- limiter. Seven independent rate guards live inside SwapEffect, none of them
-- counts across a window, and two are inert on the live config. Field telemetry
-- measured the consequence: 4 colour swaps in 879 ms on the Rush palette
-- (ΔL 0.395, full screen) on 1.4.9, 8 separate occurrences; 3 in 659 ms on
-- 1.5.1. WCAG 2.3.1 allows at most 3 general flashes in any one second.
--
-- Dark launch: fl_enabled defaults to 0, so this migration changes nothing on
-- its own. Turn it on per app_version after the build ships.
--
-- Revert:
--   update public.dsp_version_config set fl_enabled = 0 where app_version = '<v>';

alter table public.dsp_version_config
  -- 0 = off (dark launch), 1 = limiter active. Numeric flag, >= 0.5 is on.
  add column if not exists fl_enabled    double precision,
  -- Max general flashes admitted in any sliding 1000 ms window. Dart clamps to
  -- [1, 3] — remote may only make this stricter than WCAG, never looser.
  add column if not exists fl_max_per_s  double precision,
  -- Minimum WCAG relative-luminance step that counts as a flash. Dart default
  -- 0.10 (the WCAG general-flash threshold), clamped to [0.02, 0.50].
  -- Shipping palettes for reference: Mono ΔL 1.000, Volt 0.630, Glam 0.413,
  -- Rush 0.395, Surf 0.093, Barça 0.008.
  add column if not exists fl_delta_l    double precision;

comment on column public.dsp_version_config.fl_enabled is
  'FlashLimiter kill switch (>= 0.5 = on). Dark launch: 0.';
comment on column public.dsp_version_config.fl_max_per_s is
  'FlashLimiter: max general flashes per sliding 1 s window. Clamped [1,3].';
comment on column public.dsp_version_config.fl_delta_l is
  'FlashLimiter: min WCAG relative-luminance step counted as a flash. Clamped [0.02,0.50].';

-- Explicit dark launch for every existing row: NULL would also leave the Dart
-- default off, but an explicit 0 makes the intent readable in the table.
update public.dsp_version_config set fl_enabled = 0 where fl_enabled is null;

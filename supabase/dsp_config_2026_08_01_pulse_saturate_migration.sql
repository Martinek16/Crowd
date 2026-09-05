-- se_pulse_saturate — 2026-08-01
--
-- SwapEffect's per-beat pulse used to be a straight lerp toward white, which
-- mixes the palette toward grey: on the shipping `paletteColors` (every entry
-- already at 100 % of the chroma sRGB allows at its lightness) a 0.30 pulse
-- leaves the blaugrana pair at 48 % / 58 % of that chroma. Dark colours lose
-- the most. `ColorSafety.brightenPreservingSaturation` spends the pulse on HSV
-- value headroom first and only the remainder on a white mix, so the flash
-- stays visible on palettes already at the top (Volt lime, V≈0.96).
--
-- The Dart flag exists (`_pulseSaturate`, default false) but the COLUMN did
-- not, so the lever could never be pulled from the fleet config. Added dark
-- (0) for 1.4.4; flip to 1 as the B arm.
--
-- A/B expectation: colour reads more saturated at the pulse, `goff`/`sphase`
-- and every swap counter must be bit-identical — this touches paint only.
-- Revert: update public.dsp_version_config set se_pulse_saturate = 0
--           where app_version = '1.4.4';

alter table public.dsp_version_config
  add column if not exists se_pulse_saturate double precision;

comment on column public.dsp_version_config.se_pulse_saturate is
  '1 = per-beat pulse brightens via HSV value (keeps hue+saturation); 0/null = legacy white lerp.';

update public.dsp_version_config
  set se_pulse_saturate = 0
  where app_version = '1.4.4' and se_pulse_saturate is null;

-- 2026-08-14 — se_pulse_warmup_floor: soften the brightness pulse until the
-- grid is trusted.
--
-- Field report: "at the start it changes brightness too hard and it looks like
-- different shades are flickering."
--
-- Mechanism. SwapEffect's only brightness modulation is the VSM pulse painted
-- in paint() (visualizer_effects.dart): boost = intensity * se_pulse_gain, and
-- the fill is lerped that far toward white. The VSM has NO attack — trigger()
-- sets intensity to peak in a single frame — so every pulse is a step, and at
-- gain 0.30 the white mix also drops a saturated palette colour to roughly half
-- its chroma, which is what reads as a shade change rather than a flash.
--
-- Why it is worse at the start: while bpmConfidence is below the warm-up
-- threshold (0.28) the chain fires on PLL edges and freeze escapes at irregular
-- intervals, and VisualStateMachine.updateBpmHold falls back to a 700 ms flat
-- hold. Isolated full-amplitude steps at irregular times = flicker. Once the
-- grid locks the same steps land on the beat and read as the intended flash.
--
-- The lever scales only the pulse AMPLITUDE with confidence, linearly from
-- se_pulse_warmup_floor x gain at confidence 0 up to the full gain at 0.28.
-- Nothing about WHEN anything fires changes: colour swaps, cadence, phase
-- gates, freeze escape and the watchdog are untouched, so NEVER-FREEZE and all
-- swap/goff/sphase telemetry must be bit-identical.
--
-- Deliberately NOT a warm-up hold or settle window. Both were built for this
-- exact complaint and retired 2026-07-31 (see
-- dsp_config_2026_07_31_warmup_retire_migration.sql) because neither had a
-- correct release signal. A continuous ramp on confidence needs no release
-- signal and no timer.
--
-- 0.40 for the B arm: at confidence 0 the pulse is 0.12 instead of 0.30 —
-- clearly visible, roughly a third of the step. Clamped to [0.2, 1.0] in Dart,
-- so the pulse can never be switched off through this key.
--
-- A/B expectation: no telemetry metric moves. This is a paint-only change and
-- is judged by eye — the first ~10 s must stop reading as hard flicker while
-- the locked part of the show looks exactly as before.
--
-- REVERT: update public.dsp_version_config set se_pulse_warmup_floor = 1.0
--         where app_version = '1.4.7';

alter table public.dsp_version_config
  add column if not exists se_pulse_warmup_floor double precision;

comment on column public.dsp_version_config.se_pulse_warmup_floor is
  'Fraction of se_pulse_gain the per-beat brightness pulse uses at zero grid '
  'confidence; ramps to full at bpmConfidence 0.28. 1/null = legacy fixed gain.';

update public.dsp_version_config
  set se_pulse_warmup_floor = 0.4
  where app_version = '1.4.7';

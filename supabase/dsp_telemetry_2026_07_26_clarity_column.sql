-- Log per-window clarity — 2026-07-26
--
-- `clarity` (ClarityEstimator: loud × tempo-confident, 0..1) is the input to the
-- native PLL beat gate: when it sits below `aa_native_gate_clarity` (Dart floor
-- 0.45) the pipeline HOLDs instead of swapping. That gate defaults ON in Dart
-- (`_nativeGateEnabled = true`) and no config row turns it off, so it is live.
--
-- Without clarity in the log we cannot separate two indistinguishable cases on
-- quiet input: a genuinely beat-less passage, versus the gate suppressing swaps
-- on music that is quiet but perfectly danceable. Both read as "the visual
-- stands still". This column makes the second case measurable.
--
-- ZERO behaviour change: additive nullable array column, same shape as the other
-- per-window parallel arrays. Old app versions simply never write it.
--
-- Revert:
--   alter table public.beta_dsp_log drop column if exists clarity;

alter table public.beta_dsp_log
  add column if not exists clarity double precision[];

comment on column public.beta_dsp_log.clarity is
  'Per-2s-window average ClarityEstimator output (0..1, loud x tempo-confident). '
  'Compare against aa_native_gate_clarity (0.45) to see how often the native PLL '
  'beat gate is holding swaps. Parallel to bpm/rms/swap_count — unnest together.';

-- Tempo-source observability — 2026-07-29
--
-- Field sessions park the grid at the BPM clamp (~190) for whole sessions
-- (96 % of windows in fe951790, 93 % in 6cf34d0b) while reporting
-- lock: EXCELLENT. On screen that reads as rushing. TWO estimators can commit
-- that octave — the native resonator bank and the Dart IOI histogram — and
-- nothing in the uploaded telemetry could tell them apart, so the octave
-- could only be guessed at. Guessing is what enabling HalfTempoGuard cost us
-- once already (it folded a CORRECT grid and the effect read as static).
--
-- Two new per-window arrays close that gap:
--   src_nat  — fraction of frames the arbiter spent on the native source
--   dart_bpm — the Dart histogram's own BPM regardless of the arbiter
-- Compare dart_bpm against bpm: if they agree at ~190 the histogram commits
-- the octave; if dart_bpm sits at ~95 while bpm is 190, the native source
-- does, and src_nat says how much of the session it owned.
--
-- Purely observational — no DSP behaviour reads these fields.
--
-- IMPORTANT: both columns are also added to beta_dsp_log_append_arrays().
-- Any array column missing from that trigger is REPLACED on every 2-minute
-- flush instead of appended, leaving it misaligned against bpm/t_s — the
-- exact bug the 2026-07-26 migration fixed for 27 other columns.

alter table public.beta_dsp_log
  add column if not exists src_nat  real[],
  add column if not exists dart_bpm real[];

comment on column public.beta_dsp_log.src_nat is
  'Per-window fraction of frames the BPM arbiter spent on the NATIVE tempo source (0=Dart IOI, 1=native resonator). Added 2026-07-29 to attribute octave errors.';
comment on column public.beta_dsp_log.dart_bpm is
  'Per-window mean BPM of the Dart IOI histogram, regardless of which source the arbiter picked. Compare against bpm to see which estimator carries the octave.';

-- The trigger body was re-created with the two columns inserted right after
-- is_beat_pct; see the applied migration in the Supabase migration history
-- (dsp_telemetry_2026_07_29_tempo_source_columns). Re-applying that statement
-- is idempotent — it is a CREATE OR REPLACE of the same function with the two
-- extra lines.

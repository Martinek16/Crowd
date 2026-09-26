-- 2026-09-27 — bl_steady_gain: heavier BarCadence flywheel in a steady song (dark; NULL = off).
-- Published tempo within ±1 % for 8 bars -> phase gain glides over 4 bars from 0.15 to
-- bl_steady_phase_gain (0.04; 0.01-0.15), frequency gain ∝ gain²; a tempo change or a
-- > 0.25-beat error 3x in a row -> straight back to 0.15.
-- Offline golden (replay_show): swap sd vs the true beat 48 -> 45 ms, on target 69 -> 74 %;
-- b1 18 -> 8 ms; x3 on target 81 -> 65 %; t1-t5 readapt and noise/speech unchanged.
alter table dsp_version_config
  add column if not exists bl_steady_gain double precision,
  add column if not exists bl_steady_phase_gain double precision;
comment on column dsp_version_config.bl_steady_gain is
  'Heavier BarCadence flywheel once the tempo is steady for 8 bars. 0/NULL = off. Logged remote_cfg.bsg.';
comment on column dsp_version_config.bl_steady_phase_gain is
  'bl_steady_gain: steady phase gain, 0.01-0.15. NULL = 0.04.';

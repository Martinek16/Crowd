-- §6.5 — the explanatory measure as a tempo source, dark.
--
-- Every key ships at its code default and OFF. `bex_tempo_src` is the one that
-- changes behaviour: it lets the measure decide `effectiveBpm` in the analyser
-- and touches nothing else (OPEN.md item 0c).
--
-- Defaults here mirror the Dart defaults exactly (§12.6: the default in code is
-- the only guaranteed value, and a column that disagrees with it is a silent
-- override).

alter table dsp_version_config
  add column if not exists bex_enabled      double precision default 0,
  add column if not exists bex_tempo_src    double precision default 0,
  add column if not exists bex_window_ms    double precision default 8000,
  add column if not exists bex_sigma        double precision default 1.10,
  add column if not exists bex_tol_div      double precision default 12,
  add column if not exists bex_min_events   double precision default 4,
  add column if not exists bex_stable_n     double precision default 8,
  add column if not exists bex_stable_tol   double precision default 0.02,
  add column if not exists bex_score_floor  double precision default 0.55;

-- 1.6.2 is the reference build: everything off, so the row states that
-- explicitly rather than relying on the column default.
update dsp_version_config
   set bex_enabled = 0,
       bex_tempo_src = 0,
       bex_window_ms = 8000,
       bex_sigma = 1.10,
       bex_tol_div = 12,
       bex_min_events = 4,
       bex_stable_n = 8,
       bex_stable_tol = 0.02,
       bex_score_floor = 0.55
 where app_version = '1.6.2';

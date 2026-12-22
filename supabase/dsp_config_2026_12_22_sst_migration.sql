-- issue-150: the switches for the phone test of build 185.
-- APPLIED 2026-12-22 as row 48 (Miha's OK). Way back:
--   update dsp_config set active = false where id = 48;
--
-- ON: sst_enabled, tempo_sure_enabled, fe_steady_pace, btl_half_fix,
-- btl_bridge. Everything else is a copy of row 46. fe_fast_pace stays off
-- (bench: it makes about half of all changes one beat); hcx_enabled off.
--
-- Builds cannot be told apart here: the app matches min_app_version against
-- "1.0.0" only, so older builds read this row too. these keys are
-- unknown to them.
--
-- Do NOT use `cfg_write.sh set` + `rollback` for this: rollback picks the newest
-- inactive row, which is row 47 (the ended bdd A/B), not row 46.

-- ON: a new row on top of 46. Row 46 stays active; the newest active row wins.
insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
select min_app_version, schema_version, rollout_pct, true,
       params || '{"sst_enabled": 1, "tempo_sure_enabled": 1, "fe_steady_pace": 1, "btl_half_fix": 1, "btl_bridge": 1}'::jsonb,
       'issue-150: row 46 + build 185 engine switches; way back: deactivate this row'
from dsp_config
where id = 46 and active;

-- WAY BACK:
-- update dsp_config set active = false
-- where note = 'issue-150: row 46 + build 185 engine switches; way back: deactivate this row';

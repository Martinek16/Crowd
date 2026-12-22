-- issue-150: the three switches for the phone test of the engine build.
-- NOT APPLIED. Run only after Miha's OK.
--
-- ON: sst_enabled, tempo_sure_enabled, fe_bc_drop_grid. Everything else is a
-- copy of row 46; hcx_enabled, btl_half_fix and fe_fast_pace stay unset (off).
--
-- Builds cannot be told apart here: the app matches min_app_version against
-- "1.0.0" only, so older builds read this row too. sst_enabled and
-- tempo_sure_enabled are unknown to them; fe_bc_drop_grid is read only by
-- builds that contain 30dc16f.
--
-- Do NOT use `cfg_write.sh set` + `rollback` for this: rollback picks the newest
-- inactive row, which is row 47 (the ended bdd A/B), not row 46.

-- ON: a new row on top of 46. Row 46 stays active; the newest active row wins.
insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
select min_app_version, schema_version, rollout_pct, true,
       params || '{"sst_enabled": 1, "tempo_sure_enabled": 1, "fe_bc_drop_grid": 1}'::jsonb,
       'issue-150: row 46 + sst, tempo sure, drop grid; way back: deactivate this row'
from dsp_config
where id = 46 and active;

-- WAY BACK:
-- update dsp_config set active = false
-- where note = 'issue-150: row 46 + sst, tempo sure, drop grid; way back: deactivate this row';

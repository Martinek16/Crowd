-- issue-150: switch the shared show state on for the phone test of 1.0.0+187.
-- NOT APPLIED. Run only after Miha's OK. tempo_sure_enabled stays unset (off).
--
-- Builds cannot be told apart here: the app matches min_app_version against
-- "1.0.0" only (the build number is never compared). Older builds are safe
-- because no build before +187 reads sst_enabled, and every other key is a
-- copy of row 46.
--
-- Do NOT use `cfg_write.sh set` + `rollback` for this: rollback picks the newest
-- inactive row, which is row 47 (the ended bdd A/B), not row 46.

-- ON: a new row on top of 46. Row 46 stays active; the newest active row wins.
insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
select min_app_version, schema_version, rollout_pct, true,
       params || '{"sst_enabled": 1}'::jsonb,
       'issue-150: row 46 + sst_enabled=1; way back: deactivate this row'
from dsp_config
where id = 46 and active;

-- WAY BACK:
-- update dsp_config set active = false
-- where note = 'issue-150: row 46 + sst_enabled=1; way back: deactivate this row';

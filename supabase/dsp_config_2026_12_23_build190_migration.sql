-- issue-178: the settings of build 1.0.0+190, a row of its own on top of row 53.
--
-- min_app_version is '1.0.0.190', with a DOT. Builds up to 189 compare it with
-- their bare '1.0.0', find it higher and stay on row 53: they have other code
-- behind smc_enabled and ube_enabled (row 45, taken back). With a plus they
-- would drop the build number and take this row.
--
-- Row 53 stays active under it. The keys of the beat model carry their new
-- names here, because no build that reads this row needs the old ones.

insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
select '1.0.0.190', schema_version, 100, true,
       (select jsonb_object_agg(regexp_replace(key, '^(native_)?btl_', '\1bml_'), value)
          from jsonb_each(params))
       || '{"smc_enabled": 1, "scg_enabled": 1, "ube_enabled": 1, "sst_enabled": 1,
            "native_bml_enabled": 1, "native_bml_preload": 1,
            "bml_tempo_src": 1, "bml_phase_src": 1, "bml_half_fix": 1}'::jsonb,
       'build 190 and later (issue-178): row 53 + smc_enabled scg_enabled ube_enabled = 1, bml_* names. Way back: active=false here, row 53 takes over'
from dsp_config
where id = 53 and active
  and not exists (select 1 from dsp_config where min_app_version = '1.0.0.190')
returning id;  -- must give one row; none means row 53 is not active any more

-- WAY BACK (190 falls to row 53, the engine of 188, within one show start):
-- update dsp_config set active = false where min_app_version = '1.0.0.190';

-- §6.5-h — precision weighted by attack strength, ON by default.
--
-- The 3:2 error (187.2 against 125 in session 59518c62) passes every octave
-- guard untouched. Weighting precision by the energy each event carries refuses
-- it. The column mirrors the Dart default (§12.6).

alter table dsp_version_config
  add column if not exists bex_weighted double precision default 1;

update dsp_version_config set bex_weighted = 1 where app_version = '1.6.2';

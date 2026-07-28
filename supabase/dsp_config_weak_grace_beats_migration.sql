-- Unified beat chain: expose se_weak_grace_beats as a per-version remote config.
-- Beats of absent LIVE evidence before forced on-grid firing pauses.
-- Dart default 6, clamp 0-32. Lower = swaps stop sooner during drifting /
-- beat-less passages (fixes "menja efekt ceprav ni beatov": drifting fired the
-- highest swap rate 2.93/2s bucket at only 1.7% beat presence).
-- NULL leaves the Dart default (6) untouched, so other versions are unaffected.

alter table public.dsp_version_config
  add column if not exists se_weak_grace_beats double precision;

comment on column public.dsp_version_config.se_weak_grace_beats is
  'Unified beat chain: beats of absent live evidence before forced on-grid firing pauses (Dart default 6, clamp 0-32). Lower = swaps stop sooner during drifting/beat-less passages.';

-- A/B arm: tighten from 6 -> 3 for 1.3.0.
update public.dsp_version_config set se_weak_grace_beats = 3 where app_version = '1.3.0';

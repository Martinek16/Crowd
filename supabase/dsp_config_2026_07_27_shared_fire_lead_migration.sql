-- Group-mode shared fire lead (Phase 7) — 2026-07-27
--
-- SP2 already gives the group ONE shared beat grid, but every phone still
-- runs its own AdaptiveFireLead closed loop and converges on its own
-- anticipation (−80..+120 ms across devices), so members fire at visibly
-- different instants on the same grid boundary.
--
-- The host now publishes its effective fire lead in the GridDescriptor
-- (v0x06 tail: 2-byte i16, sentinel 0x7FFF = "no lead"; sync payload 97 -> 99
-- bytes, length-guarded exactly like every previous tail, so old<->new mixes
-- interoperate). Clients adopt it within ±gs_shared_lead_max_dev_ms of their
-- OWN measured lead — a device with genuinely different mic->pixel latency is
-- not dragged off its physics — and freeze their local loop while the host
-- drives, so the EMA cannot chase a target the chain is not using.
-- GridPhaseBias keeps every goff sample: the grid is local physics, only the
-- LEAD is delegated.
--
-- Flag off / solo / pre-v0x06 host / non-Swap host effect ⇒ fully local
-- adaptation, bit-exact legacy (unit tests in
-- test/audio/shared_fire_lead_test.dart).
-- A/B expectation: cross-device swap-boundary spread in group sessions ↓;
-- solo-session goff and on-beat % unchanged.

alter table public.dsp_version_config
  add column if not exists gs_shared_lead_enabled    double precision,
  add column if not exists gs_shared_lead_max_dev_ms double precision;

comment on column public.dsp_version_config.gs_shared_lead_enabled is
  'Enable group-mode shared fire lead: clients adopt the host lead from GridDescriptor and freeze local AdaptiveFireLead (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.gs_shared_lead_max_dev_ms is
  'Max deviation (ms) the adopted host lead may have from the client own measured lead. Dart default 30, clamp [5, 100].';

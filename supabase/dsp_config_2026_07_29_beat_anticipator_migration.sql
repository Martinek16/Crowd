-- Beat anticipation for the non-chain effects — 2026-07-29
--
-- Only SwapEffect (Basic) ran its beat through UnifiedBeatChain, which emits
-- fireLeadMs AHEAD of the predicted beat to compensate the ~70-100 ms
-- mic->pixel pipeline. Pulse and Flash called the stateless beatTrigger(),
-- which fires REACTIVELY on isBeat — a full pipeline latency late, on every
-- beat, forever. That is why Basic reads on-beat and the others read behind it.
--
-- BeatAnticipator supplies ONLY the timing edge. Each effect keeps its own
-- state (own instance), its own gating and its own look:
--   * Pulse  — wave spawning, accent-on-downbeat and intensity envelope
--              unchanged; the ring just starts travelling a lead earlier.
--   * Flash  — trust gate, stride and toggle gap unchanged; only WHEN the
--              edge arrives moves.
--   * Flow   — deliberately NOT wired: its visual free-runs off the bar-grid
--              phase already, so it has the equivalent of anticipation built
--              in. beatTrigger there only feeds telemetry.
--   * Basic  — untouched, already has the full chain.
--
-- Fallbacks preserve the EVERY-BEAT mandate: no trusted grid, or a frame that
-- straddles the lead window, falls back to the reactive edge rather than
-- dropping the beat. Flag off is bit-exact with today.

alter table public.dsp_version_config
  add column if not exists ant_enabled         double precision,
  add column if not exists ant_lead_ms         double precision,
  add column if not exists ant_min_gap_ms      double precision,
  add column if not exists ant_echo_margin_ms  double precision;

comment on column public.dsp_version_config.ant_enabled is
  'Enable beat anticipation for Pulse/Flash (>=0.5 = on). Dart default OFF; off passes the reactive edge straight through.';
comment on column public.dsp_version_config.ant_lead_ms is
  'How far ahead of the predicted beat the non-chain effects fire (ms). Dart default 75, clamp [0, 150].';
comment on column public.dsp_version_config.ant_min_gap_ms is
  'Hard anti-double-fire floor between emitted edges (ms). Dart default 120, clamp [60, 400].';
comment on column public.dsp_version_config.ant_echo_margin_ms is
  'Extra ms after an anticipated fire during which the real beat''s reactive echo is swallowed. Dart default 45, clamp [0, 200].';

-- Enable for 1.4.0 at the validated lead the chain converges on.
update public.dsp_version_config set
    ant_enabled        = 1,
    ant_lead_ms        = 75,
    ant_min_gap_ms     = 120,
    ant_echo_margin_ms = 45
  where app_version = '1.4.0';

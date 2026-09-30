-- Show log index: measured colour-decision → rendered-frame latency (2026-09-30).
-- lib/core/display_latency.dart (Flutter FrameTiming); p50/p95 over the session's swaps,
-- and the display refresh rate (raster finish → scan-out is one refresh period).

alter table public.show_logs add column if not exists disp_raster_p50_ms double precision;
alter table public.show_logs add column if not exists disp_raster_p95_ms double precision;
alter table public.show_logs add column if not exists disp_samples integer;
alter table public.show_logs add column if not exists refresh_hz double precision;

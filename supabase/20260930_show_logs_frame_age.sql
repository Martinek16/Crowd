-- Show log index: frame age at the colour decision (capture latency the frame
-- timestamp does not cover + native -> Dart delivery), 2026-09-30.
alter table public.show_logs add column if not exists frame_age_p50_ms double precision;
alter table public.show_logs add column if not exists frame_age_p95_ms double precision;

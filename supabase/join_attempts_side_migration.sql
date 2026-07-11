-- join_attempts.side — distinguishes who logged the row:
--   'client' (default; the joiner, as before) vs 'host' (the host mirroring
--   rejections it issued: wrong_code / qr_only / wrong_pin / full / late_join
--   / rejected / timeout). Host rows have no latency_ms.
-- Run once in the Supabase SQL editor. Idempotent.

alter table public.join_attempts
  add column if not exists side text not null default 'client';

create index if not exists idx_join_attempts_side
  on public.join_attempts (side);

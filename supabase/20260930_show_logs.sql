-- Show log (lib/core/show_log.dart, dark flag `showlog_enabled`), 2026-09-30.
--
-- One lossless log per session in the eval's schema. The rows themselves go to
-- Storage as gzipped JSONL parts (`show-logs/<storage_prefix>/part_NNNN.jsonl.gz`);
-- this table is the per-session index the app upserts at every flush.
--
-- The app (anon) may INSERT a part and never read, overwrite or delete one: a
-- part is immutable once written, and reading logs is for the service role
-- (tools, dashboard). The index row is readable because PostgREST's upsert
-- needs SELECT on the conflicting row — same policy set as app_sessions.

create table if not exists public.show_logs (
  session_id     text primary key,
  storage_prefix text not null,
  app_version    text,
  app_build      text,
  git_sha        text,
  platform       text,
  device_model   text,
  latcal_ms      double precision,
  parts          integer not null default 0,
  rows           bigint  not null default 0,
  ended          boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz
);

alter table public.show_logs enable row level security;

drop policy if exists "app select show_logs" on public.show_logs;
drop policy if exists "app insert show_logs" on public.show_logs;
drop policy if exists "app update show_logs" on public.show_logs;
create policy "app select show_logs" on public.show_logs for select to authenticated, anon using (true);
create policy "app insert show_logs" on public.show_logs for insert to authenticated, anon with check (true);
create policy "app update show_logs" on public.show_logs for update to authenticated, anon using (true) with check (true);

insert into storage.buckets (id, name, public)
values ('show-logs', 'show-logs', false)
on conflict (id) do nothing;

drop policy if exists "app insert show-logs parts" on storage.objects;
create policy "app insert show-logs parts" on storage.objects
  for insert to authenticated, anon
  with check (bucket_id = 'show-logs');

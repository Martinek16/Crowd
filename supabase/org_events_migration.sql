-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Organised Events Migration  (v2 — merged JSONB schema)
-- Run in: Supabase Dashboard → SQL Editor
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Schema overview
-- ───────────────
--  org_events        — one row per reusable event template
--                      settings + screens stored as JSONB directly on row
--  org_sessions      — one row per event run (lobby open → stop event)
--  org_session_logs  — compressed audit log per ended session
--
-- Presets and audience interactions are device-local (SharedPreferences only)
-- and are NOT stored in Supabase.
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. Org events ───────────────────────────────────────────────────────────────
create table if not exists org_events (
  id             uuid        primary key default gen_random_uuid(),
  device_id      text        not null,
  code           text        not null unique,
  name           text        not null,
  icon           text        not null default '🎉',
  created_at     timestamptz not null default now(),
  last_opened_at timestamptz,

  -- Settings per category stored as a single JSONB map:
  --   { access: {...}, flow: {...}, audience: {...}, controls: {...} }
  -- No schema migration needed when adding new setting fields.
  settings       jsonb       not null default '{}',

  -- Screen image storage paths keyed by type:
  --   { start: "<path>", hold: "<path>", end: "<path>" }
  -- null value for a key = black screen (not yet chosen).
  screens        jsonb       not null default '{}'
);

create index if not exists idx_org_events_device_id on org_events(device_id);

-- 2. Session history — one row per event run ──────────────────────────────────
create table if not exists org_sessions (
  id           uuid        primary key default gen_random_uuid(),
  event_id     uuid        not null references org_events(id) on delete cascade,
  started_at   timestamptz not null default now(),
  ended_at     timestamptz,
  peak_members int         not null default 0,
  total_joins  int         not null default 0
);

create index if not exists idx_org_sessions_event_id on org_sessions(event_id);

-- 3. Compressed session logs — one row per ended session ──────────────────────
create table if not exists org_session_logs (
  id           uuid        primary key default gen_random_uuid(),
  event_id     uuid        not null references org_events(id) on delete cascade,
  session_id   uuid        not null references org_sessions(id) on delete cascade,
  created_at   timestamptz not null default now(),
  peak_members int         not null,
  total_joins  int         not null,
  duration_s   int         not null,
  -- { compressed: "<base64-gzip string>", size: <raw-byte-count> }
  log_data     jsonb       not null
);

create index if not exists idx_org_session_logs_event_id   on org_session_logs(event_id);
create index if not exists idx_org_session_logs_session_id on org_session_logs(session_id);

-- ─── Row Level Security ───────────────────────────────────────────────────────
-- Disabled for now — app uses anonymous device_id without Supabase Auth.
-- Enable and add policies when proper authentication is introduced.
alter table org_events       disable row level security;
alter table org_sessions     disable row level security;
alter table org_session_logs disable row level security;

-- ─── Storage bucket for screen images ────────────────────────────────────────
-- Create manually in: Supabase Dashboard → Storage → New bucket
--   Name:   org-screens
--   Public: NO (private — access via signed URL only)
--
-- Path convention:  org-events/{event_id}/{screen_type}_{timestamp}.{ext}
--   e.g.            org-events/abc-123/start_1711234567890.jpg
--
-- SQL alternative (requires storage extension to be enabled):
-- insert into storage.buckets (id, name, public)
-- values ('org-screens', 'org-screens', false)
-- on conflict (id) do nothing;

-- Append-only session event checkpoints — 2026-12-18 (issue-135)
--
-- Every 2-min checkpoint re-sent the whole app_sessions.events array (≤1200
-- entries, p50 18 kB, max 1.1 MB). pg_stat_statements 2026-12-18:
-- `UPDATE app_sessions SET events` 5,818x at 150 ms mean. With the app flag
-- `tel_delta_enabled` on, a checkpoint sends only the new entries through
-- this function.
--
-- Safety: it appends ONLY when the stored array holds exactly p_offset
-- entries, so a lost or replayed checkpoint can never leave a hole or a
-- duplicate — it returns false and the app falls back to a full write.
-- SECURITY INVOKER: the existing "app update own app_sessions" RLS policy
-- (device_id = crowd_request_device_id()) applies unchanged.
--
-- ZERO behaviour change for builds without the flag: nothing calls it.
--
-- Revert:
--   drop function if exists public.append_session_events(text, integer, jsonb);

create or replace function public.append_session_events(
  p_session_id text,
  p_offset integer,
  p_events jsonb
) returns boolean
language plpgsql
security invoker
set search_path to 'public', 'pg_catalog'
as $function$
declare n integer;
begin
  if p_events is null or jsonb_typeof(p_events) <> 'array' then
    return false;
  end if;
  update public.app_sessions
     set events = coalesce(events, '[]'::jsonb) || p_events
   where session_id = p_session_id
     and coalesce(jsonb_array_length(events), 0) = p_offset;
  get diagnostics n = row_count;
  return n > 0;
end $function$;

revoke all on function public.append_session_events(text, integer, jsonb) from public;
grant execute on function public.append_session_events(text, integer, jsonb) to anon, authenticated;

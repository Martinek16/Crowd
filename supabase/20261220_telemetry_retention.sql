-- issue-139: telemetry retention (GDPR Art. 5(1)(e)). Raw pseudonymised telemetry is
-- hard-deleted after p_days (default 90). Not scheduled until the owner approves:
-- run `select public.purge_old_telemetry(90, true);` (dry run, counts only) first.

create or replace function public.purge_old_telemetry(p_days integer default 90, p_dry_run boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cut timestamptz := now() - make_interval(days => greatest(coalesce(p_days, 90), 30));
  n jsonb := '{}'::jsonb;
  c integer;
begin
  -- Storage objects of old show logs go to the purge queue (Storage API deletes them).
  if not p_dry_run then
    insert into public.gdpr_storage_purge_queue (object_name)
    select o.name from storage.objects o
     where o.bucket_id = 'show-logs'
       and exists (select 1 from public.show_logs l
                    where l.created_at < v_cut and coalesce(l.storage_prefix,'') <> ''
                      and o.name like l.storage_prefix || '/%')
    on conflict (object_name) do nothing;
  end if;

  -- Child rows first (keyed by session), then the sessions.
  select count(*) into c from public.beta_beat_events where session_id in (select session_id from public.app_sessions where started_at < v_cut);
  n := n || jsonb_build_object('beta_beat_events', c);
  select count(*) into c from public.beta_dsp_log where session_id in (select session_id from public.app_sessions where started_at < v_cut);
  n := n || jsonb_build_object('beta_dsp_log', c);
  select count(*) into c from public.show_logs where created_at < v_cut;
  n := n || jsonb_build_object('show_logs', c);
  select count(*) into c from public.app_sessions where started_at < v_cut;
  n := n || jsonb_build_object('app_sessions', c);
  select count(*) into c from public.beta_session_ratings where created_at < v_cut;
  n := n || jsonb_build_object('beta_session_ratings', c);
  select count(*) into c from public.crash_reports where created_at < v_cut;
  n := n || jsonb_build_object('crash_reports', c);
  select count(*) into c from public.feedback where created_at < v_cut;
  n := n || jsonb_build_object('feedback', c);
  select count(*) into c from public.join_attempts where created_at < v_cut;
  n := n || jsonb_build_object('join_attempts', c);

  if p_dry_run then
    return jsonb_build_object('dry_run', true, 'cutoff', v_cut, 'would_delete', n);
  end if;

  delete from public.beta_beat_events where session_id in (select session_id from public.app_sessions where started_at < v_cut);
  delete from public.beta_dsp_log where session_id in (select session_id from public.app_sessions where started_at < v_cut);
  delete from public.show_logs where created_at < v_cut;
  delete from public.app_sessions where started_at < v_cut;
  delete from public.beta_session_ratings where created_at < v_cut;
  delete from public.crash_reports where created_at < v_cut;
  delete from public.feedback where created_at < v_cut;
  delete from public.join_attempts where created_at < v_cut;
  return jsonb_build_object('dry_run', false, 'cutoff', v_cut, 'deleted', n);
end;
$$;

revoke all on function public.purge_old_telemetry(integer, boolean) from public, anon, authenticated;
grant execute on function public.purge_old_telemetry(integer, boolean) to service_role;

-- Scheduling (run by hand after the dry run is reviewed, needs pg_cron):
--   select cron.schedule('purge_old_telemetry', '17 3 * * *', $$select public.purge_old_telemetry(90, false)$$);
-- Revert: select cron.unschedule('purge_old_telemetry'); drop function public.purge_old_telemetry(integer, boolean);

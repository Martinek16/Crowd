-- Drop unused and duplicate indexes — 2026-12-18 (issue-135)
-- NOT APPLIED YET: waits for the owner's OK (schema change).
--
-- Evidence (pg_stat_user_indexes since 2026-07-17 + Supabase advisor):
--   crash_reports_error_idx        272 kB, idx_scan 0. Btree on free-text `error`; the app does
--                                  not truncate it (supabase_service.dart sendCrashReport), and a
--                                  value over ~2.7 kB would make the crash INSERT fail.
--   idx_app_sessions_model_started  80 kB, idx_scan 0.
--   idx_app_sessions_report_lock    56 kB, idx_scan 0.
--   idx_show_logs_session_id        80 kB, duplicate of show_logs_pkey (session_id); the
--                                  planner uses the pkey once it is gone.
--   idx_org_users_username          duplicate of UNIQUE org_users_username_key.
--   idx_waitlist_email              duplicate of UNIQUE waitlist_email_unique.
-- Kept on purpose: indexes on empty org_* / join_attempts tables and
-- idx_app_sessions_group_session_id (no cost today, needed once groups/org events are used).
--
-- Revert (recreate):
--   create index crash_reports_error_idx on public.crash_reports using btree (error);
--   create index idx_app_sessions_model_started on public.app_sessions using btree (device_model, started_at desc);
--   create index idx_app_sessions_report_lock on public.app_sessions using btree ((((report -> 'lock') ->> 'quality')));
--   create index idx_show_logs_session_id on public.show_logs using btree (session_id);
--   create index idx_org_users_username on public.org_users using btree (username);
--   create index idx_waitlist_email on public.waitlist using btree (email);

drop index if exists public.crash_reports_error_idx;
drop index if exists public.idx_app_sessions_model_started;
drop index if exists public.idx_app_sessions_report_lock;
drop index if exists public.idx_show_logs_session_id;
drop index if exists public.idx_org_users_username;
drop index if exists public.idx_waitlist_email;

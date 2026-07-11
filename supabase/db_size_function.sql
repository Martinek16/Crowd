-- Exposes total database size so the dashboard can warn when storage is
-- nearly full (Supabase free tier = 500 MB). Run once in the SQL editor.
-- Idempotent: safe to re-run.

create or replace function public.get_db_size_bytes()
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select pg_database_size(current_database());
$$;

grant execute on function public.get_db_size_bytes() to anon;
grant execute on function public.get_db_size_bytes() to authenticated;

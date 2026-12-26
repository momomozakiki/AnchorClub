-- Singapore move, step 9: run on the NEW project (anchorclub-sg), any time after step 1.
-- The old project has Supabase's helper that turns row rules on for every new table in "public", so a table
-- added later is closed to the website and app until a rule opens it. This gives the new project the same.
-- It changes no table that exists today (they all have row rules on already). Safe to run again.
create or replace function public.rls_auto_enable() returns event_trigger
language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare
  t record;
begin
  for t in
    select c.oid from pg_event_trigger_ddl_commands() d join pg_class c on c.oid = d.objid
    where d.classid = 'pg_class'::regclass and c.relkind in ('r', 'p')
      and c.relnamespace = 'public'::regnamespace and not c.relrowsecurity
  loop
    execute format('alter table %s enable row level security', t.oid::regclass);
  end loop;
end;
$$;
-- Only the database itself calls it.
revoke all on function public.rls_auto_enable() from public, anon, authenticated, service_role;

drop event trigger if exists ensure_rls;
create event trigger ensure_rls on ddl_command_end
  when tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
  execute function public.rls_auto_enable();

select evtname as helper, evtenabled <> 'D' as is_on from pg_event_trigger where evtname = 'ensure_rls';

-- The way back from migrations/018_member_companies.sql: Supabase -> SQL Editor, paste, Run.
-- The feature, its switch and its two permissions are gone for everybody. The companies members typed are KEPT in closed
-- tables that nobody can read from the website or the app, so running 018 again brings them all back.
-- The website and the phone app need nothing: they hide the feature when its permission is missing.
-- To only hide the feature, don't run this: turn off Member companies under Settings > Features.
-- To delete the companies for good, after this:  drop table public.company_changes, public.companies, public.company_fields;

drop function if exists public.companies_list();
drop function if exists public.company_open(uuid);
drop function if exists public.my_companies();
drop function if exists public.company_save(uuid, jsonb);
drop function if exists public.company_show(uuid, boolean);
drop function if exists public.company_delete(uuid);
drop function if exists public.companies_waiting();
drop function if exists public.companies_to_check();
drop function if exists public.company_check(uuid, integer, text, text);
drop function if exists public._co_clean(jsonb);
drop function if exists public._co_line(text);
drop function if exists public._co_text(text);
drop function if exists public._co_phone(text);
drop function if exists public._co_log(uuid, text, text);
drop function if exists public._co_fields();
drop function if exists public._co_off();

delete from public.permission_keys where key in ('companies.use', 'companies.check');
delete from public.features where key = 'companies';
alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'promos', 'settings'));

-- As in 014.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and k <> 'points.send' then false                  -- members never get admin features
    else null
  end;
$$;
create or replace function public._perm_lock_reason(r text, k text) returns text
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then 'The Developer always has every permission.'
    when k in ('news.read', 'offers.use') then 'Everyone can read News and use My offers.'
    when k = 'points.create' then 'Only the Developer and Super Admins create points.'
    when k = 'permissions.manage' then 'Only the Developer and Super Admins open the Permissions page.'
    when k = 'points.request_stock' and r = 'super_admin' then 'Super Admins create points instead.'
    when r = 'member' and k = 'points.request_stock' then 'Only admins hold top-up stock.'
    when r = 'member' and k <> 'points.send' then 'Members never get admin features.'
    else null
  end;
$$;

notify pgrst, 'reload schema';

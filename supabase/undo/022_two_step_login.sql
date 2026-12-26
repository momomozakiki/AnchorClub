-- The way back from migrations/022_two_step_login.sql: Supabase -> SQL Editor, paste, Run.
-- Staff log in with their password alone again. Everything else works as after 021.
-- KEPT, in closed tables: the setting and the recovery codes' fingerprints. The authenticator apps stay known to Supabase's login
-- service, so after running 022 again the same phones and codes work. Lines in the change log stay.
-- The website and the phone app need nothing: they hide what isn't there.
-- One thing to know: Supabase itself still wants the code before somebody with an authenticator app changes their password. If that
-- is in the way, take the app away for that person:  delete from auth.mfa_factors where user_id = (select id from auth.users where email = '...');
-- To only stop asking for codes, don't run this: turn off Two-step login under Settings > Features, or run rescue/two_step_off.sql.
-- Run this BEFORE the undo of 021 or an earlier step.

create or replace function public._role_of(member uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
           when p.status <> 'approved' or p.must_change_password then null
           when p.is_developer and p.is_super_admin and p.is_admin then 'developer'
           when p.is_super_admin and p.is_admin then 'super_admin'
           when p.is_admin then 'admin'
           else 'member'
         end
  from public.profiles p where p.id = member;
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin and status = 'approved' and not must_change_password from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_super_admin and is_admin and status = 'approved' and not must_change_password
                   from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.feature_set(feature_key text, turn_on boolean, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  mail text := (select email from public.profiles where id = me);
  was boolean;
begin
  if not public.has_perm('features.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to turn features on or off.');
  end if;
  if reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    return public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  end if;
  select is_on into was from public.features where key = feature_key for update;
  if not found or turn_on is null then
    return public._pt_err('not_found', 'Unknown feature.');
  end if;
  if was <> turn_on then
    update public.features set is_on = turn_on, updated_at = now(), updated_by_email = mail where key = feature_key;
    insert into public.permission_changes (changed_by, changed_by_email, role, perm, old_value, new_value, reason)
    values (me, mail, 'feature', feature_key, was, turn_on, trim(reason));
  end if;
  return jsonb_build_object('ok', true, 'on', turn_on, 'changed', was <> turn_on);
end;
$$;

drop trigger if exists two_step_leave on public.profiles;
drop function if exists public._two_step_leave();
drop function if exists public.two_step_require(boolean, text);
drop function if exists public.two_step_help(uuid, text);
drop function if exists public.two_step_staff();
drop function if exists public.two_step_remove(uuid);
drop function if exists public.two_step_recover(text);
drop function if exists public.two_step_codes_new();
drop function if exists public.two_step_me();
drop function if exists public._is_staff_account(uuid);
drop function if exists public._two_step_log(uuid, text, text);
drop function if exists public._second_step_due(uuid);
drop function if exists public._two_step_set_up(uuid);
drop function if exists public._second_step_done(uuid);
delete from public.features where key = 'two_step';

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'the functions are gone' as what, case when to_regprocedure('public.two_step_me()') is null and to_regprocedure('public._second_step_due(uuid)') is null
  and pg_get_functiondef('public._role_of(uuid)'::regprocedure) not like '%second_step%' then 'OK' else 'LOOK AGAIN' end as result
union all select 'the codes are kept, closed', case when to_regclass('public.staff_recovery_codes') is not null and not has_table_privilege('authenticated', 'public.staff_recovery_codes', 'select') then 'OK' else 'LOOK AGAIN' end;

-- =====================================================================
-- AnchorClub — two-step login for staff (stage 8)
-- (run once in Supabase -> SQL Editor, AFTER 021). Safe to re-run: switches,
-- recovery codes and settings stay as they are.
--
-- Staff (Admin, Super Admin, Developer) add an authenticator app on their phone. From
-- then on their password alone gives them a MEMBER's rights: until the 6-digit code is
-- typed, every staff permission is refused here, in the database, whatever screen asks.
-- Supabase's own login service keeps the app's secret and checks the code. It writes
-- "aal2" into the login; this step only reads that, and asks whether the login still lives.
--
-- Two positions, besides the feature's own switch (Settings > Features > Two-step login):
--  * at first: whoever set it up is asked for the code, others log in as before;
--  * required (Settings > Two-step login): staff who haven't set it up are members until they do.
--    It can only be turned on by somebody who is logged in with the code and has recovery codes.
--
-- Nobody can be locked out for good. In this order:
--  1. one of 10 recovery codes, each works once;
--  2. a Super Admin removes an admin's, the Developer anybody's;
--  3. the owner of the Supabase project, who logs in there and not here:
--     supabase/rescue/two_step_one_person.sql or two_step_off.sql.
-- Members' rights never depend on any of this.
--
-- RUN THIS FILE AGAIN after re-running any of 009-021. The check at the end says so.
-- =====================================================================

insert into public.features (key, label, about, sort) values
  ('two_step', 'Two-step login', 'Staff log in with their password alone. Nobody is asked for a code.', 90)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

create table if not exists public.two_step_settings (
  id               boolean primary key default true check (id),   -- one row
  required         boolean not null default false,
  changed_at       timestamptz,
  changed_by_email text
);
insert into public.two_step_settings (id) values (true) on conflict (id) do nothing;

-- must_set_up: this person's was taken away, so their password alone gives no staff rights until they set it up again.
create table if not exists public.staff_two_step (
  member_id   uuid primary key references public.profiles (id) on delete cascade,
  must_set_up boolean not null default false,
  tries       integer not null default 0,        -- wrong recovery codes since tries_from
  tries_from  timestamptz not null default now()
);
create table if not exists public.staff_recovery_codes (
  id        bigint generated always as identity primary key,
  member_id uuid not null references public.profiles (id) on delete cascade,
  code_hash text not null,                       -- never the code
  made_at   timestamptz not null default now(),
  used_at   timestamptz
);
create index if not exists staff_recovery_codes_member on public.staff_recovery_codes (member_id);
alter table public.two_step_settings enable row level security;
alter table public.staff_two_step enable row level security;
alter table public.staff_recovery_codes enable row level security;
-- No policies and no rights: everything goes through the functions below.
revoke all on public.two_step_settings, public.staff_two_step, public.staff_recovery_codes from anon, authenticated;

alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality',
                   'super_admin', 'developer', 'card_id', 'name', 'display_name', 'two_step'));

-- ---------------------------------------------------------------------
-- 1. Is the second step done, and is it due?
-- ---------------------------------------------------------------------
-- True when THIS request comes from a login that passed the code, and that login hasn't been ended since.
-- A login token lives up to an hour after its login is ended, so the token alone isn't enough.
create or replace function public._second_step_done(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(member = auth.uid() and auth.jwt() ->> 'aal' = 'aal2'
    and exists (select 1 from auth.sessions s where s.user_id = member and s.id::text = auth.jwt() ->> 'session_id'), false);
$$;

create or replace function public._two_step_set_up(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from auth.mfa_factors f where f.user_id = member and f.status::text = 'verified');
$$;

-- What a staff member still has to do before their staff rights count: 'code', 'set_up' or null.
create or replace function public._second_step_due(member uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when not coalesce((select is_on from public.features where key = 'two_step'), false) then null
    when public._two_step_set_up(member) then case when public._second_step_done(member) then null else 'code' end
    when (select required from public.two_step_settings)
      or exists (select 1 from public.staff_two_step t where t.member_id = member and t.must_set_up) then 'set_up'
  end;
$$;

-- ---------------------------------------------------------------------
-- 2. The questions every staff function and row rule asks
-- ---------------------------------------------------------------------
create or replace function public._role_of(member uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
           when p.status <> 'approved' or p.must_change_password then null
           when p.is_admin and public._second_step_due(p.id) is not null then 'member'
           when p.is_developer and p.is_super_admin and p.is_admin then 'developer'
           when p.is_super_admin and p.is_admin then 'super_admin'
           when p.is_admin then 'admin'
           else 'member'
         end
  from public.profiles p where p.id = member;
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin and status = 'approved' and not must_change_password and public._second_step_due(id) is null from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_super_admin and is_admin and status = 'approved' and not must_change_password and public._second_step_due(id) is null
                   from public.profiles where id = auth.uid()), false);
$$;

-- As in 017, with a guard for this one switch.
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
  -- It protects everybody's staff rights, so an admin who was given the switches can't turn it.
  if feature_key = 'two_step' and public.my_role() not in ('developer', 'super_admin') then
    return public._pt_err('not_admin', 'Only the Developer and Super Admins turn two-step login on or off.');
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

-- ---------------------------------------------------------------------
-- 3. For the person themselves
-- ---------------------------------------------------------------------
create or replace function public._two_step_log(member uuid, what text, reason text default null) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
  select auth.uid(), (select email from public.profiles where id = auth.uid()), p.id, p.email, 'two_step', reason, what
  from public.profiles p where p.id = member;
$$;

-- Approved staff by their flags, whatever step of the login they are at. A temporary password counts too: Supabase changes a
-- password only for a login that passed the code, so they must be able to type it, or use a recovery code, before the new password.
create or replace function public._is_staff_account(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select is_admin and status = 'approved' from public.profiles where id = member), false);
$$;

-- due: 'code' or 'set_up' when their staff rights wait for it.
create or replace function public.two_step_me() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
begin
  if not public._is_staff_account(me) then
    return jsonb_build_object('ok', true, 'staff', false);
  end if;
  return jsonb_build_object('ok', true, 'staff', true,
    'on', coalesce((select is_on from public.features where key = 'two_step'), false),
    'required', (select required from public.two_step_settings),
    'set_up', public._two_step_set_up(me),
    'done', public._second_step_done(me),
    'due', public._second_step_due(me),
    'codes_left', (select count(*) from public.staff_recovery_codes where member_id = me and used_at is null),
    'phones', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.friendly_name, 'since', f.created_at) order by f.created_at), '[]'::jsonb)
               from auth.mfa_factors f where f.user_id = me and f.status::text = 'verified'));
end;
$$;

-- Ten new recovery codes. Shown once: only their fingerprints are kept, and the old codes stop working.
create or replace function public.two_step_codes_new() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  first boolean;
  codes text[];
begin
  if not public._is_staff_account(me) or not public._second_step_done(me) then
    return public._pt_err('not_allowed', 'Log in with the code from your authenticator app first.');
  end if;
  insert into public.staff_two_step (member_id) values (me) on conflict (member_id) do nothing;
  perform 1 from public.staff_two_step where member_id = me for update;
  first := not exists (select 1 from public.staff_recovery_codes where member_id = me);
  delete from public.staff_recovery_codes where member_id = me;
  -- The same letters as reward codes: without 0, O, 1, I and L.
  select array_agg(public._rw_new_code()) into codes from generate_series(1, 10);
  insert into public.staff_recovery_codes (member_id, code_hash)
  select me, extensions.crypt(c, extensions.gen_salt('bf', 8)) from unnest(codes) c;
  update public.staff_two_step set must_set_up = false, tries = 0 where member_id = me;
  perform public._two_step_log(me, case when first then 'set_up' else 'codes' end);
  return jsonb_build_object('ok', true, 'codes', (select jsonb_agg(substr(c, 1, 4) || '-' || substr(c, 5)) from unnest(codes) c));
end;
$$;

-- The phone is lost: one recovery code takes the authenticator away, so a new one can be set up at once.
-- Until that is done they have no staff rights. Every other login of theirs ends.
create or replace function public.two_step_recover(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  typed text := regexp_replace(upper(coalesce(code, '')), '[^A-Z0-9]', '', 'g');
  s public.staff_two_step;
  hit bigint;
begin
  if not public._is_staff_account(me) or not public._two_step_set_up(me) then
    return public._pt_err('not_allowed', 'There is nothing to recover for this account.');
  end if;
  insert into public.staff_two_step (member_id) values (me) on conflict (member_id) do nothing;
  select * into s from public.staff_two_step where member_id = me for update;
  if s.tries_from < now() - interval '15 minutes' then
    s.tries := 0;
    update public.staff_two_step set tries = 0, tries_from = now() where member_id = me;
  end if;
  if s.tries >= 5 then
    return public._pt_err('too_fast', 'Too many wrong codes. Please wait 15 minutes.');
  end if;
  select c.id into hit from public.staff_recovery_codes c
  where c.member_id = me and c.used_at is null and char_length(typed) = 8 and extensions.crypt(typed, c.code_hash) = c.code_hash
  limit 1;
  if hit is null then
    update public.staff_two_step set tries = tries + 1, tries_from = case when tries = 0 then now() else tries_from end where member_id = me;
    if s.tries = 4 then perform public._two_step_log(me, 'wrong_codes'); end if;
    return public._pt_err('wrong_code', 'This recovery code is wrong or was used already.');
  end if;
  update public.staff_recovery_codes set used_at = now() where id = hit;
  update public.staff_two_step set must_set_up = true, tries = 0 where member_id = me;
  delete from auth.mfa_factors where user_id = me;
  delete from auth.sessions where user_id = me and id::text is distinct from auth.jwt() ->> 'session_id';
  perform public._two_step_log(me, 'recovered');
  return jsonb_build_object('ok', true, 'codes_left', (select count(*) from public.staff_recovery_codes where member_id = me and used_at is null));
end;
$$;

-- Removes one of the caller's own authenticator apps, for example after setting up a new phone.
create or replace function public.two_step_remove(factor_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  n integer;
begin
  if not public._is_staff_account(me) or not public._second_step_done(me) then
    return public._pt_err('not_allowed', 'Log in with the code from your authenticator app first.');
  end if;
  insert into public.staff_two_step (member_id) values (me) on conflict (member_id) do nothing;
  perform 1 from public.staff_two_step where member_id = me for update;   -- two at once can't both be "not the last one"
  if not exists (select 1 from auth.mfa_factors f where f.id = factor_id and f.user_id = me and f.status::text = 'verified') then
    return public._pt_err('not_found', 'This one isn''t there any more.');
  end if;
  select count(*) into n from auth.mfa_factors f where f.user_id = me and f.status::text = 'verified';
  if n = 1 and (select required from public.two_step_settings) then
    return public._pt_err('required', 'Two-step login is required for staff. Set it up on another phone first, then remove this one.');
  end if;
  delete from auth.mfa_factors where id = factor_id and user_id = me;
  if n = 1 then
    delete from public.staff_recovery_codes where member_id = me;
    update public.staff_two_step set must_set_up = false where member_id = me;
  end if;
  perform public._two_step_log(me, case when n = 1 then 'off' else 'phone_removed' end);
  return jsonb_build_object('ok', true, 'left', n - 1);
end;
$$;

-- ---------------------------------------------------------------------
-- 4. For the Developer and Super Admins
-- ---------------------------------------------------------------------
create or replace function public.two_step_staff() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  mine text := public.my_role();
begin
  if mine is null or mine not in ('developer', 'super_admin') then
    return public._pt_err('not_admin', 'Only the Developer and Super Admins see this.');
  end if;
  return jsonb_build_object('ok', true,
    'on', coalesce((select is_on from public.features where key = 'two_step'), false),
    'required', (select required from public.two_step_settings),
    'changed_at', (select changed_at from public.two_step_settings), 'changed_by', (select changed_by_email from public.two_step_settings),
    'can_require', public._second_step_done(auth.uid())
      and exists (select 1 from public.staff_recovery_codes where member_id = auth.uid() and used_at is null),
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'me', p.id = auth.uid(),
        'role', case when p.is_developer then 'developer' when p.is_super_admin then 'super_admin' else 'admin' end,
        'set_up', public._two_step_set_up(p.id),
        'codes_left', (select count(*) from public.staff_recovery_codes c where c.member_id = p.id and c.used_at is null),
        'can_help', p.id <> auth.uid() and public._two_step_set_up(p.id) and (mine = 'developer' or not p.is_super_admin))
        order by p.is_developer desc, p.is_super_admin desc, p.name), '[]'::jsonb)
      from public.profiles p where p.is_admin and p.status = 'approved'));
end;
$$;

-- Somebody lost their phone and their codes. Whoever does this has checked that it is really them.
-- It ends all their logins, and they have no staff rights until they set it up again.
create or replace function public.two_step_help(target uuid, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  mine text := public.my_role();
  t public.profiles;
begin
  if mine is null or mine not in ('developer', 'super_admin') then
    return public._pt_err('not_admin', 'Only the Developer and Super Admins do this.');
  end if;
  if reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    return public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  end if;
  select * into t from public.profiles where id = target;
  if not found or not public._two_step_set_up(target) then
    return public._pt_err('not_found', 'This person has no two-step login.');
  elsif target = auth.uid() then
    return public._pt_err('self', 'Use your own Profile page, or a recovery code.');
  elsif t.is_super_admin and mine <> 'developer' then
    return public._pt_err('not_allowed', 'Only the Developer does this for a Super Admin.');
  end if;
  insert into public.staff_two_step (member_id, must_set_up) values (target, true)
  on conflict (member_id) do update set must_set_up = true, tries = 0;
  delete from public.staff_recovery_codes where member_id = target;
  delete from auth.mfa_factors where user_id = target;
  perform public.end_member_sessions(target);
  perform public._two_step_log(target, 'helped', trim(reason));
  return jsonb_build_object('ok', true);
end;
$$;

-- Required for all staff, or not. Turning it on needs a login with the code and recovery codes, so whoever does it
-- has proven that both ways work for them.
create or replace function public.two_step_require(turn_on boolean, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  mine text := public.my_role();
  mail text := (select email from public.profiles where id = auth.uid());
  was boolean;
begin
  if mine is null or mine not in ('developer', 'super_admin') then
    return public._pt_err('not_admin', 'Only the Developer and Super Admins change this.');
  end if;
  if turn_on is null or reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    return public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  end if;
  if turn_on and not coalesce((select is_on from public.features where key = 'two_step'), false) then
    return public._pt_err('off', 'Turn on Two-step login under Settings > Features first.');
  end if;
  if turn_on and not public._second_step_done(auth.uid()) then
    return public._pt_err('set_up_first', 'Set up your own two-step login first, and log in with it.');
  end if;
  if turn_on and not exists (select 1 from public.staff_recovery_codes where member_id = auth.uid() and used_at is null) then
    return public._pt_err('codes_first', 'Make your recovery codes first, and keep them somewhere other than your phone.');
  end if;
  select required into was from public.two_step_settings for update;
  if was <> turn_on then
    update public.two_step_settings set required = turn_on, changed_at = now(), changed_by_email = mail where id;  -- Supabase refuses an update without "where"
    insert into public.permission_changes (changed_by, changed_by_email, role, perm, old_value, new_value, reason)
    values (auth.uid(), mail, 'feature', 'two_step_required', was, turn_on, trim(reason));
  end if;
  return jsonb_build_object('ok', true, 'required', turn_on);
end;
$$;

-- Whoever stops being staff is a member with a password, like all the others: nothing on the members' side asks for a code.
create or replace function public._two_step_leave() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  delete from auth.mfa_factors where user_id = new.id;
  delete from public.staff_recovery_codes where member_id = new.id;
  delete from public.staff_two_step where member_id = new.id;
  return null;
end;
$$;
drop trigger if exists two_step_leave on public.profiles;
create trigger two_step_leave after update of is_admin on public.profiles
  for each row when (old.is_admin and not new.is_admin) execute function public._two_step_leave();

do $$
declare f text;
begin
  foreach f in array array['public._two_step_leave()', 'public._second_step_done(uuid)', 'public._two_step_set_up(uuid)', 'public._second_step_due(uuid)',
    'public._two_step_log(uuid, text, text)', 'public._is_staff_account(uuid)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array['public.two_step_me()', 'public.two_step_codes_new()', 'public.two_step_recover(text)', 'public.two_step_remove(uuid)',
    'public.two_step_staff()', 'public.two_step_help(uuid, text)', 'public.two_step_require(boolean, text)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'staff rights ask for the second step' as what,
  case when pg_get_functiondef('public._role_of(uuid)'::regprocedure) like '%\_second\_step\_due%'
        and pg_get_functiondef('public.is_admin()'::regprocedure) like '%\_second\_step\_due%'
        and pg_get_functiondef('public.is_super_admin()'::regprocedure) like '%\_second\_step\_due%' then 'OK' else 'RUN 022 AGAIN' end as result
union all select 'the temporary password still counts too', case when pg_get_functiondef('public._role_of(uuid)'::regprocedure) like '%must_change_password%' then 'OK' else 'RUN 021, THEN 022 AGAIN' end
union all select 'this file can read the login service', case when has_table_privilege('auth.mfa_factors', 'select, delete') and has_table_privilege('auth.sessions', 'select, delete') then 'OK' else 'STOP: TELL THE DEVELOPER' end
union all select 'nobody reads the recovery codes', case when not has_table_privilege('authenticated', 'public.staff_recovery_codes', 'select')
  and not has_table_privilege('anon', 'public.staff_recovery_codes', 'select') then 'OK' else 'RUN 022 AGAIN' end
union all select 'required for all staff', case when required then 'OK, yes' else 'OK, not yet' end from public.two_step_settings
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'two_step';

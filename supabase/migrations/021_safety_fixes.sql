-- =====================================================================
-- AnchorClub — safety fixes before real members join (stage 7)
-- (run once in Supabase -> SQL Editor, AFTER 020). Safe to re-run.
--
-- 1. A temporary password opens nothing. After an admin reset, somebody else knows the
--    password. Until now only the screens asked for a new one: whoever called the
--    database directly could still pay, set a points PIN or redeem. Now the database
--    says no to everything except reading the member's own details and choosing a new
--    password (finish_password_change(), from 011).
-- 2. Every change of a registered name or a display name is written to the change log,
--    with the old and the new name. A display name can change 10 times in 24 hours.
--
-- No on/off switch: turning a safety rule off would be the hole itself.
-- What a member did BEFORE the reset stays: an open Send code can still be collected,
-- and it still gives the points back when it expires.
--
-- RUN THIS FILE AGAIN after re-running any of 009-020. They can put back a version of
-- these functions that doesn't ask. The check at the end says so.
-- =====================================================================

-- True while the member still has to replace a temporary password.
create or replace function public._new_password_due(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select must_change_password from public.profiles where id = member), false);
$$;
revoke all on function public._new_password_due(uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------
-- 1. The questions every other function and row rule asks
-- ---------------------------------------------------------------------
-- No role means no permission: has_perm(), my_permissions(), companies, rewards, introductions, deals and staff all follow.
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

create or replace function public.is_approved_member() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select status = 'approved' and not must_change_password from public.profiles where id = auth.uid()), false);
$$;

-- ---------------------------------------------------------------------
-- 2. What doesn't ask one of those
-- ---------------------------------------------------------------------
create or replace function public._pt_actor_check(actor uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if actor is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if public._new_password_due(actor) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  if not (select transfers_enabled from public.point_settings) then
    return public._pt_err('transfers_off', 'Point transfers are switched off for now.');
  end if;
  if not public._pt_member_ok(actor) then
    return public._pt_err('not_allowed', 'Your points can''t be used right now. Please contact the club.');
  end if;
  if not public._pt_rate_hit(actor) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  return null;
end;
$$;

create or replace function public.points_cancel(code_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.point_codes;
  bal bigint;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if public._new_password_due(me) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.point_codes where id = code_id and creator_id = me for update;
  if not found then
    return public._pt_err('not_found', 'Code not found.');
  end if;
  if c.status <> 'open' then
    return public._pt_err(c.status, 'This code has already been ' || c.status || '.');
  end if;
  update public.point_codes
  set status = case when c.expires_at <= now() then 'expired' else 'cancelled' end, closed_at = now()
  where id = c.id;
  if c.kind = 'gift' then
    perform 1 from public.point_accounts where member_id = me for update;
    bal := public._pt_post(me, c.amount, 'gift_refund', null, c.id, 'Send code cancelled');
  end if;
  perform public._pt_sweep_own(me);
  return jsonb_build_object('ok', true, 'refunded', case when c.kind = 'gift' then c.amount else 0 end,
                            'balance', (select balance from public.point_accounts where member_id = me));
end;
$$;

create or replace function public.points_set_pin(password text, new_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  p public.point_pins;
  enc text;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if not exists (select 1 from public.profiles where id = me and status = 'approved') then
    return public._pt_err('not_allowed', 'Your account must be approved first.');
  end if;
  if public._new_password_due(me) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  if new_pin is null or new_pin !~ '^[0-9]{6}$' then
    return public._pt_err('bad_pin', 'The PIN must be 6 digits.');
  end if;
  if new_pin ~ '^(\d)\1{5}$' or new_pin in ('123456', '654321', '012345', '543210') then
    return public._pt_err('weak_pin', 'Please choose a PIN that is harder to guess.');
  end if;
  select * into s from public.point_settings;
  insert into public.point_pins (member_id) values (me) on conflict (member_id) do nothing;
  select * into p from public.point_pins where member_id = me for update;
  if p.locked_until is not null and p.locked_until > now() then
    return public._pt_err('pin_locked', public._pt_pin_message('pin_locked'));
  end if;
  select encrypted_password into enc from auth.users where id = me;
  if enc is null or password is null or extensions.crypt(password, enc) <> enc then
    if p.failed_tries + 1 >= s.pin_max_tries then
      update public.point_pins
      set failed_tries = 0, locked_until = now() + make_interval(mins => s.pin_lock_minutes)
      where member_id = me;
      return public._pt_err('pin_locked', public._pt_pin_message('pin_locked'));
    end if;
    update public.point_pins set failed_tries = failed_tries + 1 where member_id = me;
    return public._pt_err('wrong_password', 'Wrong password.');
  end if;
  update public.point_pins
  set pin_hash = extensions.crypt(new_pin, extensions.gen_salt('bf', 10)),
      failed_tries = 0, locked_until = null, updated_at = now()
  where member_id = me;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.points_my()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  a public.point_accounts;
  p public.point_pins;
  s public.point_settings;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  perform public._pt_sweep_own(me);
  select * into a from public.point_accounts where member_id = me;
  select * into p from public.point_pins where member_id = me;
  select * into s from public.point_settings;
  return jsonb_build_object(
    'ok', true,
    'balance', coalesce(a.balance, 0),
    'stock', coalesce(a.stock, 0),
    'frozen', coalesce(a.frozen, false),
    'can_use', public._pt_member_ok(me) and not public._new_password_due(me),
    'member_no', (select member_no from public.profiles where id = me),
    'name', (select name from public.profiles where id = me),
    'is_admin', public.is_admin(),
    'is_super_admin', public.is_super_admin(),
    'is_developer', public.is_developer(),
    'role', public.my_role(),
    'permissions', to_jsonb(public.my_permissions()),
    'pin_set', p.pin_hash is not null,
    'pin_locked_until', case when p.locked_until > now() then p.locked_until end,
    'transfers_enabled', s.transfers_enabled,
    'max_per_transfer', s.max_per_transfer,
    'daily_send_limit', s.daily_send_limit,
    'sent_24h', public._pt_sent_24h(me),
    'request_minutes', s.request_minutes,
    'gift_minutes', s.gift_minutes
  );
end;
$function$;

create or replace function public.reward_use_now(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.reward_claims;
begin
  if public._new_password_due(auth.uid()) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  if not public._pt_member_ok(auth.uid()) then
    return public._pt_err('not_allowed', 'Your points and rewards can''t be used right now. Please contact the club.');
  end if;
  select * into c from public.reward_claims where id = target and member_id = auth.uid() for update;
  if not found then
    return public._pt_err('not_found', 'This isn''t there any more.');
  elsif c.partner_id is null then
    return public._pt_err('staff_only', 'Club staff confirm this one. Show them the code.');
  end if;
  return public._rw_use(c);
end;
$$;

create or replace function public.set_card_design(new_design text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  p  public.profiles;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
  end if;
  if public._new_password_due(me) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  if new_design is null
     or new_design not in ('deep_sky', 'open_sky', 'my_element', 'clean_white', 'earth_night') then
    return public._pt_err('bad_design', 'Please choose one of the card designs.');
  end if;
  select * into p from public.profiles where id = me;
  if not found then
    return public._pt_err('no_profile', 'We couldn''t find your member account.');
  end if;
  -- Super Admins have all five elements, so no single one to colour the card (015).
  -- Only checked when choosing: the app shows deep_sky if the element goes away later.
  if new_design = 'my_element' and (p.is_super_admin or p.membership_type is null) then
    return public._pt_err('bad_design', 'Your account has no single element, so please choose another design.');
  end if;
  update public.profiles set card_design = new_design where id = me;
  return jsonb_build_object('ok', true, 'card_design', new_design);
end;
$$;

create or replace function public.guard_profile_columns() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') and old.must_change_password then
    raise exception 'Choose your own password first.';
  end if;
  if current_user in ('authenticated', 'anon')
     and (new.id, new.name, new.email, new.status, new.is_admin, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin, new.is_developer, new.display_name,
          new.card_design)
         is distinct from
         (old.id, old.name, old.email, old.status, old.is_admin, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin, old.is_developer, old.display_name,
          old.card_design) then
    raise exception 'You can only change your phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. Name changes in the change log
-- ---------------------------------------------------------------------
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality',
                   'super_admin', 'developer', 'card_id', 'name', 'display_name',
                   'two_step'));                                       -- two_step comes with 022; here too, so this file can run again after it
create index if not exists member_changes_member on public.member_changes (member_id, changed_at desc);

create or replace function public.log_member_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  who uuid := auth.uid();
  who_email text := (select email from public.profiles where id = auth.uid());
begin
  if tg_op = 'INSERT' then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, new_value)
    values (who, who_email, new.id, new.email, 'joined', new.status::text);
    return new;
  end if;
  if new.status is distinct from old.status then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'status', old.status::text, new.status::text);
  end if;
  if new.is_admin is distinct from old.is_admin then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'admin', old.is_admin::text, new.is_admin::text);
  end if;
  if new.membership_type is distinct from old.membership_type then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'type', old.membership_type::text, new.membership_type::text);
  end if;
  if new.nationality is distinct from old.nationality then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'nationality', old.nationality, new.nationality);
  end if;
  if new.name is distinct from old.name then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'name', old.name, new.name);
  end if;
  if new.display_name is distinct from old.display_name then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'display_name', old.display_name, new.display_name);
  end if;
  return new;
end;
$$;
revoke execute on function public.log_member_change() from public, anon, authenticated;
drop trigger if exists log_member_change on public.profiles;
create trigger log_member_change
  after insert or update of status, is_admin, membership_type, nationality, name, display_name on public.profiles
  for each row execute function public.log_member_change();

create or replace function public.set_display_name(new_name text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  was text;
  n  text;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
  end if;
  if public._new_password_due(me) then
    return public._pt_err('not_allowed', 'Choose your own password first. The club gave you a temporary one.');
  end if;
  n := nullif(btrim(regexp_replace(coalesce(new_name, ''),
         '[\t\n\u000b\f\r \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]+', ' ', 'g'), ' '), '');
  if char_length(n) > 30 then
    return public._pt_err('too_long', 'Keep your display name to 30 characters.');
  end if;
  if n ~ '[\u0001-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]' then
    return public._pt_err('hidden_characters', 'Please remove the hidden characters from your display name.');
  end if;
  if normalize(n, NFKC) ~* 'earth\s*card' then
    return public._pt_err('reserved_words', 'Your display name can''t contain "Earth Card".');
  end if;
  -- One change at a time, so the count below can't be passed by many calls at once.
  select display_name into was from public.profiles where id = me for update;
  if not found then
    return public._pt_err('no_profile', 'We couldn''t find your member account.');
  end if;
  if n is not distinct from was then
    return jsonb_build_object('ok', true, 'display_name', n);
  end if;
  -- Every change is a line in the change log, so nobody may fill the log with them.
  if (select count(*) from public.member_changes
      where member_id = me and changed_by = me and field = 'display_name' and changed_at > now() - interval '24 hours') >= 10 then
    return public._pt_err('too_many', 'You changed your display name 10 times today. Please try again tomorrow.');
  end if;
  update public.profiles set display_name = n where id = me;
  return jsonb_build_object('ok', true, 'display_name', n);
end;
$$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'a temporary password has no permission' as what,
  case when pg_get_functiondef('public._role_of(uuid)'::regprocedure) like '%must_change_password%'
        and pg_get_functiondef('public.is_approved_member()'::regprocedure) like '%must_change_password%'
        and pg_get_functiondef('public.is_admin()'::regprocedure) like '%must_change_password%'
        and pg_get_functiondef('public.is_super_admin()'::regprocedure) like '%must_change_password%' then 'OK' else 'RUN 021 AGAIN' end as result
union all select 'and moves no points', case when (select bool_and(pg_get_functiondef(f::regprocedure) like '%\_new\_password\_due%')
  from unnest(array['public._pt_actor_check(uuid)', 'public.points_cancel(uuid)', 'public.points_set_pin(text, text)', 'public.points_my()', 'public.reward_use_now(uuid)']) f)
  then 'OK' else 'RUN 021 AGAIN' end
union all select 'and changes no name, card or phone', case when pg_get_functiondef('public.set_display_name(text)'::regprocedure) like '%\_new\_password\_due%'
  and pg_get_functiondef('public.set_card_design(text)'::regprocedure) like '%\_new\_password\_due%'
  and pg_get_functiondef('public.guard_profile_columns()'::regprocedure) like '%own password first%' then 'OK' else 'RUN 021 AGAIN' end
union all select 'name changes are written down', case when pg_get_functiondef('public.log_member_change()'::regprocedure) like '%display_name%'
  and pg_get_triggerdef((select oid from pg_trigger where tgname = 'log_member_change' and tgrelid = 'public.profiles'::regclass)) like '%display_name%' then 'OK' else 'RUN 021 AGAIN' end;

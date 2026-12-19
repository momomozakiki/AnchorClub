-- 014: Roles and permissions, a second Super Admin, Earth Card ID 0, and the five elements.
--
-- Run after 013 (Super Admin and top-ups). Safe to run more than once.
--
-- 1. Roles. Every approved account has one role, worked out from its flags:
--      Developer    is_developer (and Super Admin, and admin). At most one. Always has every permission.
--      Super Admin  is_super_admin (and admin). Creates points, like the Developer. More than one allowed.
--      Admin        is_admin.
--      Member       everyone else who is approved.
--    Developer and Super Admin are set only by the owner in the Supabase SQL Editor, never from the site.
-- 2. Permissions. A fixed list of 30 (permission_keys). role_permissions holds which role has which;
--    some cells are locked (_perm_lock). Every database function and row rule checks has_perm(key),
--    so hiding a button is never the only guard.
--    The Developer changes the Super Admin, Admin and Member columns; a Super Admin changes the Admin
--    and Member columns, and only for permissions they hold themselves. Every change needs a reason
--    and is written to permission_changes.
-- 3. Earth Card ID 0. IDs may now start at 0, and the owner can move an ID in the SQL Editor
--    (set anchorclub.renumber to 'on' first). Members still can't change theirs. Each move is logged.
-- 4. The five elements: 金 Gold, 木 Wood, 水 Water, 火 Fire, 土 Earth. Wind becomes Gold. New members
--    start at Gold. Points per type become 1M, 3M, 7M, 10M, 12M (only the first time this runs).
--    The Developer and Super Admins have no element: they create any element's points, so none are
--    added to their own balance and their type can't be set (the owner's choice, Dec 19 2026).

-- ---------------------------------------------------------------------------
-- 1. Roles
-- ---------------------------------------------------------------------------
alter table public.profiles add column if not exists is_developer boolean not null default false;

do $$ begin
  alter table public.profiles add constraint profiles_developer_is_super_admin
    check (not is_developer or (is_super_admin and is_admin));
exception when duplicate_object then null; end $$;

-- More than one Super Admin from now on; still only one Developer.
drop index if exists public.profiles_one_super_admin;
create unique index if not exists profiles_one_developer on public.profiles ((true)) where is_developer;

alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality',
                   'super_admin', 'developer', 'card_id'));

-- Members may still change only their own name and phone.
create or replace function public.guard_profile_columns() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.tier, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin, new.is_developer)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.tier, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin, old.is_developer) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- Super Admin and Developer are set only in the SQL Editor: never at sign-up, never by the site,
-- never by an Edge Function.
create or replace function public.guard_super_admin() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' and (new.is_super_admin or new.is_developer) then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  if tg_op = 'UPDATE'
     and (new.is_super_admin, new.is_developer) is distinct from (old.is_super_admin, old.is_developer)
     and current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_super_admin() from public, anon, authenticated;

create or replace function public.log_super_admin_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.is_super_admin is distinct from old.is_super_admin then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (auth.uid(), (select email from public.profiles where id = auth.uid()),
            new.id, new.email, 'super_admin', old.is_super_admin::text, new.is_super_admin::text);
  end if;
  if new.is_developer is distinct from old.is_developer then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (auth.uid(), (select email from public.profiles where id = auth.uid()),
            new.id, new.email, 'developer', old.is_developer::text, new.is_developer::text);
  end if;
  return new;
end;
$$;
revoke execute on function public.log_super_admin_change() from public, anon, authenticated;
drop trigger if exists log_super_admin_change on public.profiles;
create trigger log_super_admin_change
  after update of is_super_admin, is_developer on public.profiles
  for each row execute function public.log_super_admin_change();

-- The role of an account: developer, super_admin, admin, member, or null (not approved / no account).
create or replace function public._role_of(member uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
           when p.status <> 'approved' then null
           when p.is_developer and p.is_super_admin and p.is_admin then 'developer'
           when p.is_super_admin and p.is_admin then 'super_admin'
           when p.is_admin then 'admin'
           else 'member'
         end
  from public.profiles p where p.id = member;
$$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select public._role_of(auth.uid());
$$;

create or replace function public.is_developer() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public._role_of(auth.uid()) = 'developer', false);
$$;

-- ---------------------------------------------------------------------------
-- 2. Permissions
-- ---------------------------------------------------------------------------
create table if not exists public.permission_keys (
  key            text primary key check (key ~ '^[a-z_]+\.[a-z_]+$'),
  grp            text not null check (grp in ('members', 'points', 'news', 'promos', 'settings')),
  label          text not null,
  sort           integer not null,
  default_super_admin boolean not null,
  default_admin  boolean not null,
  default_member boolean not null
);
alter table public.permission_keys enable row level security;
drop policy if exists "signed in read permission list" on public.permission_keys;
create policy "signed in read permission list" on public.permission_keys
  for select to authenticated using (true);

-- The list. A key is never renamed; labels and order may change.
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('clients.view',          'members',  'See the Clients list and member details',                       10, true, true,  false),
  ('clients.export',        'members',  'Export the Clients list as a CSV file',                          20, true, true,  false),
  ('members.approve',       'members',  'Approve or reject sign-ups',                                     30, true, true,  false),
  ('members.edit_details',  'members',  'Change a member''s nationality',                                 40, true, true,  false),
  ('members.set_type',      'members',  'Change a member''s membership type (adds its points from your top-up stock)', 50, true, true, false),
  ('members.set_tier',      'members',  'Change a member''s tier (Basic, Silver, Gold)',                  60, true, true,  false),
  ('members.reset_password','members',  'Reset a member''s password and confirm their email',            70, true, true,  false),
  ('members.admin',         'members',  'Give or remove admin access',                                    80, true, false, false),
  ('changelog.view',        'members',  'See the member change log',                                      90, true, true,  false),
  ('points.create',         'points',   'Create points and give admins top-up stock',                    110, true, false, false),
  ('points.topup',          'points',   'Top up members from your top-up stock (QR or without meeting)', 120, true, true,  false),
  ('points.take_back',      'points',   'Take back points you topped up',                                130, true, true,  false),
  ('points.request_stock',  'points',   'Ask a Super Admin for top-up stock',                            140, false, true, false),
  ('points.view_all',       'points',   'See every member''s points and history',                        150, true, true,  false),
  ('points.audit',          'points',   'Points audit (totals check)',                                   160, true, true,  false),
  ('points.freeze',         'points',   'Freeze or unfreeze a member''s points',                         170, true, true,  false),
  ('points.clear_pin',      'points',   'Clear a member''s points PIN',                                  180, true, true,  false),
  ('points.cancel_code',    'points',   'Cancel a member''s open QR code',                               190, true, true,  false),
  ('points.sweep',          'points',   'Clear expired QR codes for everyone',                           200, true, true,  false),
  ('points.limits',         'points',   'Change points limits (per transfer, per day, code minutes, PIN tries)', 210, true, false, false),
  ('points.pause',          'points',   'Pause all transfers (emergency stop)',                          220, true, true,  false),
  ('points.send',           'points',   'Send and gift points by QR',                                    230, true, true,  true),
  ('news.read',             'news',     'Read News',                                                     310, true, true,  true),
  ('news.post',             'news',     'Post news',                                                     320, true, true,  false),
  ('news.edit',             'news',     'Edit, pin or delete news',                                      330, true, true,  false),
  ('promos.manage',         'promos',   'See, add and turn promo codes on or off',                       410, true, true,  false),
  ('offers.use',            'promos',   'Use promo codes on My offers',                                  420, true, true,  true),
  ('settings.whatsapp',     'settings', 'Business WhatsApp number',                                      510, true, true,  false),
  ('settings.membership_points', 'settings', 'Points for each membership type',                          520, true, false, false),
  ('permissions.manage',    'settings', 'Permissions page',                                              530, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;

create table if not exists public.role_permissions (
  role       text not null check (role in ('super_admin', 'admin', 'member')),
  perm       text not null references public.permission_keys (key) on delete cascade,
  granted    boolean not null,
  updated_at timestamptz not null default now(),
  primary key (role, perm)
);
alter table public.role_permissions enable row level security;
-- No policies: read and changed only through the functions below.

-- Defaults, the first time only: a cell someone already set keeps its value.
insert into public.role_permissions (role, perm, granted)
select r.role, k.key,
       case r.role when 'super_admin' then k.default_super_admin
                   when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k
cross join (values ('super_admin'), ('admin'), ('member')) r(role)
on conflict (role, perm) do nothing;

create table if not exists public.permission_changes (
  id               bigint generated always as identity primary key,
  changed_at       timestamptz not null default now(),
  changed_by       uuid,
  changed_by_email text,
  role             text not null,
  perm             text not null,
  old_value        boolean,
  new_value        boolean not null,
  reason           text not null
);
alter table public.permission_changes enable row level security;
create index if not exists permission_changes_at on public.permission_changes (changed_at desc);

-- Locked cells. Returns the value the cell always has, or null when it is free.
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

create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  lk boolean;
begin
  if r is null or not exists (select 1 from public.permission_keys where key = k) then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- What every function and row rule asks.
create or replace function public.has_perm(k text) returns boolean
language sql stable security definer set search_path = public as $$
  select public._has_perm_as(auth.uid(), k);
$$;

-- For the admin-reset-password Edge Function, which runs with the service key.
create or replace function public.member_has_perm(member uuid, k text) returns boolean
language sql stable security definer set search_path = public as $$
  select public._has_perm_as(member, k);
$$;

create or replace function public.my_permissions() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(k.key order by k.sort), '{}')
  from public.permission_keys k where public._has_perm_as(auth.uid(), k.key);
$$;

-- The columns an editor may change.
create or replace function public._perm_columns_for(editor text) returns text[]
language sql immutable set search_path = public as $$
  select case editor
    when 'developer' then array['super_admin', 'admin', 'member']
    when 'super_admin' then array['admin', 'member']
    else '{}'::text[] end;
$$;

-- Why the editor can't change this cell, or null when they can.
create or replace function public._perm_cannot_edit(editor text, r text, k text) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  lock_reason text := public._perm_lock_reason(r, k);
begin
  if lock_reason is not null then
    return lock_reason;
  end if;
  if not r = any (public._perm_columns_for(editor)) then
    return case when r = 'super_admin' then 'Only the Developer changes what Super Admins can do.'
                else 'You can''t change this column.' end;
  end if;
  if editor <> 'developer' and not public.has_perm(k) then
    return 'You don''t have this permission, so you can''t give it.';
  end if;
  return null;
end;
$$;

-- The grid for the Permissions page.
create or replace function public.permissions_grid() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  editor text := public.my_role();
begin
  if not public.has_perm('permissions.manage') then
    return jsonb_build_object('ok', false, 'error', 'not_admin',
                              'message', 'You don''t have permission to open the Permissions page.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'me', editor,
    'roles', jsonb_build_array('developer', 'super_admin', 'admin', 'member'),
    'rows', (
      select jsonb_agg(jsonb_build_object(
        'key', k.key, 'group', k.grp, 'label', k.label,
        'cells', jsonb_build_object(
          'developer', jsonb_build_object('on', true, 'lock', public._perm_lock_reason('developer', k.key)),
          'super_admin', public._perm_cell(editor, 'super_admin', k.key, k.default_super_admin),
          'admin', public._perm_cell(editor, 'admin', k.key, k.default_admin),
          'member', public._perm_cell(editor, 'member', k.key, k.default_member)))
        order by k.sort)
      from public.permission_keys k));
end;
$$;

create or replace function public._perm_cell(editor text, r text, k text, dflt boolean) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'on', coalesce(public._perm_lock(r, k),
                   (select granted from public.role_permissions where role = r and perm = k), false),
    'default', coalesce(public._perm_lock(r, k), dflt),
    'lock', public._perm_lock_reason(r, k),
    'why_not', public._perm_cannot_edit(editor, r, k));
$$;

-- Save changed cells: [{"role":"admin","key":"members.admin","on":true}, ...]. All or nothing.
create or replace function public.permissions_save(changes jsonb, reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  editor text := public.my_role();
  c jsonb;
  r text;
  k text;
  v boolean;
  why text;
  old_v boolean;
  n integer := 0;
begin
  if not public.has_perm('permissions.manage') then
    return jsonb_build_object('ok', false, 'error', 'not_admin',
                              'message', 'You don''t have permission to change permissions.');
  end if;
  if reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    return jsonb_build_object('ok', false, 'error', 'bad_reason', 'message', 'Give a reason (3 to 200 characters).');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'array' or jsonb_array_length(changes) = 0
     or jsonb_array_length(changes) > 200 then
    return jsonb_build_object('ok', false, 'error', 'bad_changes', 'message', 'No changes given.');
  end if;
  -- Check every cell before changing any.
  for c in select * from jsonb_array_elements(changes) loop
    r := c ->> 'role'; k := c ->> 'key';
    if jsonb_typeof(c -> 'on') is distinct from 'boolean'
       or not exists (select 1 from public.permission_keys where key = k) then
      return jsonb_build_object('ok', false, 'error', 'bad_changes', 'message', 'Unknown permission.');
    end if;
    why := public._perm_cannot_edit(editor, r, k);
    if why is not null then
      return jsonb_build_object('ok', false, 'error', 'locked', 'message', why, 'role', r, 'key', k);
    end if;
  end loop;
  perform 1 from public.role_permissions for update;
  for c in select * from jsonb_array_elements(changes) loop
    r := c ->> 'role'; k := c ->> 'key'; v := (c ->> 'on')::boolean;
    select granted into old_v from public.role_permissions where role = r and perm = k;
    if old_v is distinct from v then
      insert into public.role_permissions (role, perm, granted, updated_at) values (r, k, v, now())
      on conflict (role, perm) do update set granted = excluded.granted, updated_at = now();
      insert into public.permission_changes (changed_by, changed_by_email, role, perm, old_value, new_value, reason)
      values (me, (select email from public.profiles where id = me), r, k, old_v, v, trim(reason));
      n := n + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'changed', n);
end;
$$;

-- Put the columns this editor may change back to their defaults.
create or replace function public.permissions_reset(reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  editor text := public.my_role();
  changes jsonb;
begin
  if not public.has_perm('permissions.manage') then
    return jsonb_build_object('ok', false, 'error', 'not_admin',
                              'message', 'You don''t have permission to change permissions.');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('role', rp.role, 'key', rp.perm,
           'on', case rp.role when 'super_admin' then k.default_super_admin
                              when 'admin' then k.default_admin else k.default_member end)), '[]'::jsonb)
  into changes
  from public.role_permissions rp join public.permission_keys k on k.key = rp.perm
  where rp.role = any (public._perm_columns_for(editor))
    and public._perm_lock(rp.role, rp.perm) is null
    and rp.granted is distinct from (case rp.role when 'super_admin' then k.default_super_admin
                                                  when 'admin' then k.default_admin else k.default_member end)
    and public._perm_cannot_edit(editor, rp.role, rp.perm) is null;
  if jsonb_array_length(changes) = 0 then
    return jsonb_build_object('ok', true, 'changed', 0);
  end if;
  return public.permissions_save(changes, reason);
end;
$$;

drop policy if exists "permission managers read changes" on public.permission_changes;
create policy "permission managers read changes" on public.permission_changes
  for select to authenticated using (public.has_perm('permissions.manage'));

-- ---------------------------------------------------------------------------
-- 3. Earth Card ID 0, and moving an ID in the SQL Editor
-- ---------------------------------------------------------------------------
alter table public.profiles drop constraint if exists profiles_member_no_range;
alter table public.profiles add constraint profiles_member_no_range check (member_no between 0 and 99999999);
alter table public.point_codes drop constraint if exists point_codes_for_member_no_check;
alter table public.point_codes add constraint point_codes_for_member_no_check
  check (for_member_no is null or for_member_no between 0 and 99999999);

create or replace function public.guard_member_no() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.member_no := nextval('public.earth_card_no_seq');
  elsif new.member_no is distinct from old.member_no then
    -- Only the owner, in the SQL Editor, after: select set_config('anchorclub.renumber', 'on', true);
    if current_user in ('authenticated', 'anon', 'service_role')
       or coalesce(current_setting('anchorclub.renumber', true), '') <> 'on' then
      raise exception 'The Earth Card ID No. cannot be changed';
    end if;
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (null, null, new.id, new.email, 'card_id', lpad(old.member_no::text, 8, '0'), lpad(new.member_no::text, 8, '0'));
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_member_no() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. The five elements: 金 Gold, 木 Wood, 水 Water, 火 Fire, 土 Earth
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
             where t.typname = 'membership_type' and e.enumlabel = 'wind') then
    alter type public.membership_type rename value 'wind' to 'gold';
    -- New points per type, set once: later changes on the Settings page are kept.
    update public.membership_types set points = case type::text
        when 'gold' then 1000000 when 'wood' then 3000000 when 'water' then 7000000
        when 'fire' then 10000000 when 'earth' then 12000000 end,
      updated_at = now(), updated_by_email = null;
  end if;
end $$;
alter table public.profiles alter column membership_type set default 'gold';

-- How a type is written in notes: "金 Gold".
create or replace function public._type_label(t public.membership_type) returns text
language sql immutable set search_path = public as $$
  select case t::text when 'gold' then '金 Gold' when 'wood' then '木 Wood' when 'water' then '水 Water'
                      when 'fire' then '火 Fire' when 'earth' then '土 Earth' else initcap(t::text) end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Every check uses a permission (functions)
-- ---------------------------------------------------------------------------
create or replace function public.admin_confirm_email(target uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.reset_password') then
    raise exception 'You don''t have permission to confirm emails';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  -- confirmed_at is worked out by Supabase from email_confirmed_at; only set this one.
  update auth.users set email_confirmed_at = now()
  where id = target and email_confirmed_at is null;
end;
$function$;

create or replace function public.admin_email_status()
 RETURNS TABLE(member_id uuid, email_confirmed boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.reset_password') then
    raise exception 'You don''t have permission to see email status';
  end if;
  return query
    select p.id, (u.email_confirmed_at is not null)
    from public.profiles p
    join auth.users u on u.id = p.id;
end;
$function$;

create or replace function public.points_admin_accounts()
 RETURNS TABLE(member_id uuid, name text, email text, member_no bigint, status text, balance bigint, frozen boolean, pin_set boolean, stock bigint, is_admin boolean, is_super_admin boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if not public.has_perm('points.view_all') then
    raise exception 'You don''t have permission to see all balances';
  end if;
  return query
    select p.id, p.name, p.email, p.member_no, p.status::text, a.balance, a.frozen,
           exists (select 1 from public.point_pins pp where pp.member_id = p.id and pp.pin_hash is not null),
           a.stock, p.is_admin, p.is_super_admin
    from public.profiles p
    join public.point_accounts a on a.member_id = p.id
    order by p.member_no;
end;
$function$;

create or replace function public.points_admin_cancel_code(code_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  c public.point_codes;
begin
  if not public.has_perm('points.cancel_code') then
    return public._pt_err('not_admin', 'You don''t have permission to cancel other members'' codes.');
  end if;
  select * into c from public.point_codes where id = code_id for update;
  if not found then
    return public._pt_err('not_found', 'Code not found.');
  end if;
  if c.status <> 'open' then
    return public._pt_err(c.status, 'This code has already been ' || c.status || '.');
  end if;
  update public.point_codes set status = 'cancelled', closed_at = now() where id = c.id;
  if c.kind = 'gift' then
    perform 1 from public.point_accounts where member_id = c.creator_id for update;
    perform public._pt_post(c.creator_id, c.amount, 'gift_refund', null, c.id, 'Send code cancelled by an admin');
  end if;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action, detail)
  values (me, (select email from public.profiles where id = me), c.creator_id, 'cancel_code', c.id::text);
  return jsonb_build_object('ok', true);
end;
$function$;

create or replace function public.points_admin_clear_pin(target uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
begin
  if not public.has_perm('points.clear_pin') then
    return public._pt_err('not_admin', 'You don''t have permission to clear a PIN.');
  end if;
  delete from public.point_pins where member_id = target;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action)
  values (me, (select email from public.profiles where id = me), target, 'clear_pin');
  return jsonb_build_object('ok', true);
end;
$function$;

create or replace function public.points_admin_freeze(target uuid, do_freeze boolean, reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
begin
  if not public.has_perm('points.freeze') then
    return public._pt_err('not_admin', 'You don''t have permission to freeze points.');
  end if;
  if do_freeze is null or not exists (select 1 from public.point_accounts where member_id = target) then
    return public._pt_err('not_found', 'Member not found.');
  end if;
  update public.point_accounts
  set frozen = do_freeze, frozen_reason = case when do_freeze then nullif(trim(reason), '') end, updated_at = now()
  where member_id = target;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action, detail)
  values (me, (select email from public.profiles where id = me), target,
          case when do_freeze then 'freeze' else 'unfreeze' end, nullif(trim(reason), ''));
  return jsonb_build_object('ok', true);
end;
$function$;

create or replace function public.points_admin_sweep()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  n integer := 0;
  c record;
begin
  if not public.has_perm('points.sweep') then
    return public._pt_err('not_admin', 'You don''t have permission to clear expired codes.');
  end if;
  for c in
    select id, kind, amount, creator_id from public.point_codes
    where status = 'open' and expires_at <= now()
    order by creator_id, created_at
    for update skip locked
  loop
    update public.point_codes set status = 'expired', closed_at = now() where id = c.id;
    if c.kind = 'gift' then
      perform 1 from public.point_accounts where member_id = c.creator_id for update;
      perform public._pt_post(c.creator_id, c.amount, 'gift_refund', null, c.id, 'Send code expired');
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'expired', n);
end;
$function$;

create or replace function public.set_member_status(target uuid, new_status member_status)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.approve') then
    raise exception 'You don''t have permission to approve members';
  end if;
  if new_status is null then
    raise exception 'Status is required';
  end if;
  if target = auth.uid() then
    raise exception 'You cannot change your own status';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if (select is_super_admin from public.profiles where id = target) then
    raise exception 'The Super Admin''s status can only be changed in Supabase';
  end if;
  update public.profiles set status = new_status where id = target;
  if new_status = 'approved' then
    -- Approval is the gate, so let them log in even if "Confirm email" is on.
    update auth.users set email_confirmed_at = now()
    where id = target and email_confirmed_at is null;
    -- One balance: their membership type's points go into their balance (section 8).
    perform public._pt_credit_type(target);
  end if;
end;
$function$;

create or replace function public.set_member_admin(target uuid, make_admin boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.admin') then
    raise exception 'You don''t have permission to change admin access';
  end if;
  if make_admin is null then
    raise exception 'make_admin must be true or false';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if make_admin and (select status from public.profiles where id = target) <> 'approved' then
    raise exception 'Approve this member before making them an admin';
  end if;
  if not make_admin then
    if target = auth.uid() then
      raise exception 'You cannot remove your own admin access';
    end if;
    if (select is_super_admin from public.profiles where id = target) then
      raise exception 'The Super Admin''s admin access can only be changed in Supabase';
    end if;
    if coalesce((select stock from public.point_accounts where member_id = target), 0) > 0 then
      raise exception 'This admin still holds top-up stock. The Super Admin must take it back first.';
    end if;
    -- Lock the admin rows so two admins removing each other at the same time
    -- cannot leave the club with no admin.
    perform 1 from public.profiles where is_admin for update;
    if (select count(*) from public.profiles where is_admin and status = 'approved' and id <> target) < 1 then
      raise exception 'At least one admin is required';
    end if;
  end if;
  update public.profiles set is_admin = make_admin where id = target;
end;
$function$;

create or replace function public.set_member_nationality(target uuid, new_nationality text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  nat text := nullif(upper(trim(new_nationality)), '');
begin
  if not public.has_perm('members.edit_details') then
    raise exception 'You don''t have permission to change nationality';
  end if;
  if nat is not null and nat !~ '^[A-Z]{2}$' then
    raise exception 'Nationality must be a two-letter country code';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  update public.profiles set nationality = nat where id = target;
end;
$function$;

create or replace function public.set_member_tier(target uuid, new_tier member_tier)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.set_tier') then
    raise exception 'You don''t have permission to change tiers';
  end if;
  update public.profiles set tier = new_tier where id = target;
end;
$function$;

create or replace function public.set_member_type(target uuid, new_type membership_type)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('members.set_type') then
    raise exception 'You don''t have permission to change membership types';
  end if;
  if new_type is null then
    raise exception 'Membership type is required';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if (select is_super_admin from public.profiles where id = target) then
    raise exception 'A Super Admin has all elements, so their membership type isn''t set';
  end if;
  if target = auth.uid() then
    raise exception 'Another admin must change your own membership type';
  end if;
  update public.profiles set membership_type = new_type where id = target;
  perform public._pt_credit_type(target);
end;
$function$;

create or replace function public.set_membership_points(target_type membership_type, new_points bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_perm('settings.membership_points') then
    raise exception 'You don''t have permission to change membership points';
  end if;
  if target_type is null or new_points is null then
    raise exception 'Type and points are required';
  end if;
  update public.membership_types
  set points = new_points, updated_at = now(),
      updated_by_email = (select email from public.profiles where id = auth.uid())
  where type = target_type and points is distinct from new_points;
end;
$function$;

create or replace function public.points_admin_audit()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  issued bigint;
  by_sa bigint;
  by_each jsonb;
  balances bigint;
  stocks bigint;
  held bigint;
  bad jsonb;
begin
  if not public.has_perm('points.audit') then
    return public._pt_err('not_admin', 'You don''t have permission to run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  select coalesce(sum(l.amount), 0) into by_sa from public.point_ledger l
  join public.profiles p on p.id = l.actor_id and p.is_super_admin
  where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  -- Who created how much (each Super Admin, and points made with no one logged in).
  select coalesce(jsonb_agg(jsonb_build_object('who', x.who, 'amount', x.amt) order by x.amt desc), '[]'::jsonb)
  into by_each
  from (select case when l.actor_id is null then 'Set up in Supabase' else public._pt_label(l.actor_id) end as who,
               sum(l.amount) as amt
        from public.point_ledger l
        where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue')
        group by 1) x;
  select coalesce(sum(balance), 0), coalesce(sum(stock), 0) into balances, stocks from public.point_accounts;
  select coalesce(sum(amount), 0) into held from public.point_codes where kind = 'gift' and status = 'open';
  select coalesce(jsonb_agg(jsonb_build_object('member', public._pt_label(x.member_id),
                                               'balance', x.balance, 'history', x.hist,
                                               'stock', x.stock, 'stock_history', x.shist)), '[]'::jsonb)
  into bad
  from (select a.member_id, a.balance, a.stock,
               coalesce(sum(l.amount) filter (where l.account = 'points'), 0) as hist,
               coalesce(sum(l.amount) filter (where l.account = 'stock'), 0) as shist
        from public.point_accounts a
        left join public.point_ledger l on l.member_id = a.member_id
        group by a.member_id, a.balance, a.stock
        having a.balance <> coalesce(sum(l.amount) filter (where l.account = 'points'), 0)
            or a.stock <> coalesce(sum(l.amount) filter (where l.account = 'stock'), 0)) x;
  return jsonb_build_object(
    'ok', true,
    'balanced', issued = balances + stocks + held and jsonb_array_length(bad) = 0,
    'issued', issued, 'created_by_super_admin', by_sa, 'created_by', by_each,
    'balances', balances, 'stock', stocks, 'held_in_codes', held,
    'mismatched_members', bad,
    'checked_at', now());
end;
$function$;

create or replace function public.points_create_stock_request(amount bigint, note text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  if not public.has_perm('points.request_stock') then
    return public._pt_err('not_admin', 'You don''t have permission to ask for top-up stock.');
  end if;
  if public.is_super_admin() then
    return public._pt_err('super_admin', 'The Super Admin doesn''t need stock.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'stock_request',
           jsonb_build_object('amount', amount, 'note', note));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if amount is null or amount < 1 or amount > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.request_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, expires_at)
    values (public._pt_hash(tok), 'stock_request', me, amount, nullif(trim(note), ''), exp)
    returning id into cid;
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp);
  end if;
  perform public._pt_sweep_own(me);
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$function$;

create or replace function public.points_preview(code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  res jsonb;
  cid uuid;
  c public.point_codes;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  if cid is null then
    return public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  end if;
  select * into c from public.point_codes where id = cid;
  if c.creator_id = me then
    return public._pt_err('own_code', 'This is your own code. Show it to the other member.');
  end if;
  if c.status = 'used' then
    return public._pt_err('used', 'This code has already been used.');
  elsif c.status = 'cancelled' then
    return public._pt_err('cancelled', 'This code was cancelled.');
  elsif c.status = 'expired' or c.expires_at <= now() then
    return public._pt_err('expired', 'This code has expired.');
  end if;
  if c.kind = 'stock_request' and not public.is_super_admin() then
    return public._pt_err('super_admin_only', 'Only the Super Admin can give top-up stock.');
  end if;
  if c.kind = 'gift' and c.for_member_no is not null
     and c.for_member_no <> (select member_no from public.profiles where id = me) then
    return public._pt_err('not_for_you', 'This code is for another member.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'action', case c.kind when 'request' then 'pay' when 'gift' then 'collect' else 'give_stock' end,
    'amount', c.amount,
    'note', c.note,
    'other', public._pt_label(c.creator_id),
    'expires_at', c.expires_at,
    'needs_pin', c.kind <> 'gift',
    -- Admins may pay a Receive code from their top-up stock instead (the SA creates the points).
    'can_top_up', c.kind = 'request' and (public.is_super_admin() or public.has_perm('points.topup')),
    'stock', (select stock from public.point_accounts where member_id = me),
    'is_super_admin', public.is_super_admin(),
    'can_send', public.has_perm('points.send')
  );
end;
$function$;

create or replace function public.points_topup_pay(code text, pin text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  cid uuid;
  c public.point_codes;
  bal bigint;
  left_stock bigint;
begin
  if not (sa or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to top up.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'topup', jsonb_build_object('code', cid));
  if res is not null then return res; end if;

  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    -- Lock order: the code, then both accounts in id order (as in points_pay).
    select * into c from public.point_codes where id = cid for update;
    if c.kind not in ('request', 'stock_request') then
      res := public._pt_err('wrong_kind', 'This is a Send code. Use Collect instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t top up yourself.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    elsif c.kind = 'stock_request' and not sa then
      res := public._pt_err('super_admin_only', 'Only the Super Admin can give top-up stock.');
    else
      perform 1 from public.point_accounts where member_id in (me, c.creator_id)
      order by member_id for update;
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      elsif c.kind = 'stock_request' and not public._pt_stock_holder_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t hold top-up stock.');
      elsif c.kind = 'request' and not public._pt_member_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t receive points right now.');
      elsif c.kind = 'request' and not sa
            and (select stock from public.point_accounts where member_id = me) < c.amount then
        res := public._pt_err('not_enough_stock',
                 'Your top-up stock is ' || (select stock from public.point_accounts where member_id = me)
                 || ' points. Ask the Super Admin for more.');
      else
        if c.kind = 'stock_request' then
          bal := public._pt_post_stock(c.creator_id, c.amount, 'stock_issue', me, c.id, c.note);
        elsif sa then
          bal := public._pt_post(c.creator_id, c.amount, 'admin_issue', me, c.id, c.note);
        else
          left_stock := public._pt_post_stock(me, -c.amount, 'topup_out', c.creator_id, c.id, c.note);
          bal := public._pt_post(c.creator_id, c.amount, 'topup_in', me, c.id, c.note);
        end if;
        update public.point_codes
        set status = 'used', used_by = me, used_by_label = public._pt_label(me),
            used_at = now(), closed_at = now()
        where id = c.id;
        res := jsonb_build_object('ok', true, 'amount', c.amount,
                                  'other', public._pt_label(c.creator_id),
                                  'created', sa,
                                  'stock', (select stock from public.point_accounts where member_id = me));
      end if;
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$function$;

create or replace function public.points_admin_adjust(target uuid, amount bigint, reason text, pin text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  bal bigint;
  my_stock bigint;
  given bigint;
begin
  if not (sa or public.has_perm('points.topup') or public.has_perm('points.take_back')) then
    return public._pt_err('not_admin', 'You don''t have permission to add or remove points.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  res := public._pt_idem_begin(me, idem_key, 'admin_adjust',
           jsonb_build_object('target', target, 'amount', amount, 'reason', reason));
  if res is not null then return res; end if;

  if target is null or not exists (select 1 from public.point_accounts where member_id = target) then
    res := public._pt_err('not_found', 'Member not found.');
  elsif target = me then
    res := public._pt_err('self', 'Another admin must change your own points.');
  elsif amount is null or amount = 0 or abs(amount) > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount other than 0.');
  elsif amount > 0 and not sa and not public.has_perm('points.topup') then
    res := public._pt_err('not_admin', 'You don''t have permission to top up.');
  elsif amount < 0 and not sa and not public.has_perm('points.take_back') then
    res := public._pt_err('not_admin', 'You don''t have permission to take points back.');
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    perform 1 from public.point_accounts where member_id in (me, target) order by member_id for update;
    pin_err := public._pt_check_pin(me, pin);
    select balance into bal from public.point_accounts where member_id = target;
    select stock into my_stock from public.point_accounts where member_id = me;
    select coalesce(sum(l.amount), 0) into given from public.point_ledger l
    where l.member_id = target and l.account = 'points' and l.counterparty_id = me
      and l.kind in ('topup_in', 'topup_reverse');
    if pin_err is not null then
      res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
    elsif amount < 0 and bal < -amount then
      res := public._pt_err('not_enough', 'This member only has ' || bal || ' points.');
    elsif amount < 0 and not sa and given < -amount then
      -- An admin can only take back what they themselves topped up to this member,
      -- so removing points can't be used to fill their stock from other members.
      res := public._pt_err('not_yours', 'You can take back at most the ' || given
               || ' points you topped up to this member. The Super Admin can remove more.');
    elsif amount > 0 and not sa and my_stock < amount then
      res := public._pt_err('not_enough_stock',
               'Your top-up stock is ' || my_stock || ' points. Ask the Super Admin for more.');
    elsif sa then
      bal := public._pt_post(target, amount,
               case when amount > 0 then 'admin_issue' else 'admin_remove' end,
               null, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'created', amount > 0);
    elsif amount > 0 then
      my_stock := public._pt_post_stock(me, -amount, 'topup_out', target, null, trim(reason));
      bal := public._pt_post(target, amount, 'topup_in', me, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    else
      bal := public._pt_post(target, amount, 'topup_reverse', me, null, trim(reason));
      my_stock := public._pt_post_stock(me, -amount, 'topup_return', target, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$function$;

create or replace function public.points_admin_set_settings(changes jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  k text;
  allowed text[] := array['transfers_enabled', 'max_per_transfer', 'daily_send_limit', 'request_minutes',
                          'gift_minutes', 'max_open_codes', 'actions_per_minute', 'pin_max_tries',
                          'pin_lock_minutes'];
begin
  if not (public.has_perm('points.limits') or public.has_perm('points.pause')) then
    return public._pt_err('not_admin', 'You don''t have permission to change point settings.');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'object' then
    return public._pt_err('bad_settings', 'No settings given.');
  end if;
  if not public.has_perm('points.limits') and changes <> '{"transfers_enabled": false}'::jsonb then
    return public._pt_err('super_admin_only',
             'You can switch transfers off. Changing points limits needs that permission.');
  end if;
  for k in select jsonb_object_keys(changes) loop
    if not k = any (allowed) then
      return public._pt_err('bad_settings', 'Unknown setting: ' || k);
    end if;
  end loop;
  begin
    update public.point_settings set
      transfers_enabled  = coalesce((changes ->> 'transfers_enabled')::boolean, transfers_enabled),
      max_per_transfer   = coalesce((changes ->> 'max_per_transfer')::bigint, max_per_transfer),
      daily_send_limit   = coalesce((changes ->> 'daily_send_limit')::bigint, daily_send_limit),
      request_minutes    = coalesce((changes ->> 'request_minutes')::integer, request_minutes),
      gift_minutes       = coalesce((changes ->> 'gift_minutes')::integer, gift_minutes),
      max_open_codes     = coalesce((changes ->> 'max_open_codes')::integer, max_open_codes),
      actions_per_minute = coalesce((changes ->> 'actions_per_minute')::integer, actions_per_minute),
      pin_max_tries      = coalesce((changes ->> 'pin_max_tries')::integer, pin_max_tries),
      pin_lock_minutes   = coalesce((changes ->> 'pin_lock_minutes')::integer, pin_lock_minutes),
      updated_at = now(),
      updated_by_email = (select email from public.profiles where id = me);
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    return public._pt_err('bad_settings', 'A setting is outside its allowed range.');
  end;
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (me, (select email from public.profiles where id = me), 'settings', changes::text);
  return jsonb_build_object('ok', true);
end;
$function$;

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
    'can_use', public._pt_member_ok(me),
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

create or replace function public.points_create_gift(amount bigint, note text, for_member_no bigint, pin text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  pin_err text;
  bal bigint;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  if not public.has_perm('points.send') then
    return public._pt_err('not_admin', 'You don''t have permission to send points.');
  end if;
  res := public._pt_idem_begin(me, idem_key, 'gift',
           jsonb_build_object('amount', amount, 'note', note, 'for', for_member_no));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  -- Lock my balance first, then check it.
  select balance into bal from public.point_accounts where member_id = me for update;
  pin_err := public._pt_check_pin(me, pin);
  if pin_err is not null then
    res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
  elsif amount is null or amount < 1 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif amount > s.max_per_transfer then
    res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif for_member_no is not null and not exists (
          select 1 from public.profiles where member_no = for_member_no and status = 'approved') then
    res := public._pt_err('no_such_member', 'No approved member has that Earth Card ID No.');
  elsif for_member_no is not null and for_member_no = (select member_no from public.profiles where id = me) then
    res := public._pt_err('self', 'You can''t send points to yourself.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  elsif public._pt_sent_24h(me) + amount > s.daily_send_limit then
    res := public._pt_err('daily_limit', 'This would go over your 24-hour limit of ' || s.daily_send_limit || ' points.');
  elsif bal < amount then
    res := public._pt_err('not_enough', 'You don''t have enough points.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.gift_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, for_member_no, expires_at)
    values (public._pt_hash(tok), 'gift', me, amount, nullif(trim(note), ''), for_member_no, exp)
    returning id into cid;
    bal := public._pt_post(me, -amount, 'gift_hold', null, cid, 'Points held in a Send code');
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp, 'balance', bal);
  end if;
  perform public._pt_sweep_own(me);
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$function$;

create or replace function public.points_pay(code text, pin text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  pin_err text;
  cid uuid;
  c public.point_codes;
  bal bigint;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  if not public.has_perm('points.send') then
    return public._pt_err('not_admin', 'You don''t have permission to send points.');
  end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'pay', jsonb_build_object('code', cid));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    -- Lock order: the code, then both balances in id order.
    select * into c from public.point_codes where id = cid for update;
    if c.kind <> 'request' then
      res := public._pt_err('wrong_kind', 'This is a Send code. Use Collect instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t pay your own code.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    else
      perform 1 from public.point_accounts where member_id in (me, c.creator_id)
      order by member_id for update;
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      elsif not public._pt_member_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t receive points right now.');
      elsif c.amount > s.max_per_transfer then
        res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
      elsif public._pt_sent_24h(me) + c.amount > s.daily_send_limit then
        res := public._pt_err('daily_limit', 'This would go over your 24-hour limit of ' || s.daily_send_limit || ' points.');
      elsif (select balance from public.point_accounts where member_id = me) < c.amount then
        res := public._pt_err('not_enough', 'You don''t have enough points.');
      else
        bal := public._pt_post(me, -c.amount, 'transfer_out', c.creator_id, c.id, c.note);
        perform public._pt_post(c.creator_id, c.amount, 'transfer_in', me, c.id, c.note);
        update public.point_codes
        set status = 'used', used_by = me, used_by_label = public._pt_label(me),
            used_at = now(), closed_at = now()
        where id = c.id;
        res := jsonb_build_object('ok', true, 'amount', c.amount, 'balance', bal,
                                  'other', public._pt_label(c.creator_id));
      end if;
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$function$;

create or replace function public._pt_credit_type(member uuid)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  p public.profiles;
  worth bigint;
  done bigint;
  due bigint;
  st bigint;
  note text;
begin
  select * into p from public.profiles where id = member;
  -- A Super Admin (or the Developer) has no element: they create any element's points, so none
  -- are added to their own balance (the owner's choice, Dec 19 2026).
  if not found or p.status <> 'approved' or p.is_super_admin then
    return 0;
  end if;
  select points into worth from public.membership_types where type = p.membership_type;
  perform 1 from public.point_accounts where member_id in (member, me) order by member_id for update;
  select type_credited into done from public.point_accounts where member_id = member;
  if worth is null or done is null then
    return 0;
  end if;
  due := greatest(0, worth - done);
  if due = 0 then
    return 0;
  end if;
  note := 'Membership: ' || public._type_label(p.membership_type);
  if me is null or public.is_super_admin() then
    perform public._pt_post(member, due, 'type_issue', null, null, note);
  elsif public.is_admin() then
    select stock into st from public.point_accounts where member_id = me;
    if coalesce(st, 0) < due then
      raise exception '% membership adds % points to this member''s balance, from your top-up stock. You hold % points. Ask the Super Admin for more, or ask the Super Admin to make this change.',
        public._type_label(p.membership_type), due, coalesce(st, 0);
    end if;
    perform public._pt_post_stock(me, -due, 'topup_out', member, null, note);
    perform public._pt_post(member, due, 'type_in', me, null, note);
  else
    raise exception 'Only admins can change membership types';
  end if;
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts set type_credited = done + due where member_id = member;
  perform set_config('anchorclub.pt_post', '', true);
  return due;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Every check uses a permission (row rules)
-- ---------------------------------------------------------------------------
drop policy if exists "read own profile or admin" on public.profiles;
create policy "read own profile or admin" on public.profiles
  for select to authenticated using (id = auth.uid() or public.has_perm('clients.view'));

drop policy if exists "admins read change log" on public.member_changes;
create policy "admins read change log" on public.member_changes
  for select to authenticated using (public.has_perm('changelog.view'));

drop policy if exists "admins post news" on public.news_posts;
create policy "admins post news" on public.news_posts
  for insert to authenticated with check (public.has_perm('news.post'));
drop policy if exists "admins edit news" on public.news_posts;
create policy "admins edit news" on public.news_posts
  for update to authenticated using (public.has_perm('news.edit')) with check (public.has_perm('news.edit'));
drop policy if exists "admins delete news" on public.news_posts;
create policy "admins delete news" on public.news_posts
  for delete to authenticated using (public.has_perm('news.edit'));

drop policy if exists "read own points or admin" on public.point_accounts;
create policy "read own points or admin" on public.point_accounts
  for select to authenticated using (member_id = auth.uid() or public.has_perm('points.view_all'));
drop policy if exists "read own history or admin" on public.point_ledger;
create policy "read own history or admin" on public.point_ledger
  for select to authenticated using (member_id = auth.uid() or public.has_perm('points.view_all'));
drop policy if exists "read own codes or admin" on public.point_codes;
create policy "read own codes or admin" on public.point_codes
  for select to authenticated using (creator_id = auth.uid() or public.has_perm('points.view_all'));
drop policy if exists "admins read points log" on public.point_admin_log;
create policy "admins read points log" on public.point_admin_log
  for select to authenticated using (public.has_perm('points.audit'));

drop policy if exists "admins manage promos" on public.promo_codes;
create policy "admins manage promos" on public.promo_codes
  for all to authenticated using (public.has_perm('promos.manage')) with check (public.has_perm('promos.manage'));
drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated using (public.has_perm('promos.manage') or (is_active and min_tier <= public.my_tier()));
drop policy if exists "read own redemptions or admin" on public.promo_redemptions;
create policy "read own redemptions or admin" on public.promo_redemptions
  for select to authenticated using (user_id = auth.uid() or public.has_perm('promos.manage'));

drop policy if exists "admins update settings" on public.site_settings;
create policy "admins update settings" on public.site_settings
  for update to authenticated using (public.has_perm('settings.whatsapp')) with check (public.has_perm('settings.whatsapp'));

-- ---------------------------------------------------------------------------
-- 7. Access
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  -- Internal: no one calls these from the site.
  foreach f in array array[
    'public._role_of(uuid)', 'public._perm_lock(text, text)', 'public._perm_lock_reason(text, text)',
    'public._has_perm_as(uuid, text)', 'public._perm_columns_for(text)', 'public._perm_cannot_edit(text, text, text)',
    'public._perm_cell(text, text, text, boolean)', 'public._type_label(public.membership_type)',
    'public._pt_credit_type(uuid)', 'public.member_has_perm(uuid, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  -- Signed-in only.
  foreach f in array array[
    'public.my_role()', 'public.is_developer()', 'public.has_perm(text)', 'public.my_permissions()',
    'public.permissions_grid()', 'public.permissions_save(jsonb, text)', 'public.permissions_reset(text)',
    'public.admin_confirm_email(uuid)', 'public.admin_email_status()', 'public.points_admin_accounts()',
    'public.points_admin_audit()', 'public.points_admin_cancel_code(uuid)', 'public.points_admin_clear_pin(uuid)',
    'public.points_admin_freeze(uuid, boolean, text)', 'public.points_admin_sweep()',
    'public.points_create_stock_request(bigint, text, uuid)', 'public.points_preview(text)',
    'public.points_topup_pay(text, text, uuid)', 'public.points_admin_adjust(uuid, bigint, text, text, uuid)',
    'public.points_admin_set_settings(jsonb)', 'public.points_my()',
    'public.points_create_gift(bigint, text, bigint, text, uuid)', 'public.points_pay(text, text, uuid)',
    'public.set_member_admin(uuid, boolean)', 'public.set_member_nationality(uuid, text)',
    'public.set_member_status(uuid, public.member_status)', 'public.set_member_tier(uuid, public.member_tier)',
    'public.set_member_type(uuid, public.membership_type)',
    'public.set_membership_points(public.membership_type, bigint)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
grant execute on function public.member_has_perm(uuid, text) to service_role;

-- Supabase gives new tables to the API roles by default; these are read and changed only as above.
revoke all on public.role_permissions from anon, authenticated;
revoke all on public.permission_keys from anon, authenticated;
grant select on public.permission_keys to authenticated;
revoke all on public.permission_changes from anon, authenticated;
grant select on public.permission_changes to authenticated;

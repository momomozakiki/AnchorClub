-- =====================================================================
-- AnchorClub — Supabase schema
-- For a NEW, EMPTY project: paste this whole file into Supabase -> SQL Editor -> Run, once.
-- (A second run stops at the first functions with "column tier does not exist" and changes nothing.)
-- It holds every database step up to 016. Steps for a new project: docs/singapore-move.md
--
-- Security model: the browser talks to the database directly with the
-- public "anon" key, so EVERY rule lives here, enforced by Postgres
-- Row Level Security (RLS). Hiding a button in the UI is not security;
-- these policies are.
-- =====================================================================

-- Tiers. Postgres compares enum values in declaration order, so
-- 'basic' < 'silver' < 'gold' and "min_tier <= my tier" just works.
do $$ begin
  create type public.member_tier as enum ('basic', 'silver', 'gold');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.discount_type as enum ('percentage', 'fixed');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------

-- One row per registered client. Login/passwords are handled by
-- Supabase Auth (auth.users, bcrypt-hashed); this table holds the profile.
create table if not exists public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  email         text not null unique,
  name          text not null check (char_length(name) between 2 and 100),
  phone         text not null check (phone ~ '^\+?[0-9 ()-]{7,20}$'),
  tier          public.member_tier not null default 'basic',
  is_admin      boolean not null default false,
  consent_at    timestamptz not null,           -- GDPR: evidence of consent
  registered_at timestamptz not null default now()
);

create table if not exists public.promo_codes (
  id             uuid primary key default gen_random_uuid(),
  code           text not null unique check (code ~ '^[A-Z0-9_-]{3,30}$'),
  description    text not null,
  discount_type  public.discount_type not null,
  discount_value numeric(10,2) not null check (discount_value > 0),
  min_tier       public.member_tier not null default 'basic',
  is_active      boolean not null default true,
  created_at     timestamptz not null default now(),
  check (discount_type <> 'percentage' or discount_value <= 100)
);

create table if not exists public.promo_redemptions (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  promo_id    uuid not null references public.promo_codes (id) on delete cascade,
  redeemed_at timestamptz not null default now(),
  unique (user_id, promo_id)   -- business rule: one redemption per client per promo
);

-- ---------------------------------------------------------------------
-- Helper functions (security definer so policies can read profiles
-- without recursing into profiles' own RLS)
-- ---------------------------------------------------------------------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.my_tier() returns public.member_tier
language sql stable security definer set search_path = public as $$
  select tier from public.profiles where id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- Registration: when Supabase Auth creates a user, create the profile
-- from the signup metadata. Refuses the signup if consent is missing.
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce((new.raw_user_meta_data ->> 'consent')::boolean, false) is not true then
    raise exception 'Consent to the privacy notice is required';
  end if;
  insert into public.profiles (id, email, name, phone, consent_at)
  values (
    new.id,
    new.email,
    trim(new.raw_user_meta_data ->> 'name'),
    trim(new.raw_user_meta_data ->> 'phone'),
    now()
  );
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Admin-only: change a client's tier.
create or replace function public.set_member_tier(target uuid, new_tier public.member_tier)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change tiers';
  end if;
  update public.profiles set tier = new_tier where id = target;
end;
$$;

-- Admin-only: give or remove admin access (see migrations/002_admin_switch.sql).
create or replace function public.set_member_admin(target uuid, make_admin boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change admin access';
  end if;
  if make_admin is null then
    raise exception 'make_admin must be true or false';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if not make_admin then
    if target = auth.uid() then
      raise exception 'You cannot remove your own admin access';
    end if;
    -- Lock the admin rows so two admins removing each other at the same time
    -- cannot leave the club with no admin.
    perform 1 from public.profiles where is_admin for update;
    if (select count(*) from public.profiles where is_admin and id <> target) < 1 then
      raise exception 'At least one admin is required';
    end if;
  end if;
  update public.profiles set is_admin = make_admin where id = target;
end;
$$;

revoke execute on function public.set_member_admin(uuid, boolean) from public, anon;
grant execute on function public.set_member_admin(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.profiles          enable row level security;
alter table public.promo_codes       enable row level security;
alter table public.promo_redemptions enable row level security;

-- Clients may only edit their own name/phone — never tier or is_admin.
revoke update on public.profiles from anon, authenticated;
grant update (name, phone) on public.profiles to authenticated;
revoke execute on function public.set_member_tier(uuid, public.member_tier) from public, anon;
grant execute on function public.set_member_tier(uuid, public.member_tier) to authenticated;

-- profiles
drop policy if exists "read own profile or admin" on public.profiles;
create policy "read own profile or admin" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());

drop policy if exists "update own profile" on public.profiles;
create policy "update own profile" on public.profiles
  for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- promo_codes: clients see only active promos at or below their tier
drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated
  using (public.is_admin() or (is_active and min_tier <= public.my_tier()));

drop policy if exists "admins manage promos" on public.promo_codes;
create policy "admins manage promos" on public.promo_codes
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- promo_redemptions
drop policy if exists "read own redemptions or admin" on public.promo_redemptions;
create policy "read own redemptions or admin" on public.promo_redemptions
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists "redeem eligible promo" on public.promo_redemptions;
create policy "redeem eligible promo" on public.promo_redemptions
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.promo_codes p
      where p.id = promo_id and p.is_active and p.min_tier <= public.my_tier()
    )
  );

-- ---------------------------------------------------------------------
-- Site settings (see migrations/003_site_settings.sql)
-- ---------------------------------------------------------------------
create table if not exists public.site_settings (
  id              boolean primary key default true check (id),   -- forces a single row
  whatsapp_number text not null check (whatsapp_number ~ '^[1-9][0-9]{7,14}$'),
  updated_at      timestamptz not null default now()
);

insert into public.site_settings (id, whatsapp_number) values (true, '6582792132')
on conflict (id) do nothing;

alter table public.site_settings enable row level security;

drop policy if exists "anyone can read settings" on public.site_settings;
create policy "anyone can read settings" on public.site_settings
  for select to anon, authenticated using (true);

drop policy if exists "admins update settings" on public.site_settings;
create policy "admins update settings" on public.site_settings
  for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Read + update only; nobody may add or delete the settings row via the API.
revoke all on public.site_settings from anon, authenticated;
grant select on public.site_settings to anon, authenticated;
grant update (whatsapp_number, updated_at) on public.site_settings to authenticated;

-- ---------------------------------------------------------------------
-- Admins confirm member emails (see migrations/004_confirm_email.sql)
-- ---------------------------------------------------------------------
create or replace function public.admin_email_status()
returns table (member_id uuid, email_confirmed boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see email status';
  end if;
  return query
    select p.id, (u.email_confirmed_at is not null)
    from public.profiles p
    join auth.users u on u.id = p.id;
end;
$$;

create or replace function public.admin_confirm_email(target uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can confirm emails';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  -- confirmed_at is worked out by Supabase from email_confirmed_at; only set this one.
  update auth.users set email_confirmed_at = now()
  where id = target and email_confirmed_at is null;
end;
$$;

revoke execute on function public.admin_email_status() from public, anon;
grant execute on function public.admin_email_status() to authenticated;
revoke execute on function public.admin_confirm_email(uuid) from public, anon;
grant execute on function public.admin_confirm_email(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Admin approval + change log (see migrations/005_approval_and_change_log.sql).
-- Replaces is_admin(), my_tier() and set_member_admin() defined above.
-- ---------------------------------------------------------------------

do $$ begin
  create type public.member_status as enum ('pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

-- Add the column once: existing rows get 'approved', new sign-ups get 'pending'.
do $$ begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'profiles' and column_name = 'status') then
    alter table public.profiles add column status public.member_status not null default 'approved';
    alter table public.profiles alter column status set default 'pending';
  end if;
end $$;

-- Admin rights and tier only count for approved members.
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin and status = 'approved' from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.my_tier() returns public.member_tier
language sql stable security definer set search_path = public as $$
  select tier from public.profiles where id = auth.uid() and status = 'approved';
$$;

-- Admin-only: approve, reject or set a member back to waiting.
create or replace function public.set_member_status(target uuid, new_status public.member_status)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can approve members';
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
  update public.profiles set status = new_status where id = target;
  if new_status = 'approved' then
    -- Approval is the gate, so let them log in even if "Confirm email" is on.
    update auth.users set email_confirmed_at = now()
    where id = target and email_confirmed_at is null;
  end if;
end;
$$;

revoke execute on function public.set_member_status(uuid, public.member_status) from public, anon;
grant execute on function public.set_member_status(uuid, public.member_status) to authenticated;

-- Admin switch: only approved members can be made admin.
create or replace function public.set_member_admin(target uuid, make_admin boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change admin access';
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
    -- Lock the admin rows so two admins removing each other at the same time
    -- cannot leave the club with no admin.
    perform 1 from public.profiles where is_admin for update;
    if (select count(*) from public.profiles where is_admin and status = 'approved' and id <> target) < 1 then
      raise exception 'At least one admin is required';
    end if;
  end if;
  update public.profiles set is_admin = make_admin where id = target;
end;
$$;

revoke execute on function public.set_member_admin(uuid, boolean) from public, anon;
grant execute on function public.set_member_admin(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- Change log
-- ---------------------------------------------------------------------
create table if not exists public.member_changes (
  id               bigint generated always as identity primary key,
  changed_at       timestamptz not null default now(),
  changed_by       uuid,            -- null: at sign-up, or in the Supabase dashboard / SQL Editor
  changed_by_email text,
  member_id        uuid,            -- no foreign key, so entries stay if a member is deleted
  member_email     text not null,
  field            text not null check (field in ('joined', 'status', 'admin', 'tier')),
  old_value        text,
  new_value        text
);

create index if not exists member_changes_changed_at on public.member_changes (changed_at desc);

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
  if new.tier is distinct from old.tier then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'tier', old.tier::text, new.tier::text);
  end if;
  return new;
end;
$$;

drop trigger if exists log_member_change on public.profiles;
create trigger log_member_change
  after insert or update of status, is_admin, tier on public.profiles
  for each row execute function public.log_member_change();

alter table public.member_changes enable row level security;

drop policy if exists "admins read change log" on public.member_changes;
create policy "admins read change log" on public.member_changes
  for select to authenticated using (public.is_admin());

-- Read only through the website: entries are written by the trigger alone.
revoke all on public.member_changes from anon, authenticated;
grant select on public.member_changes to authenticated;

-- ---------------------------------------------------------------------
-- Sample promos (only inserted once)
-- ---------------------------------------------------------------------
insert into public.promo_codes (code, description, discount_type, discount_value, min_tier) values
  ('WELCOME10', 'Welcome gift for every member', 'percentage', 10, 'basic'),
  ('SILVER5',   '$5 off any order over $30',      'fixed',       5, 'silver'),
  ('GOLD25',    'Gold-only: 25% off everything',  'percentage', 25, 'gold')
on conflict (code) do nothing;

-- ---------------------------------------------------------------------
-- Admin password reset (same as migrations/006_password_reset.sql).
-- Needs the admin-reset-password Edge Function too: see README.
-- ---------------------------------------------------------------------

alter table public.profiles
  add column if not exists must_change_password boolean not null default false;

-- Allow 'password' entries in the change log ('type' too, so re-running this file after the
-- Earth Card section below keeps working).
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type'));

-- Called by the site right after a member replaces their temporary password.
create or replace function public.finish_password_change()
returns void language plpgsql security definer set search_path = public as $$
declare
  m public.profiles;
begin
  update public.profiles set must_change_password = false
  where id = auth.uid() and must_change_password
  returning * into m;
  if found then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, new_value)
    values (m.id, m.email, m.id, m.email, 'password', 'changed');
  end if;
end;
$$;

revoke execute on function public.finish_password_change() from public, anon;
grant execute on function public.finish_password_change() to authenticated;

-- ---------------------------------------------------------------------
-- Reset password also logs the member out everywhere
-- (same as migrations/007_reset_logs_out.sql).
-- ---------------------------------------------------------------------
create or replace function public.end_member_sessions(target uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- Removing a session also removes its refresh tokens (they belong to the session).
  delete from auth.sessions where user_id = target;
  -- Older refresh tokens may have no session; remove those too.
  delete from auth.refresh_tokens where user_id = target::text;
end;
$$;

revoke execute on function public.end_member_sessions(uuid) from public, anon, authenticated;
grant execute on function public.end_member_sessions(uuid) to service_role;

-- =====================================================================
-- Earth Card ID No. and membership types
-- (same as migrations/008_earth_card_and_membership.sql).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Earth Card ID No.
-- ---------------------------------------------------------------------
create sequence if not exists public.earth_card_no_seq
  as bigint minvalue 1 maxvalue 99999999 no cycle;

-- Only the database itself hands out numbers: no access to the sequence through the website.
revoke all on sequence public.earth_card_no_seq from public, anon, authenticated;

alter table public.profiles add column if not exists member_no bigint;

-- Number the members who don't have one yet, in the order they joined.
-- On a re-run every member already has one, so this changes nothing.
do $$
declare r record;
begin
  for r in select id from public.profiles where member_no is null order by registered_at, id loop
    update public.profiles set member_no = nextval('public.earth_card_no_seq') where id = r.id;
  end loop;
end $$;

-- If a number was ever set above the sequence, carry on after it, so none is given twice.
-- The sequence only ever moves forward.
do $$
declare
  top bigint := (select max(member_no) from public.profiles);
  used bigint := (select case when is_called then last_value else 0 end from public.earth_card_no_seq);
begin
  if top is not null and top > used then
    perform setval('public.earth_card_no_seq', top, true);
  end if;
end $$;

-- No column default: the guard trigger below gives the number (a default would use up a second number each time).
alter table public.profiles alter column member_no drop default;
alter table public.profiles alter column member_no set not null;

do $$ begin
  alter table public.profiles add constraint profiles_member_no_key unique (member_no);
exception when duplicate_object or duplicate_table then null; end $$;

do $$ begin
  alter table public.profiles add constraint profiles_member_no_range check (member_no between 1 and 99999999);
exception when duplicate_object then null; end $$;

-- The server sets the number at sign-up and nothing can change it afterwards.
create or replace function public.guard_member_no() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.member_no := nextval('public.earth_card_no_seq');
  elsif new.member_no is distinct from old.member_no then
    raise exception 'The Earth Card ID No. cannot be changed';
  end if;
  return new;
end;
$$;

drop trigger if exists guard_member_no on public.profiles;
create trigger guard_member_no
  before insert or update of member_no on public.profiles
  for each row execute function public.guard_member_no();

-- ---------------------------------------------------------------------
-- 2. Membership type
-- ---------------------------------------------------------------------
do $$ begin
  create type public.membership_type as enum ('fire', 'wind', 'wood', 'water', 'earth');
exception when duplicate_object then null; end $$;

alter table public.profiles
  add column if not exists membership_type public.membership_type not null default 'fire';

-- Members still may only update their own name and phone (see "grant update (name, phone)" in schema.sql).

create or replace function public.set_member_type(target uuid, new_type public.membership_type)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change membership types';
  end if;
  if new_type is null then
    raise exception 'Membership type is required';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  update public.profiles set membership_type = new_type where id = target;
end;
$$;

revoke execute on function public.set_member_type(uuid, public.membership_type) from public, anon;
grant execute on function public.set_member_type(uuid, public.membership_type) to authenticated;

-- Change log: add 'type' entries.
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type'));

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
  if new.tier is distinct from old.tier then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'tier', old.tier::text, new.tier::text);
  end if;
  if new.membership_type is distinct from old.membership_type then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'type', old.membership_type::text, new.membership_type::text);
  end if;
  return new;
end;
$$;

drop trigger if exists log_member_change on public.profiles;
create trigger log_member_change
  after insert or update of status, is_admin, tier, membership_type on public.profiles
  for each row execute function public.log_member_change();

-- ---------------------------------------------------------------------
-- 3. Membership points per type (admins set them on the Settings page)
-- ---------------------------------------------------------------------
create table if not exists public.membership_types (
  type             public.membership_type primary key,
  points           bigint not null check (points between 0 and 999999999999),
  updated_at       timestamptz not null default now(),
  updated_by_email text            -- null: the starting amount, or changed in the Supabase dashboard
);

insert into public.membership_types (type, points) values
  ('fire',   1000000),
  ('wind',   3000000),
  ('wood',   7000000),
  ('water', 10000000),
  ('earth', 12000000)
on conflict (type) do nothing;

alter table public.membership_types enable row level security;

drop policy if exists "members read membership points" on public.membership_types;
create policy "members read membership points" on public.membership_types
  for select to authenticated using (true);

-- Read only through the website; admins change points with set_membership_points() below.
revoke all on public.membership_types from anon, authenticated;
grant select on public.membership_types to authenticated;

create or replace function public.set_membership_points(target_type public.membership_type, new_points bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change membership points';
  end if;
  if target_type is null or new_points is null then
    raise exception 'Type and points are required';
  end if;
  update public.membership_types
  set points = new_points, updated_at = now(),
      updated_by_email = (select email from public.profiles where id = auth.uid())
  where type = target_type and points is distinct from new_points;
end;
$$;

revoke execute on function public.set_membership_points(public.membership_type, bigint) from public, anon;
grant execute on function public.set_membership_points(public.membership_type, bigint) to authenticated;

-- =====================================================================
-- Points balances and QR point transfers (see migrations/009_points_transfers.sql
-- for the full notes). Needs pgcrypto in the "extensions" schema (on by default in Supabase).
-- =====================================================================
-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------
create table if not exists public.point_settings (
  id                 boolean primary key default true check (id),   -- a single row
  transfers_enabled  boolean not null default true,
  max_per_transfer   bigint  not null default 5000000  check (max_per_transfer between 1 and 999999999999),
  daily_send_limit   bigint  not null default 10000000 check (daily_send_limit between 1 and 999999999999),
  request_minutes    integer not null default 10  check (request_minutes between 1 and 1440),
  gift_minutes       integer not null default 30  check (gift_minutes between 1 and 1440),
  max_open_codes     integer not null default 5   check (max_open_codes between 1 and 50),
  actions_per_minute integer not null default 20  check (actions_per_minute between 1 and 600),
  pin_max_tries      integer not null default 5   check (pin_max_tries between 3 and 20),
  pin_lock_minutes   integer not null default 15  check (pin_lock_minutes between 1 and 1440),
  updated_at         timestamptz not null default now(),
  updated_by_email   text
);

insert into public.point_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.point_accounts (
  member_id     uuid primary key references public.profiles (id) on delete cascade,
  balance       bigint not null default 0 check (balance between 0 and 999999999999999),
  frozen        boolean not null default false,
  frozen_reason text,
  updated_at    timestamptz not null default now()
);

create table if not exists public.point_ledger (
  id                 bigint generated always as identity primary key,
  created_at         timestamptz not null default now(),
  member_id          uuid not null,     -- no foreign key: history stays if a member is deleted
  amount             bigint not null check (amount <> 0),
  balance_after      bigint not null check (balance_after >= 0),
  kind               text not null check (kind in (
                       'admin_issue', 'admin_remove',
                       'transfer_out', 'transfer_in',
                       'gift_hold', 'gift_claim', 'gift_refund')),
  counterparty_id    uuid,
  counterparty_label text,
  code_id            uuid,
  actor_id           uuid,
  actor_email        text,
  note               text check (note is null or char_length(note) <= 200)
);

create index if not exists point_ledger_member on public.point_ledger (member_id, created_at desc);
create index if not exists point_ledger_created on public.point_ledger (created_at desc);

create table if not exists public.point_codes (
  id            uuid primary key default gen_random_uuid(),
  token_hash    bytea not null unique,
  kind          text not null check (kind in ('request', 'gift')),
  creator_id    uuid not null references public.profiles (id) on delete cascade,
  amount        bigint not null check (amount > 0),
  note          text check (note is null or char_length(note) <= 50),
  for_member_no bigint check (for_member_no is null or for_member_no between 1 and 99999999),
  status        text not null default 'open' check (status in ('open', 'used', 'cancelled', 'expired')),
  created_at    timestamptz not null default now(),
  expires_at    timestamptz not null,
  used_by       uuid,
  used_by_label text,
  used_at       timestamptz,
  closed_at     timestamptz
);

create index if not exists point_codes_creator on public.point_codes (creator_id, status);
create index if not exists point_codes_open_expiry on public.point_codes (expires_at) where status = 'open';

create table if not exists public.point_pins (
  member_id    uuid primary key references public.profiles (id) on delete cascade,
  pin_hash     text,                        -- bcrypt; null until the member sets a PIN
  failed_tries integer not null default 0,
  locked_until timestamptz,
  updated_at   timestamptz not null default now()
);

create table if not exists public.point_ops (           -- one-time keys for repeated taps
  actor_id   uuid not null,
  idem_key   uuid not null,
  action     text not null,
  request    jsonb not null,
  result     jsonb,
  created_at timestamptz not null default now(),
  primary key (actor_id, idem_key)
);

create table if not exists public.point_rate (
  member_id    uuid primary key,
  window_start timestamptz not null,
  hits         integer not null
);

create table if not exists public.point_admin_log (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  admin_id    uuid,
  admin_email text,
  member_id   uuid,
  action      text not null,
  detail      text
);

-- ---------------------------------------------------------------------
-- Guards
-- ---------------------------------------------------------------------
-- History can never be edited or deleted.
create or replace function public._pt_ledger_append_only() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'Points history cannot be changed or deleted';
end;
$$;

drop trigger if exists point_ledger_no_update on public.point_ledger;
create trigger point_ledger_no_update
  before update or delete on public.point_ledger
  for each row execute function public._pt_ledger_append_only();

drop trigger if exists point_ledger_no_truncate on public.point_ledger;
create trigger point_ledger_no_truncate
  before truncate on public.point_ledger
  for each statement execute function public._pt_ledger_append_only();

-- A balance only changes inside _pt_post(), which also writes the history line.
create or replace function public._pt_guard_balance() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    if new.balance <> 0 then
      raise exception 'A new points account starts at 0';
    end if;
    return new;
  end if;
  if new.balance is distinct from old.balance
     and coalesce(current_setting('anchorclub.pt_post', true), '') <> '1' then
    raise exception 'Points balances can only change through the points functions';
  end if;
  if new.member_id is distinct from old.member_id then
    raise exception 'A points account cannot move to another member';
  end if;
  return new;
end;
$$;

drop trigger if exists point_accounts_guard on public.point_accounts;
create trigger point_accounts_guard
  before insert or update on public.point_accounts
  for each row execute function public._pt_guard_balance();

-- A member with points, or with points held in an open Send code, can't be deleted.
create or replace function public._pt_guard_delete() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if old.balance <> 0 then
    raise exception 'This member still has % points. An admin must remove them first.', old.balance;
  end if;
  if exists (select 1 from public.point_codes
             where creator_id = old.member_id and kind = 'gift' and status = 'open') then
    raise exception 'This member has an open Send code holding points. Cancel it first.';
  end if;
  return old;
end;
$$;

drop trigger if exists point_accounts_no_delete_with_points on public.point_accounts;
create trigger point_accounts_no_delete_with_points
  before delete on public.point_accounts
  for each row execute function public._pt_guard_delete();

-- Every member gets an account; new members get one when they sign up.
insert into public.point_accounts (member_id)
select id from public.profiles
on conflict (member_id) do nothing;

create or replace function public._pt_new_account() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.point_accounts (member_id) values (new.id) on conflict (member_id) do nothing;
  return new;
end;
$$;

drop trigger if exists point_new_account on public.profiles;
create trigger point_new_account
  after insert on public.profiles
  for each row execute function public._pt_new_account();

-- ---------------------------------------------------------------------
-- Internal helpers (not callable from the website)
-- ---------------------------------------------------------------------
create or replace function public._pt_err(code text, msg text) returns jsonb
language sql immutable as $$
  select jsonb_build_object('ok', false, 'error', code, 'message', msg);
$$;

create or replace function public._pt_label(member uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select p.name || ' (Earth Card ID No. ' || lpad(p.member_no::text, 8, '0') || ')'
  from public.profiles p where p.id = member;
$$;

-- Approved and not frozen.
create or replace function public._pt_member_ok(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.status = 'approved' and not a.frozen
                   from public.profiles p join public.point_accounts a on a.member_id = p.id
                   where p.id = member), false);
$$;

create or replace function public._pt_hash(token text) returns bytea
language sql immutable set search_path = public, pg_temp as $$
  select extensions.digest(convert_to(token, 'UTF8'), 'sha256');
$$;

create or replace function public._pt_new_token() returns text
language sql volatile set search_path = public, pg_temp as $$
  -- 24 random bytes -> exactly 32 URL-safe characters.
  select translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/', '-_');
$$;

-- Counts one action for the rate limit. Returns false when over the limit.
create or replace function public._pt_rate_hit(actor uuid) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  lim integer := (select actions_per_minute from public.point_settings);
  r public.point_rate;
begin
  insert into public.point_rate as pr (member_id, window_start, hits)
  values (actor, now(), 1)
  on conflict (member_id) do update
    set hits = case when pr.window_start < now() - interval '1 minute' then 1 else pr.hits + 1 end,
        window_start = case when pr.window_start < now() - interval '1 minute' then now() else pr.window_start end
  returning * into r;
  return r.hits <= lim;
end;
$$;

-- Checks a PIN. Returns null when right, otherwise an error code. Wrong
-- tries are saved, so the caller must RETURN (not raise) after a failure.
create or replace function public._pt_check_pin(actor uuid, pin text) returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.point_settings;
  p public.point_pins;
begin
  select * into s from public.point_settings;
  select * into p from public.point_pins where member_id = actor for update;
  if not found or p.pin_hash is null then
    return 'pin_not_set';
  end if;
  if p.locked_until is not null and p.locked_until > now() then
    return 'pin_locked';
  end if;
  if pin is not null and pin ~ '^[0-9]{6}$' and extensions.crypt(pin, p.pin_hash) = p.pin_hash then
    update public.point_pins set failed_tries = 0, locked_until = null where member_id = actor;
    return null;
  end if;
  if p.failed_tries + 1 >= s.pin_max_tries then
    update public.point_pins
    set failed_tries = 0, locked_until = now() + make_interval(mins => s.pin_lock_minutes)
    where member_id = actor;
    return 'pin_locked';
  end if;
  update public.point_pins set failed_tries = failed_tries + 1 where member_id = actor;
  return 'wrong_pin';
end;
$$;

create or replace function public._pt_pin_message(code text) returns text
language sql immutable as $$
  select case code
    when 'pin_not_set' then 'Set your points PIN first.'
    when 'pin_locked'  then 'Too many wrong PINs. Points are locked for a while; try again later.'
    else 'Wrong PIN.'
  end;
$$;

-- Moves points on one account and writes the history line.
-- The caller must already hold the lock on that account row.
create or replace function public._pt_post(
  member uuid, amt bigint, kind text, counterparty uuid, code uuid, note text
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  nb bigint;
begin
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts
  set balance = balance + amt, updated_at = now()
  where member_id = member
  returning balance into nb;
  perform set_config('anchorclub.pt_post', '', true);
  if nb is null then
    raise exception 'Points account not found';
  end if;
  insert into public.point_ledger
    (member_id, amount, balance_after, kind, counterparty_id, counterparty_label, code_id,
     actor_id, actor_email, note)
  values
    (member, amt, nb, kind, counterparty,
     case when counterparty is null then null else public._pt_label(counterparty) end,
     code, auth.uid(), (select email from public.profiles where id = auth.uid()), note);
  return nb;
end;
$$;

-- Expires the caller's own open codes that are past their time, refunding
-- Send codes. Skips codes another step is using, so it never waits on them.
-- Call it only after taking any other locks (or with none).
create or replace function public._pt_sweep_own(actor uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c record;
begin
  for c in
    select id, kind, amount from public.point_codes
    where creator_id = actor and status = 'open' and expires_at <= now()
    order by created_at
    for update skip locked
  loop
    update public.point_codes set status = 'expired', closed_at = now() where id = c.id;
    if c.kind = 'gift' then
      perform 1 from public.point_accounts where member_id = actor for update;
      perform public._pt_post(actor, c.amount, 'gift_refund', null, c.id, 'Send code expired');
    end if;
  end loop;
end;
$$;

-- One-time keys. Returns the earlier result for a repeated key, or null to go ahead.
create or replace function public._pt_idem_begin(actor uuid, key uuid, act text, req jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  op public.point_ops;
begin
  if key is null then
    return public._pt_err('key_required', 'Missing request key.');
  end if;
  insert into public.point_ops (actor_id, idem_key, action, request)
  values (actor, key, act, req)
  on conflict (actor_id, idem_key) do nothing;
  if found then
    return null;
  end if;
  select * into op from public.point_ops where actor_id = actor and idem_key = key;
  if op.action <> act or op.request <> req then
    return public._pt_err('key_reused', 'This request key was already used for something else.');
  end if;
  return coalesce(op.result, public._pt_err('in_progress', 'This request is still running.'));
end;
$$;

create or replace function public._pt_idem_end(actor uuid, key uuid, res jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.point_ops set result = res where actor_id = actor and idem_key = key;
  return res;
end;
$$;

-- Common checks for a member starting a points action.
create or replace function public._pt_actor_check(actor uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if actor is null then
    return public._pt_err('not_signed_in', 'Please log in.');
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

-- Points the member sent in the last 24 hours (transfers paid + Send codes not given back).
create or replace function public._pt_sent_24h(actor uuid) returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select -sum(amount) from public.point_ledger
                   where member_id = actor and kind = 'transfer_out'
                     and created_at > now() - interval '24 hours'), 0)
       + coalesce((select sum(amount) from public.point_codes
                   where creator_id = actor and kind = 'gift' and status in ('open', 'used')
                     and created_at > now() - interval '24 hours'), 0);
$$;

-- Turns a code into its row, locked. Accepts the raw code or the whole QR text.
create or replace function public._pt_find_code(token text) returns uuid
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  t text := coalesce(token, '');
begin
  if t like 'ACPT1.%' then
    t := substr(t, 7);
  end if;
  if t !~ '^[A-Za-z0-9_-]{32}$' then
    return null;
  end if;
  return (select id from public.point_codes where token_hash = public._pt_hash(t));
end;
$$;

-- ---------------------------------------------------------------------
-- Member functions (called by the app)
-- ---------------------------------------------------------------------

-- My balance and status. Also gives back my expired Send codes.
create or replace function public.points_my() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
    'frozen', coalesce(a.frozen, false),
    'can_use', public._pt_member_ok(me),
    'member_no', (select member_no from public.profiles where id = me),
    'name', (select name from public.profiles where id = me),
    'is_admin', public.is_admin(),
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
$$;

-- Set or change the points PIN. Needs the member's login password.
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

-- "Receive": make a one-time code asking for an amount.
create or replace function public.points_create_request(amount bigint, note text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'request',
           jsonb_build_object('amount', amount, 'note', note));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if amount is null or amount < 1 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif amount > s.max_per_transfer then
    res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.request_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, expires_at)
    values (public._pt_hash(tok), 'request', me, amount, nullif(trim(note), ''), exp)
    returning id into cid;
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp);
  end if;
  perform public._pt_sweep_own(me);
  -- Never keep the code itself in the saved result.
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$$;

-- "Send": lock points into a one-time code for another member to collect.
create or replace function public.points_create_gift(
  amount bigint, note text, for_member_no bigint, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
$$;

-- What a scanned code is, before the member confirms. Changes nothing.
create or replace function public.points_preview(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
  if c.kind = 'gift' and c.for_member_no is not null
     and c.for_member_no <> (select member_no from public.profiles where id = me) then
    return public._pt_err('not_for_you', 'This code is for another member.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'action', case c.kind when 'request' then 'pay' else 'collect' end,
    'amount', c.amount,
    'note', c.note,
    'other', public._pt_label(c.creator_id),
    'expires_at', c.expires_at,
    'needs_pin', c.kind = 'request'
  );
end;
$$;

-- Pay a "Receive" code.
create or replace function public.points_pay(code text, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
$$;

-- Collect a "Send" code.
create or replace function public.points_claim(code text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  cid uuid;
  c public.point_codes;
  bal bigint;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'claim', jsonb_build_object('code', cid));
  if res is not null then return res; end if;

  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    select * into c from public.point_codes where id = cid for update;
    if c.kind <> 'gift' then
      res := public._pt_err('wrong_kind', 'This is a Receive code. Use Pay instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t collect your own code. Cancel it to get the points back.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    elsif c.for_member_no is not null
          and c.for_member_no <> (select member_no from public.profiles where id = me) then
      res := public._pt_err('not_for_you', 'This code is for another member.');
    elsif not public._pt_member_ok(c.creator_id) then
      res := public._pt_err('sender_blocked', 'This code can''t be collected right now.');
    else
      perform 1 from public.point_accounts where member_id = me for update;
      bal := public._pt_post(me, c.amount, 'gift_claim', c.creator_id, c.id, c.note);
      update public.point_codes
      set status = 'used', used_by = me, used_by_label = public._pt_label(me),
          used_at = now(), closed_at = now()
      where id = c.id;
      res := jsonb_build_object('ok', true, 'amount', c.amount, 'balance', bal,
                                'other', public._pt_label(c.creator_id));
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- Cancel one of my open codes. A Send code gives the points back.
-- Allowed even when transfers are switched off or the member is frozen.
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

-- ---------------------------------------------------------------------
-- Admin functions
-- ---------------------------------------------------------------------

-- Add (positive) or remove (negative) points, with a reason.
create or replace function public.points_admin_adjust(target uuid, amount bigint, reason text, idem_key uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  bal bigint;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can add or remove points.');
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
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    select balance into bal from public.point_accounts where member_id = target for update;
    if amount < 0 and bal < -amount then
      res := public._pt_err('not_enough', 'This member only has ' || bal || ' points.');
    else
      bal := public._pt_post(target, amount,
               case when amount > 0 then 'admin_issue' else 'admin_remove' end,
               null, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

create or replace function public.points_admin_freeze(target uuid, do_freeze boolean, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can freeze points.');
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
$$;

create or replace function public.points_admin_clear_pin(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can clear a PIN.');
  end if;
  delete from public.point_pins where member_id = target;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action)
  values (me, (select email from public.profiles where id = me), target, 'clear_pin');
  return jsonb_build_object('ok', true);
end;
$$;

-- Change limits. Pass only the settings to change, e.g. {"max_per_transfer": 1000000}.
create or replace function public.points_admin_set_settings(changes jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  k text;
  allowed text[] := array['transfers_enabled', 'max_per_transfer', 'daily_send_limit', 'request_minutes',
                          'gift_minutes', 'max_open_codes', 'actions_per_minute', 'pin_max_tries',
                          'pin_lock_minutes'];
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can change point settings.');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'object' then
    return public._pt_err('bad_settings', 'No settings given.');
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
$$;

-- Cancel any member's open code (for example before deleting a member).
create or replace function public.points_admin_cancel_code(code_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.point_codes;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can cancel other members'' codes.');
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
$$;

-- Expire every member's past-due codes and give Send points back.
-- One code at a time, skipping any in use, so it never waits on a transfer.
create or replace function public.points_admin_sweep() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  n integer := 0;
  c record;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run this.');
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
$$;

-- Balance check: each balance equals its history, and points added minus
-- removed equal all balances plus points held in open Send codes.
create or replace function public.points_admin_audit() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  issued bigint;
  balances bigint;
  held bigint;
  bad jsonb;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove');
  select coalesce(sum(balance), 0) into balances from public.point_accounts;
  select coalesce(sum(amount), 0) into held from public.point_codes where kind = 'gift' and status = 'open';
  select coalesce(jsonb_agg(jsonb_build_object('member', public._pt_label(x.member_id),
                                               'balance', x.balance, 'history', x.hist)), '[]'::jsonb)
  into bad
  from (select a.member_id, a.balance, coalesce(sum(l.amount), 0) as hist
        from public.point_accounts a
        left join public.point_ledger l on l.member_id = a.member_id
        group by a.member_id, a.balance
        having a.balance <> coalesce(sum(l.amount), 0)) x;
  return jsonb_build_object(
    'ok', true,
    'balanced', issued = balances + held and jsonb_array_length(bad) = 0,
    'issued', issued, 'balances', balances, 'held_in_codes', held,
    'mismatched_members', bad,
    'checked_at', now());
end;
$$;

-- Members' balances for the admin list. (013 adds columns; dropping first keeps this file safe to re-run.)
drop function if exists public.points_admin_accounts();
create or replace function public.points_admin_accounts()
returns table (member_id uuid, name text, email text, member_no bigint, status text,
               balance bigint, frozen boolean, pin_set boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see all balances';
  end if;
  return query
    select p.id, p.name, p.email, p.member_no, p.status::text, a.balance, a.frozen,
           exists (select 1 from public.point_pins pp where pp.member_id = p.id and pp.pin_hash is not null)
    from public.profiles p
    join public.point_accounts a on a.member_id = p.id
    order by p.member_no;
end;
$$;

-- ---------------------------------------------------------------------
-- Access: read-only tables, functions only for signed-in members
-- ---------------------------------------------------------------------
alter table public.point_settings  enable row level security;
alter table public.point_accounts  enable row level security;
alter table public.point_ledger    enable row level security;
alter table public.point_codes     enable row level security;
alter table public.point_pins      enable row level security;
alter table public.point_ops       enable row level security;
alter table public.point_rate      enable row level security;
alter table public.point_admin_log enable row level security;

revoke all on public.point_settings, public.point_accounts, public.point_ledger, public.point_codes,
              public.point_pins, public.point_ops, public.point_rate, public.point_admin_log
  from anon, authenticated;

grant select on public.point_settings to authenticated;
grant select on public.point_accounts to authenticated;
grant select on public.point_ledger to authenticated;
grant select (id, kind, creator_id, amount, note, for_member_no, status, created_at, expires_at,
              used_by_label, used_at, closed_at)
  on public.point_codes to authenticated;
grant select on public.point_admin_log to authenticated;

drop policy if exists "read point settings" on public.point_settings;
create policy "read point settings" on public.point_settings
  for select to authenticated using (true);

drop policy if exists "read own points or admin" on public.point_accounts;
create policy "read own points or admin" on public.point_accounts
  for select to authenticated using (member_id = auth.uid() or public.is_admin());

drop policy if exists "read own history or admin" on public.point_ledger;
create policy "read own history or admin" on public.point_ledger
  for select to authenticated using (member_id = auth.uid() or public.is_admin());

drop policy if exists "read own codes or admin" on public.point_codes;
create policy "read own codes or admin" on public.point_codes
  for select to authenticated using (creator_id = auth.uid() or public.is_admin());

drop policy if exists "admins read points log" on public.point_admin_log;
create policy "admins read points log" on public.point_admin_log
  for select to authenticated using (public.is_admin());
-- point_pins, point_ops and point_rate: no policies, so nobody reads them through the website.

-- Internal helpers: nobody calls them through the website.
do $$
declare f text;
begin
  foreach f in array array[
    'public._pt_ledger_append_only()', 'public._pt_guard_balance()', 'public._pt_guard_delete()',
    'public._pt_new_account()', 'public._pt_err(text, text)', 'public._pt_label(uuid)',
    'public._pt_member_ok(uuid)', 'public._pt_hash(text)', 'public._pt_new_token()',
    'public._pt_rate_hit(uuid)', 'public._pt_check_pin(uuid, text)', 'public._pt_pin_message(text)',
    'public._pt_post(uuid, bigint, text, uuid, uuid, text)', 'public._pt_sweep_own(uuid)',
    'public._pt_idem_begin(uuid, uuid, text, jsonb)', 'public._pt_idem_end(uuid, uuid, jsonb)',
    'public._pt_actor_check(uuid)', 'public._pt_sent_24h(uuid)', 'public._pt_find_code(text)']
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;

  foreach f in array array[
    'public.points_my()', 'public.points_set_pin(text, text)',
    'public.points_create_request(bigint, text, uuid)',
    'public.points_create_gift(bigint, text, bigint, text, uuid)',
    'public.points_preview(text)', 'public.points_pay(text, text, uuid)',
    'public.points_claim(text, uuid)', 'public.points_cancel(uuid)',
    'public.points_admin_adjust(uuid, bigint, text, uuid)',
    'public.points_admin_freeze(uuid, boolean, text)', 'public.points_admin_clear_pin(uuid)',
    'public.points_admin_set_settings(jsonb)', 'public.points_admin_cancel_code(uuid)',
    'public.points_admin_sweep()', 'public.points_admin_audit()', 'public.points_admin_accounts()']
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- =====================================================================
-- News & Affairs 多管闲事: admins post, approved members read
-- (same as migrations/010_news.sql).
-- =====================================================================

create table if not exists public.news_posts (
  id              uuid primary key default gen_random_uuid(),
  title           text not null check (char_length(btrim(title)) between 1 and 120),
  body            text not null check (char_length(btrim(body)) between 1 and 5000),
  pinned          boolean not null default false,
  created_at      timestamptz not null default now(),
  created_by      uuid references public.profiles (id) on delete set null,
  created_by_name text,
  updated_at      timestamptz,
  updated_by_name text
);

create index if not exists news_posts_order on public.news_posts (pinned desc, created_at desc);

-- True for a logged-in member whose membership is approved.
create or replace function public.is_approved_member() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select status = 'approved' from public.profiles where id = auth.uid()), false);
$$;

revoke execute on function public.is_approved_member() from public, anon;
grant execute on function public.is_approved_member() to authenticated;

-- The database fills in who posted or edited, and when.
create or replace function public.stamp_news_post() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  who_name text := (select name from public.profiles where id = auth.uid());
begin
  new.title := btrim(new.title);
  new.body := btrim(new.body);
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.created_by := auth.uid();
    new.created_by_name := who_name;
    new.updated_at := null;
    new.updated_by_name := null;
  else
    new.id := old.id;
    new.created_at := old.created_at;
    -- Kept as it was, except that removing the poster's account clears it (on delete set null).
    if new.created_by is not null then new.created_by := old.created_by; end if;
    new.created_by_name := old.created_by_name;
    if (new.title, new.body) is distinct from (old.title, old.body) then
      new.updated_at := now();
      new.updated_by_name := who_name;
    else
      new.updated_at := old.updated_at;
      new.updated_by_name := old.updated_by_name;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists stamp_news_post on public.news_posts;
create trigger stamp_news_post
  before insert or update on public.news_posts
  for each row execute function public.stamp_news_post();

alter table public.news_posts enable row level security;

drop policy if exists "members read news" on public.news_posts;
create policy "members read news" on public.news_posts
  for select to authenticated using (public.is_approved_member());

drop policy if exists "admins post news" on public.news_posts;
create policy "admins post news" on public.news_posts
  for insert to authenticated with check (public.is_admin());

drop policy if exists "admins edit news" on public.news_posts;
create policy "admins edit news" on public.news_posts
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admins delete news" on public.news_posts;
create policy "admins delete news" on public.news_posts
  for delete to authenticated using (public.is_admin());

-- Visitors get nothing. Logged-in users may only touch title, body and pinned;
-- the rules above decide who may do what.
revoke all on public.news_posts from anon, authenticated;
grant select, delete on public.news_posts to authenticated;
grant insert (title, body, pinned) on public.news_posts to authenticated;
grant update (title, body, pinned) on public.news_posts to authenticated;

-- ---------------------------------------------------------------------
-- AFTER you register your own account on the site, approve yourself and make yourself admin:
--   update public.profiles set status = 'approved', is_admin = true where email = 'you@example.com';
--   update auth.users set email_confirmed_at = now() where email = 'you@example.com' and email_confirmed_at is null;
-- ---------------------------------------------------------------------

-- =====================================================================
-- Security hardening (same as migrations/011_security_hardening.sql).
-- =====================================================================
-- ---------------------------------------------------------------------
-- 1. Trigger functions are not API calls.
-- Postgres checks EXECUTE only when a trigger is created, not when it fires,
-- so the triggers keep working.
-- ---------------------------------------------------------------------
revoke execute on function public.handle_new_user()   from public, anon, authenticated;
revoke execute on function public.log_member_change() from public, anon, authenticated;
revoke execute on function public.stamp_news_post()   from public, anon, authenticated;
revoke execute on function public.guard_member_no()   from public, anon, authenticated;

-- is_admin() and my_tier() are only used by members' row rules.
revoke execute on function public.is_admin() from public, anon;
revoke execute on function public.my_tier()  from public, anon;
grant  execute on function public.is_admin() to authenticated;
grant  execute on function public.my_tier()  to authenticated;

-- ---------------------------------------------------------------------
-- 2 + 3. Table rights: only what the website uses.
-- Visitors read site_settings (the WhatsApp number) and nothing else.
-- ---------------------------------------------------------------------
revoke all on public.profiles, public.promo_codes, public.promo_redemptions from anon;
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;

-- Profiles are made by the sign-up trigger, never by the website.
revoke insert, delete on public.profiles from authenticated;

-- A member redeems a promo by adding (user_id, promo_id); the time is set by
-- the database and nobody edits or deletes redemptions from the website.
revoke insert, update, delete on public.promo_redemptions from authenticated;
grant insert (user_id, promo_id) on public.promo_redemptions to authenticated;

-- ---------------------------------------------------------------------
-- 4. Fixed search_path (Supabase advisor "Function Search Path Mutable").
-- ---------------------------------------------------------------------
alter function public._pt_err(text, text)    set search_path = public, pg_temp;
alter function public._pt_pin_message(text)  set search_path = public, pg_temp;

-- ---------------------------------------------------------------------
-- 5. Names: no invisible or direction-changing characters, and no
-- "Earth Card" text, so a name can't pose as another member's ID No. on the
-- Pay / Collect screens ("Name (Earth Card ID No. 00000001)").
-- ---------------------------------------------------------------------
alter table public.profiles drop constraint if exists profiles_name_plain;
alter table public.profiles add constraint profiles_name_plain check (
  name !~ '[\u0001-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]'
  and name !~* 'earth\s*card'
);

-- ---------------------------------------------------------------------
-- 6. Second lock on profiles. Admin changes go through the security definer
-- functions (set_member_status, set_member_admin, ...), which run as the
-- table owner, and the Edge Function runs as service_role; both pass.
-- A request made straight from the website runs as "authenticated" or
-- "anon" and may only change name and phone.
-- ---------------------------------------------------------------------
create or replace function public.guard_profile_columns()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.tier, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.tier, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

drop trigger if exists guard_profile_columns on public.profiles;
create trigger guard_profile_columns
  before update on public.profiles
  for each row execute function public.guard_profile_columns();

-- ---------------------------------------------------------------------
-- 7. Finishing a password reset.
-- The admin-reset-password Edge Function records the temporary password's
-- hash here (never the password). finish_password_change() only turns off
-- "must change password" once the member's password is no longer that one.
-- ---------------------------------------------------------------------
create table if not exists public.password_resets (
  member_id  uuid primary key references public.profiles (id) on delete cascade,
  reset_hash text not null,
  created_at timestamptz not null default now()
);
alter table public.password_resets enable row level security;   -- no row rules: nobody reads it from the website
revoke all on public.password_resets from public, anon, authenticated;

create or replace function public.record_password_reset(target uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.password_resets (member_id, reset_hash)
  select u.id, u.encrypted_password from auth.users u
  where u.id = target and u.encrypted_password is not null
  on conflict (member_id) do update set reset_hash = excluded.reset_hash, created_at = now();
end;
$$;
revoke execute on function public.record_password_reset(uuid) from public, anon, authenticated;
grant  execute on function public.record_password_reset(uuid) to service_role;

create or replace function public.finish_password_change()
returns void language plpgsql security definer set search_path = public as $$
declare
  m public.profiles;
begin
  if exists (select 1 from public.password_resets r join auth.users u on u.id = r.member_id
             where r.member_id = auth.uid() and u.encrypted_password = r.reset_hash) then
    raise exception 'Please choose a new password first.';
  end if;
  delete from public.password_resets where member_id = auth.uid();
  update public.profiles set must_change_password = false
  where id = auth.uid() and must_change_password
  returning * into m;
  if found then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, new_value)
    values (m.id, m.email, m.id, m.email, 'password', 'changed');
  end if;
end;
$$;
revoke execute on function public.finish_password_change() from public, anon;
grant  execute on function public.finish_password_change() to authenticated;

-- =====================================================================
-- Members' nationality (same as migrations/012_nationality.sql).
-- =====================================================================
alter table public.profiles add column if not exists nationality text;

do $$ begin
  alter table public.profiles add constraint profiles_nationality_code check (nationality ~ '^[A-Z]{2}$');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
-- Sign-up: the same as before, plus nationality.
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  nat text := upper(trim(new.raw_user_meta_data ->> 'nationality'));
begin
  if coalesce((new.raw_user_meta_data ->> 'consent')::boolean, false) is not true then
    raise exception 'Consent to the privacy notice is required';
  end if;
  insert into public.profiles (id, email, name, phone, consent_at, nationality)
  values (
    new.id,
    new.email,
    trim(new.raw_user_meta_data ->> 'name'),
    trim(new.raw_user_meta_data ->> 'phone'),
    now(),
    case when nat ~ '^[A-Z]{2}$' then nat end
  );
  return new;
end;
$$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Admins set or clear a member's nationality.
-- ---------------------------------------------------------------------
create or replace function public.set_member_nationality(target uuid, new_nationality text)
returns void language plpgsql security definer set search_path = public as $$
declare
  nat text := nullif(upper(trim(new_nationality)), '');
begin
  if not public.is_admin() then
    raise exception 'Only admins can change nationality';
  end if;
  if nat is not null and nat !~ '^[A-Z]{2}$' then
    raise exception 'Nationality must be a two-letter country code';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  update public.profiles set nationality = nat where id = target;
end;
$$;

revoke execute on function public.set_member_nationality(uuid, text) from public, anon;
grant execute on function public.set_member_nationality(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- Change log: add 'nationality' entries.
-- ---------------------------------------------------------------------
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality'));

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
  if new.tier is distinct from old.tier then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'tier', old.tier::text, new.tier::text);
  end if;
  if new.membership_type is distinct from old.membership_type then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'type', old.membership_type::text, new.membership_type::text);
  end if;
  if new.nationality is distinct from old.nationality then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (who, who_email, new.id, new.email, 'nationality', old.nationality, new.nationality);
  end if;
  return new;
end;
$$;
revoke execute on function public.log_member_change() from public, anon, authenticated;

drop trigger if exists log_member_change on public.profiles;
create trigger log_member_change
  after insert or update of status, is_admin, tier, membership_type, nationality on public.profiles
  for each row execute function public.log_member_change();

-- ---------------------------------------------------------------------
-- Second lock (from 011): a request from the website may still only change
-- name and phone. Nationality is added to the protected list.
-- ---------------------------------------------------------------------
create or replace function public.guard_profile_columns()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.tier, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.tier, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- =====================================================================
-- Super Admin and top-ups (same as migrations/013_super_admin_topups.sql).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Super Admin flag
-- ---------------------------------------------------------------------
alter table public.profiles add column if not exists is_super_admin boolean not null default false;

alter table public.profiles drop constraint if exists profiles_super_admin_is_admin;
alter table public.profiles add constraint profiles_super_admin_is_admin
  check (not is_super_admin or is_admin);

create unique index if not exists profiles_one_super_admin on public.profiles ((true)) where is_super_admin;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_super_admin and is_admin and status = 'approved'
                   from public.profiles where id = auth.uid()), false);
$$;
revoke execute on function public.is_super_admin() from public, anon;
grant  execute on function public.is_super_admin() to authenticated;

-- Second lock (from 011, with 012's nationality): from the website a member may
-- still only change name and phone. is_super_admin is added to the list.
create or replace function public.guard_profile_columns()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.tier, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.tier, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- Only the database owner (SQL Editor) may set or clear Super Admin. This also
-- stops the Edge Function's service_role and any security definer function
-- that isn't owned by the database owner.
create or replace function public.guard_super_admin()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.is_super_admin and tg_op = 'INSERT' then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  if tg_op = 'UPDATE' and new.is_super_admin is distinct from old.is_super_admin
     and current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_super_admin() from public, anon, authenticated;

drop trigger if exists guard_super_admin on public.profiles;
create trigger guard_super_admin
  before insert or update on public.profiles
  for each row execute function public.guard_super_admin();

-- Change log: Super Admin on and off are recorded too.
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality', 'super_admin'));

create or replace function public.log_super_admin_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.is_super_admin is distinct from old.is_super_admin then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (auth.uid(), (select email from public.profiles where id = auth.uid()),
            new.id, new.email, 'super_admin', old.is_super_admin::text, new.is_super_admin::text);
  end if;
  return new;
end;
$$;
revoke execute on function public.log_super_admin_change() from public, anon, authenticated;

drop trigger if exists log_super_admin_change on public.profiles;
create trigger log_super_admin_change
  after update of is_super_admin on public.profiles
  for each row execute function public.log_super_admin_change();

-- Admins can't change the Super Admin's status.
create or replace function public.set_member_status(target uuid, new_status public.member_status)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can approve members';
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
$$;
revoke execute on function public.set_member_status(uuid, public.member_status) from public, anon;
grant execute on function public.set_member_status(uuid, public.member_status) to authenticated;

-- Admins can't remove the Super Admin's admin access, and an admin holding
-- top-up stock keeps admin access until the Super Admin takes the stock back.
create or replace function public.set_member_admin(target uuid, make_admin boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change admin access';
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
$$;
revoke execute on function public.set_member_admin(uuid, boolean) from public, anon;
grant execute on function public.set_member_admin(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 2. Top-up stock, new history kinds, new QR code kind
-- ---------------------------------------------------------------------
alter table public.point_accounts add column if not exists stock bigint not null default 0;
-- The most membership-type points ever added to this member's balance (section 8).
alter table public.point_accounts add column if not exists type_credited bigint not null default 0;
alter table public.point_accounts drop constraint if exists point_accounts_stock_range;
alter table public.point_accounts add constraint point_accounts_stock_range
  check (stock between 0 and 999999999999999);

-- Which balance a history line moved: the member's points or an admin's stock.
alter table public.point_ledger add column if not exists account text not null default 'points';
alter table public.point_ledger drop constraint if exists point_ledger_account_check;
alter table public.point_ledger add constraint point_ledger_account_check
  check (account in ('points', 'stock'));

alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check check (kind in (
  'admin_issue', 'admin_remove',               -- points created / deleted (the SA only, from 013)
  'transfer_out', 'transfer_in',
  'gift_hold', 'gift_claim', 'gift_refund',
  'stock_issue', 'stock_remove',               -- stock created / deleted by the SA
  'topup_out', 'topup_in',                     -- admin's stock -> member's points
  'topup_reverse', 'topup_return',             -- member's points -> back to that admin's stock
  'type_issue', 'type_in'));                   -- membership type points: created by the SA / from an admin's stock

alter table public.point_codes drop constraint if exists point_codes_kind_check;
alter table public.point_codes add constraint point_codes_kind_check
  check (kind in ('request', 'gift', 'stock_request'));

-- Stock, like the balance, only changes inside the posting functions.
create or replace function public._pt_guard_balance() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    if new.balance <> 0 or new.stock <> 0 or new.type_credited <> 0 then
      raise exception 'A new points account starts at 0';
    end if;
    return new;
  end if;
  if (new.balance is distinct from old.balance or new.stock is distinct from old.stock
      or new.type_credited is distinct from old.type_credited)
     and coalesce(current_setting('anchorclub.pt_post', true), '') <> '1' then
    raise exception 'Points balances can only change through the points functions';
  end if;
  if new.member_id is distinct from old.member_id then
    raise exception 'A points account cannot move to another member';
  end if;
  return new;
end;
$$;

create or replace function public._pt_guard_delete() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if old.balance <> 0 then
    raise exception 'This member still has % points. An admin must remove them first.', old.balance;
  end if;
  if old.stock <> 0 then
    raise exception 'This admin still holds % top-up stock. The Super Admin must take it back first.', old.stock;
  end if;
  if exists (select 1 from public.point_codes
             where creator_id = old.member_id and kind = 'gift' and status = 'open') then
    raise exception 'This member has an open Send code holding points. Cancel it first.';
  end if;
  return old;
end;
$$;

-- Moves an admin's stock and writes the history line (account 'stock').
-- The caller must already hold the lock on that account row.
create or replace function public._pt_post_stock(
  member uuid, amt bigint, kind text, counterparty uuid, code uuid, note text
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  nb bigint;
begin
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts
  set stock = stock + amt, updated_at = now()
  where member_id = member
  returning stock into nb;
  perform set_config('anchorclub.pt_post', '', true);
  if nb is null then
    raise exception 'Points account not found';
  end if;
  insert into public.point_ledger
    (member_id, account, amount, balance_after, kind, counterparty_id, counterparty_label, code_id,
     actor_id, actor_email, note)
  values
    (member, 'stock', amt, nb, kind, counterparty,
     case when counterparty is null then null else public._pt_label(counterparty) end,
     code, auth.uid(), (select email from public.profiles where id = auth.uid()), note);
  return nb;
end;
$$;

-- An approved admin who isn't the SA and whose points aren't frozen: who can hold stock.
create or replace function public._pt_stock_holder_ok(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.is_admin and not p.is_super_admin and p.status = 'approved' and not a.frozen
                   from public.profiles p join public.point_accounts a on a.member_id = p.id
                   where p.id = member), false);
$$;

-- ---------------------------------------------------------------------
-- 3. Top-ups by QR
-- ---------------------------------------------------------------------

-- An admin asks the SA for stock: a one-time code the SA scans.
create or replace function public.points_create_stock_request(amount bigint, note text, idem_key uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins hold top-up stock.');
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
$$;

-- What a scanned code is. Adds stock codes and tells admins they can top up.
create or replace function public.points_preview(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
    'can_top_up', c.kind = 'request' and public.is_admin(),
    'stock', (select stock from public.point_accounts where member_id = me),
    'is_super_admin', public.is_super_admin()
  );
end;
$$;

-- Top up by QR. A Receive code: an admin pays it from their stock, the SA
-- creates the points. A stock code: only the SA, creating stock for that admin.
create or replace function public.points_topup_pay(code text, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can top up.');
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
$$;

-- ---------------------------------------------------------------------
-- 4. Top-ups without meeting (admin screens). Same rules, PIN needed.
-- ---------------------------------------------------------------------

-- Replaces the 4-argument version from 009, which let any admin create points.
drop function if exists public.points_admin_adjust(uuid, bigint, text, uuid);

-- Positive: top up. Negative: remove. An admin tops up from their stock and
-- may take back only what they topped up to that member (it returns to their
-- stock); the SA creates and deletes points.
create or replace function public.points_admin_adjust(
  target uuid, amount bigint, reason text, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  bal bigint;
  my_stock bigint;
  given bigint;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can add or remove points.');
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
$$;

-- SA only: give stock to an admin (positive) or take it back (negative).
create or replace function public.points_sa_stock(
  target uuid, amount bigint, reason text, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  pin_err text;
  st bigint;
begin
  if not public.is_super_admin() then
    return public._pt_err('super_admin_only', 'Only the Super Admin can give or take back top-up stock.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  res := public._pt_idem_begin(me, idem_key, 'sa_stock',
           jsonb_build_object('target', target, 'amount', amount, 'reason', reason));
  if res is not null then return res; end if;

  if target is null or not exists (select 1 from public.point_accounts where member_id = target) then
    res := public._pt_err('not_found', 'Member not found.');
  elsif target = me then
    res := public._pt_err('self', 'The Super Admin doesn''t need stock.');
  elsif amount is null or amount = 0 or abs(amount) > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount other than 0.');
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    perform 1 from public.point_accounts where member_id in (me, target) order by member_id for update;
    pin_err := public._pt_check_pin(me, pin);
    select stock into st from public.point_accounts where member_id = target;
    if pin_err is not null then
      res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
    elsif amount > 0 and not public._pt_stock_holder_ok(target) then
      res := public._pt_err('not_admin_target', 'Only an approved admin whose points aren''t on hold can hold stock.');
    elsif amount < 0 and st < -amount then
      res := public._pt_err('not_enough_stock', 'This admin only holds ' || st || ' stock.');
    else
      st := public._pt_post_stock(target, amount,
              case when amount > 0 then 'stock_issue' else 'stock_remove' end,
              me, null, trim(reason));
      res := jsonb_build_object('ok', true, 'stock', st);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- ---------------------------------------------------------------------
-- 5. Settings: the SA only. Any admin may still switch transfers off.
-- ---------------------------------------------------------------------
create or replace function public.points_admin_set_settings(changes jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  k text;
  allowed text[] := array['transfers_enabled', 'max_per_transfer', 'daily_send_limit', 'request_minutes',
                          'gift_minutes', 'max_open_codes', 'actions_per_minute', 'pin_max_tries',
                          'pin_lock_minutes'];
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can change point settings.');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'object' then
    return public._pt_err('bad_settings', 'No settings given.');
  end if;
  if not public.is_super_admin() and changes <> '{"transfers_enabled": false}'::jsonb then
    return public._pt_err('super_admin_only',
             'Only the Super Admin can change point settings. Admins can switch transfers off.');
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
$$;

-- ---------------------------------------------------------------------
-- 6. Reading: my stock, everyone's stock, the bigger balance check
-- ---------------------------------------------------------------------
create or replace function public.points_my() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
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
$$;

-- The return columns change, so the old version is dropped first.
drop function if exists public.points_admin_accounts();
create function public.points_admin_accounts()
returns table (member_id uuid, name text, email text, member_no bigint, status text,
               balance bigint, frozen boolean, pin_set boolean,
               stock bigint, is_admin boolean, is_super_admin boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see all balances';
  end if;
  return query
    select p.id, p.name, p.email, p.member_no, p.status::text, a.balance, a.frozen,
           exists (select 1 from public.point_pins pp where pp.member_id = p.id and pp.pin_hash is not null),
           a.stock, p.is_admin, p.is_super_admin
    from public.profiles p
    join public.point_accounts a on a.member_id = p.id
    order by p.member_no;
end;
$$;

-- Balance check: each balance and each stock equals its own history, and the
-- points created (minus deleted) equal all balances + all stock + points held
-- in open Send codes.
create or replace function public.points_admin_audit() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  issued bigint;
  by_sa bigint;
  balances bigint;
  stocks bigint;
  held bigint;
  bad jsonb;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  select coalesce(sum(l.amount), 0) into by_sa from public.point_ledger l
  join public.profiles p on p.id = l.actor_id and p.is_super_admin
  where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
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
    'issued', issued, 'created_by_super_admin', by_sa,
    'balances', balances, 'stock', stocks, 'held_in_codes', held,
    'mismatched_members', bad,
    'checked_at', now());
end;
$$;

-- ---------------------------------------------------------------------
-- 8. One balance: membership type points go into the points balance
-- ---------------------------------------------------------------------

-- Adds what the member's current type is worth above what was ever added
-- before. The SA (or the SQL Editor, with nobody logged in) creates those
-- points; an admin gives them from their top-up stock, and the change is
-- refused when the stock is too small. Returns the points added.
create or replace function public._pt_credit_type(member uuid) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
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
  if not found or p.status <> 'approved' then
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
  note := 'Membership: ' || initcap(p.membership_type::text);
  if me is null or public.is_super_admin() then
    perform public._pt_post(member, due, 'type_issue', null, null, note);
  elsif public.is_admin() then
    select stock into st from public.point_accounts where member_id = me;
    if coalesce(st, 0) < due then
      raise exception '% membership adds % points to this member''s balance, from your top-up stock. You hold % points. Ask the Super Admin for more, or ask the Super Admin to make this change.',
        initcap(p.membership_type::text), due, coalesce(st, 0);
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
$$;

-- Changing a member's type adds its points (above what was added before).
-- Nobody changes their own type: it would move points to themselves.
create or replace function public.set_member_type(target uuid, new_type public.membership_type)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change membership types';
  end if;
  if new_type is null then
    raise exception 'Membership type is required';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if target = auth.uid() then
    raise exception 'Another admin must change your own membership type';
  end if;
  update public.profiles set membership_type = new_type where id = target;
  perform public._pt_credit_type(target);
end;
$$;
revoke execute on function public.set_member_type(uuid, public.membership_type) from public, anon;
grant execute on function public.set_member_type(uuid, public.membership_type) to authenticated;

-- What each type is worth decides how many points are added, so only the SA changes it.
create or replace function public.set_membership_points(target_type public.membership_type, new_points bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_super_admin() then
    raise exception 'Only the Super Admin can change membership points';
  end if;
  if target_type is null or new_points is null then
    raise exception 'Type and points are required';
  end if;
  update public.membership_types
  set points = new_points, updated_at = now(),
      updated_by_email = (select email from public.profiles where id = auth.uid())
  where type = target_type and points is distinct from new_points;
end;
$$;
revoke execute on function public.set_membership_points(public.membership_type, bigint) from public, anon;
grant execute on function public.set_membership_points(public.membership_type, bigint) to authenticated;

-- ---------------------------------------------------------------------
-- 7. Access
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public._pt_post_stock(uuid, bigint, text, uuid, uuid, text)', 'public._pt_stock_holder_ok(uuid)',
    'public._pt_credit_type(uuid)',
    'public._pt_guard_balance()', 'public._pt_guard_delete()']
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;

  foreach f in array array[
    'public.points_create_stock_request(bigint, text, uuid)', 'public.points_preview(text)',
    'public.points_topup_pay(text, text, uuid)',
    'public.points_admin_adjust(uuid, bigint, text, text, uuid)',
    'public.points_sa_stock(uuid, bigint, text, text, uuid)',
    'public.points_admin_set_settings(jsonb)', 'public.points_my()', 'public.points_admin_accounts()',
    'public.points_admin_audit()']
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;


-- ===========================================================================
-- Roles and permissions, a second Super Admin, Earth Card ID 0, the five elements
-- (same as migrations/014_roles_permissions.sql).
-- ===========================================================================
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


-- ===========================================================================
-- The element is the membership tier; promo codes by element; no points from elements
-- (same as migrations/015_elements_as_tier.sql).
-- ===========================================================================
-- 015: The element is the membership tier (the client's request, Dec 19 2026).
--
-- Run after 014. Safe to run more than once.
--
-- 1. An element adds no points. Approving a member or changing their element no longer puts points in
--    their balance; points come only from top-ups. The "points for each element" setting goes
--    (public.membership_types, set_membership_points).
-- 2. The Basic / Silver / Gold tier is removed (profiles.tier, set_member_tier, my_tier, the
--    member_tier type). Old tier lines stay in the member change log.
-- 3. Promo codes list the elements they are for (promo_codes.elements). A member sees and uses a code
--    when their element is on the list. A Super Admin has all elements, so they can use any code.
-- 4. Two permissions go with them: "Change a member's tier" and "Points for each membership type".
--
-- The three starter promo codes and their test uses are removed by the go-live step
-- supabase/go-live/3_remove_sample_promos.sql, not here.

-- ---------------------------------------------------------------------------
-- 1. No points from elements
-- ---------------------------------------------------------------------------
-- Kept as a function that adds nothing, so approval and element changes still call it safely.
create or replace function public._pt_credit_type(member uuid) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  return 0;
end;
$$;
revoke all on function public._pt_credit_type(uuid) from public, anon, authenticated;

drop function if exists public.set_membership_points(public.membership_type, bigint);
drop table if exists public.membership_types;

-- ---------------------------------------------------------------------------
-- 2. The element is the tier: the element as the signed-in member sees it
-- ---------------------------------------------------------------------------
create or replace function public.my_element() returns public.membership_type
language sql stable security definer set search_path = public as $$
  select membership_type from public.profiles where id = auth.uid() and status = 'approved';
$$;
revoke all on function public.my_element() from public, anon;
grant execute on function public.my_element() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Promo codes by element
-- ---------------------------------------------------------------------------
alter table public.promo_codes add column if not exists elements public.membership_type[] not null
  default array['gold', 'wood', 'water', 'fire', 'earth']::public.membership_type[];
do $$ begin
  alter table public.promo_codes add constraint promo_codes_elements_check
    check (cardinality(elements) between 1 and 5 and array_position(elements, null) is null);
exception when duplicate_object then null; end $$;

-- Who may see and use a code: managers see all; a member when their element is on it; a Super Admin
-- (all elements) any active code.
create or replace function public._promo_for_me(elements public.membership_type[]) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_super_admin() or coalesce(public.my_element() = any (elements), false);
$$;
revoke all on function public._promo_for_me(public.membership_type[]) from public, anon;
grant execute on function public._promo_for_me(public.membership_type[]) to authenticated;

drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated using (public.has_perm('promos.manage') or (is_active and public._promo_for_me(elements)));

drop policy if exists "redeem eligible promo" on public.promo_redemptions;
create policy "redeem eligible promo" on public.promo_redemptions
  for insert to authenticated with check (
    user_id = auth.uid() and public.has_perm('offers.use') and exists (
      select 1 from public.promo_codes p
      where p.id = promo_id and p.is_active and public._promo_for_me(p.elements)));

-- ---------------------------------------------------------------------------
-- 4. Remove the tier
-- ---------------------------------------------------------------------------
-- Members may still change only their own name and phone (as in 014, without tier).
create or replace function public.guard_profile_columns() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin, new.is_developer)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin, old.is_developer) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- The change log, without tier lines from now on (old ones stay).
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
  return new;
end;
$$;
revoke execute on function public.log_member_change() from public, anon, authenticated;
drop trigger if exists log_member_change on public.profiles;
create trigger log_member_change
  after insert or update of status, is_admin, membership_type, nationality on public.profiles
  for each row execute function public.log_member_change();

drop function if exists public.set_member_tier(uuid, public.member_tier);
drop function if exists public.my_tier();
alter table public.promo_codes drop column if exists min_tier;
alter table public.profiles drop column if exists tier;
-- The private copy made at the first go-live (backup_2026_12_19.profiles) keeps its tier column, as
-- plain text, so the type can go and the copy stays as it was.
do $$
declare r record;
begin
  for r in
    select n.nspname, c.relname, a.attname
    from pg_attribute a
    join pg_class c on c.oid = a.attrelid
    join pg_namespace n on n.oid = c.relnamespace
    where a.atttypid = to_regtype('public.member_tier') and a.attnum > 0 and not a.attisdropped
  loop
    execute format('alter table %I.%I alter column %I type text using %I::text',
                   r.nspname, r.relname, r.attname, r.attname);
  end loop;
end $$;
drop type if exists public.member_tier;

-- ---------------------------------------------------------------------------
-- 5. Permissions: two go, one is worded for elements
-- ---------------------------------------------------------------------------
delete from public.permission_keys where key in ('members.set_tier', 'settings.membership_points');
update public.permission_keys set label = 'Change a member''s element' where key = 'members.set_type';
update public.permission_keys set label = 'Use promo codes for their element on My offers' where key = 'offers.use';
update public.permission_keys set label = 'See, add and turn promo codes on or off, and choose their elements'
where key = 'promos.manage';

-- A fresh set-up starts with no sample promo codes either (same as go-live/3_remove_sample_promos.sql).
delete from public.promo_redemptions
where promo_id in (select id from public.promo_codes where code in ('WELCOME10', 'SILVER5', 'GOLD25'));
delete from public.promo_codes where code in ('WELCOME10', 'SILVER5', 'GOLD25');

-- =====================================================================
-- Member card: display name and card design (same as migrations/016_member_card.sql).
-- =====================================================================
-- =====================================================================
-- AnchorClub — member card: display name and card design
-- (run once in Supabase -> SQL Editor, AFTER 015). Safe to re-run.
--
-- A member may choose the name shown to themselves on their card and in the
-- app. It is optional: empty means the registered name (profiles.name).
--
-- A member also chooses a card design. It is stored here, not on the phone, so it
-- follows them to a new phone and to a printed card later.
--
-- Points screens, history, _pt_label and the admin lists deliberately keep the
-- REGISTERED name. A name anyone can change at any moment must never be what a
-- payer reads before confirming, or a member could pose as someone else.
--
-- From this step a member can no longer change their REGISTERED name after
-- joining: it is the name a payer reads before sending points (M2 in
-- docs/reviews/security-check-2026-12.md). Sign-up still stores it; only the
-- database owner (SQL Editor) or the service role changes it. Phone stays
-- editable.
--
-- The only way to set either from the website or app is set_display_name() and
-- set_card_design(). There is no column right for a direct update, so trimming
-- and the element rule can't be skipped. Pending, rejected and frozen members
-- may use them too: they move nothing and grant nothing.
--
-- RUN THIS FILE AGAIN after re-running any of 003-015, schema.sql or any part of
-- them. They can give back the column right on name (003-011, schema.sql) or
-- replace guard_profile_columns() with a version that allows it (011-015).
-- =====================================================================

alter table public.profiles add column if not exists display_name text;
-- The default also fills in the members who already exist.
alter table public.profiles add column if not exists card_design text not null default 'deep_sky';
alter table public.profiles drop constraint if exists profiles_card_design_known;
alter table public.profiles add constraint profiles_card_design_known check (
  card_design in ('deep_sky', 'open_sky', 'my_element', 'clean_white', 'earth_night'));

-- The same rule as the registered name (011), plus trimmed and 1-30 characters.
-- NFKC so that full-width letters or unusual spaces can't spell "Earth Card".
-- The list of invisible characters is longer than 011's because this name is new
-- and has no existing rows to keep valid.
alter table public.profiles drop constraint if exists profiles_display_name_plain;
alter table public.profiles add constraint profiles_display_name_plain check (
  display_name is null or (
    char_length(display_name) between 1 and 30
    and display_name !~ '^[ \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]|[ \u00a0\u1680\u2000-\u200a\u202f\u205f\u3000]$'
    and display_name !~ '[\u0001-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]'
    and normalize(display_name, NFKC) !~* 'earth\s*card'
  )
);

-- Security definer because members have no update right on this column. It only
-- ever writes the caller's own row (auth.uid()) and only this column.
-- The checks repeat the constraint above to give a readable message.
create or replace function public.set_display_name(new_name text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  n  text;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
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
  update public.profiles set display_name = n where id = me;
  if not found then
    return public._pt_err('no_profile', 'We couldn''t find your member account.');
  end if;
  return jsonb_build_object('ok', true, 'display_name', n);
end;
$$;
-- Supabase gives new functions to every API role by default; keep signed-in members only.
revoke execute on function public.set_display_name(text) from public, anon, service_role;
grant  execute on function public.set_display_name(text) to authenticated;

-- Same shape as set_display_name(): only the caller's own row, only this column.
create or replace function public.set_card_design(new_design text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  p  public.profiles;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please sign in first.');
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
revoke execute on function public.set_card_design(text) from public, anon, service_role;
grant  execute on function public.set_card_design(text) to authenticated;

-- From the website or app a signed-in member (admins and Super Admins too) may
-- now update only their phone. The table-wide revoke also drops any column right.
revoke update on public.profiles from anon, authenticated;
grant update (phone) on public.profiles to authenticated;

-- Second lock (from 011): even if a column right is granted by mistake later, a
-- direct website request still changes only the phone. The two functions above
-- run as the table owner, so they pass.
create or replace function public.guard_profile_columns() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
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

-- =====================================================================
-- Rights that older Supabase projects gave by themselves.
-- Projects made since 2026 no longer open new tables to the website and app
-- (https://supabase.com/changelog/45329-breaking-change-tables-not-exposed-to-data-and-graphql-api-automatically),
-- so the ones we rely on are written down here. The row rules above still decide
-- which rows each person sees. A project that already works has these: no migration needed.
-- =====================================================================
grant usage on schema public to anon, authenticated, service_role;
grant select on public.profiles, public.promo_redemptions to authenticated;
grant select, insert, update, delete on public.promo_codes to authenticated;
-- Only what the admin-reset-password Edge Function does with the secret key.
grant select on public.profiles to service_role;
grant update (must_change_password) on public.profiles to service_role;
grant insert on public.member_changes to service_role;

-- =====================================================================
-- Feature switches (same as migrations/017_feature_switches.sql).
-- =====================================================================
-- =====================================================================
-- AnchorClub — an on/off switch for each feature
-- (run once in Supabase -> SQL Editor, AFTER 016). Safe to re-run: a switch
-- somebody already changed keeps its position.
--
-- How it works: a permission may belong to a feature (permission_keys.feature).
-- While the feature is off, has_perm() says no for that permission to everybody,
-- the Developer included. So the row rules and functions refuse it, and
-- my_permissions() leaves it out, which is how the website and the phone app
-- (0.3.0 and later) know to hide it. Nothing is deleted.
--
-- Adding a feature later: one row in features, and set permission_keys.feature on
-- the permission a MEMBER needs to use it. Don't link the permission staff use to
-- prepare it (such as news.post), so they can get it ready while it is off.
--
-- Every switch starts ON (the owner's choice for testing, 26 Dec 2026).
--
-- Points between members: turning it off stops new Send codes and paying another
-- member at once. A Send code made before may still be collected until it expires
-- (30 minutes unless changed), or its maker cancels it. Top-ups go on. To stop ALL
-- points by QR, use "Pause all transfers" (point_settings.transfers_enabled).
--
-- RUN THIS FILE AGAIN after re-running any earlier step: 010 and 015 put back rules
-- that don't know the switches. The check at the end of the migration says so.
-- =====================================================================

create table if not exists public.features (
  key              text primary key check (key ~ '^[a-z_]+$'),
  label            text not null,
  about            text not null,             -- what members lose while it is off
  sort             integer not null,
  is_on            boolean not null default true,
  updated_at       timestamptz,               -- null: never changed
  updated_by_email text
);
alter table public.features enable row level security;
-- No policies and no rights: read and changed only through the functions below.
revoke all on public.features from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('news',   'News',      'Members can''t see News. Staff can still write posts.',            10),
  ('offers', 'My offers', 'Members can''t see or redeem promo codes. Staff can still prepare them.', 20),
  ('points_between_members', 'Points between members',
   'Nobody can send points to another member. Top-ups and balances go on.',                     30)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys add column if not exists feature text references public.features (key);
update public.permission_keys k set feature = v.feature
from (values ('news.read', 'news'), ('offers.use', 'offers'), ('points.send', 'points_between_members')) v(key, feature)
where k.key = v.key;

-- Who may use the switches: the Developer and Super Admins at first (Settings > Permissions).
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('features.manage', 'settings', 'Turn features on or off', 525, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted) values
  ('super_admin', 'features.manage', true), ('admin', 'features.manage', false), ('member', 'features.manage', false)
on conflict (role, perm) do nothing;

-- As in 014, plus the switch, which comes before the locks: off is off for the Developer too.
create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  switched_on boolean;
  lk boolean;
begin
  if r is null then
    return false;
  end if;
  select coalesce(f.is_on, true) into switched_on
  from public.permission_keys p left join public.features f on f.key = p.feature
  where p.key = k;
  if not found or not switched_on then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- The row rules that let members read without asking for the permission until now.
-- (select ...) makes Postgres ask once for the whole list instead of once for each row.
drop policy if exists "members read news" on public.news_posts;
create policy "members read news" on public.news_posts
  for select to authenticated using (
    (select public.has_perm('news.read')) or (select public.has_perm('news.post')) or (select public.has_perm('news.edit')));

drop policy if exists "see eligible promos" on public.promo_codes;
create policy "see eligible promos" on public.promo_codes
  for select to authenticated using (
    (select public.has_perm('promos.manage'))
    or ((select public.has_perm('offers.use')) and is_active and public._promo_for_me(elements)));

-- The switches, for Settings > Features. reason: why it was changed the last time.
create or replace function public.features_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('features.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to turn features on or off.');
  end if;
  return jsonb_build_object('ok', true, 'features', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'key', f.key, 'label', f.label, 'about', f.about, 'on', f.is_on,
      'changed_at', f.updated_at, 'changed_by', f.updated_by_email,
      'reason', (select c.reason from public.permission_changes c
                 where c.role = 'feature' and c.perm = f.key order by c.id desc limit 1))
      order by f.sort, f.key), '[]'::jsonb)
    from public.features f));
end;
$$;

-- Turns one feature on or off. Written to permission_changes, with 'feature' as the role.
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

revoke all on function public._has_perm_as(uuid, text) from public, anon, authenticated;
revoke all on function public.features_list() from public, anon, service_role;
revoke all on function public.feature_set(text, boolean, text) from public, anon, service_role;
grant execute on function public.features_list() to authenticated;
grant execute on function public.feature_set(text, boolean, text) to authenticated;

-- ---------------------------------------------------------------------
-- Member companies and their services (same as migrations/018_member_companies.sql).
-- ---------------------------------------------------------------------
-- =====================================================================
-- AnchorClub — member companies and their services
-- (run once in Supabase -> SQL Editor, AFTER 017). Safe to re-run: companies,
-- the switch and the permissions somebody set are kept.
--
-- A member lists a company, staff check it, and other members find it by
-- profession or service and contact it. No points and no payment: a customer
-- pays the company outside the app. docs/member-companies.md has the choices.
--
-- * companies.live   what other members see: the last version staff approved.
-- * companies.draft  what the owner sent and staff haven't approved. The approved
--                    version stays on view meanwhile, so an edit never makes a
--                    company disappear and an unchecked word is never shown.
-- * Contact details are only what the owner typed for this company. Nothing is
--   taken from their member account (profiles.phone, profiles.email).
--   A phone, WhatsApp or email they change, and any contact detail they remove,
--   works at once, without a check.
-- * A company shows only while its owner is an approved member. It is hidden, not
--   deleted, when they are set back or rejected, and deleted with their account.
-- * The tables are closed. Everything goes through the functions below, so the
--   database decides what each person gets, not the screen.
--
-- RUN THIS FILE AGAIN after re-running 014: it puts back a lock that doesn't know
-- companies.use. The check at the end of the file says so.
-- =====================================================================

-- What a company does. words: what else people type when they look for it.
create table if not exists public.company_fields (
  key   text primary key check (key ~ '^[a-z_]+$'),
  label text not null,
  words text not null default '',
  sort  integer not null
);
alter table public.company_fields enable row level security;
revoke all on public.company_fields from anon, authenticated;
insert into public.company_fields (key, label, words, sort) values
  ('accounting',    'Accounting and tax',            'accountant auditor audit bookkeeping bookkeeper gst payroll corporate secretary', 10),
  ('legal',         'Legal',                         'lawyer law firm solicitor advocate contract notary conveyancing', 20),
  ('finance',       'Finance and insurance',         'financial adviser advisor banker bank loan mortgage investment insurance agent', 30),
  ('property',      'Property',                      'real estate agent realtor housing rental landlord valuation facility management', 40),
  ('construction',  'Construction and renovation',   'contractor builder architect interior design designer electrician plumber plumbing aircon', 50),
  ('engineering',   'Engineering and manufacturing', 'engineer factory machine machinery metal parts weighing scale calibration automation', 60),
  ('trading',       'Commodities and trading',       'commodity trader oil fuel diesel metals sugar wholesale buyer seller', 70),
  ('logistics',     'Import, export and logistics',  'shipping freight forwarder forwarding customs warehouse delivery courier transport', 80),
  ('it',            'IT and software',               'computer website web app developer programmer software cyber security cloud ai', 90),
  ('marketing',     'Marketing and media',           'advertising branding social media photographer photography video printing design designer', 100),
  ('consulting',    'Business consulting',           'consultant adviser advisor strategy coach coaching grant company setup incorporation', 110),
  ('hr',            'Staffing and HR',               'recruitment recruiter headhunter manpower maid employment agency payroll', 120),
  ('education',     'Education and training',        'teacher tutor tuition school trainer course translation translator', 130),
  ('health',        'Health and wellness',           'doctor clinic dentist dental physiotherapy tcm medical nurse fitness gym massage', 140),
  ('beauty',        'Beauty and fashion',            'hair hairdresser salon spa nails makeup clothes tailor jewellery', 150),
  ('food',          'Food and drink',                'restaurant catering caterer cafe bakery chef f&b beverage', 160),
  ('retail',        'Shops and online shops',        'retail ecommerce e-commerce gifts supermarket store', 170),
  ('travel',        'Travel and hospitality',        'hotel tour tours travel agent agency flight homestay', 180),
  ('events',        'Events and entertainment',      'event planner wedding music band venue emcee', 190),
  ('automotive',    'Cars and vehicles',             'car motor workshop mechanic garage rental driver', 200),
  ('energy',        'Energy and environment',        'solar electricity recycling waste cleaning cleaner green', 210),
  ('agriculture',   'Farming and fishery',           'farm farmer agriculture plantation fish seafood', 220),
  ('community',     'Charity and community',         'charity church temple social service volunteer ngo', 230),
  ('other',         'Other',                         '', 900)
on conflict (key) do update set label = excluded.label, words = excluded.words, sort = excluded.sort;

create table if not exists public.companies (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null references public.profiles (id) on delete cascade,
  live       jsonb,
  draft      jsonb,
  -- Of the version the owner sent last: waiting for a check, approved, or returned with a note.
  state      text not null default 'waiting' check (state in ('waiting', 'approved', 'returned')),
  note       text,
  hidden     boolean not null default false,   -- the owner's own choice
  rev        integer not null default 1,       -- goes up with every change, so staff can't approve what they haven't seen
  created_at timestamptz not null default now(),
  sent_at    timestamptz not null default now(),
  checked_at timestamptz,
  checked_by_email text,
  -- Approved means there is something to show and nothing waiting. Otherwise there is a version to check or mend.
  constraint companies_state_fits check ((state = 'approved') = (draft is null) and (state <> 'approved' or live is not null)),
  constraint companies_note_fits  check ((state = 'returned') = (note is not null))
);
create index if not exists companies_owner on public.companies (owner_id);
alter table public.companies enable row level security;
revoke all on public.companies from anon, authenticated;

-- Who did what to a company, for staff. Never the contact details themselves.
create table if not exists public.company_changes (
  id         bigint generated always as identity primary key,
  company_id uuid not null references public.companies (id) on delete cascade,
  changed_at timestamptz not null default now(),
  by_email   text,
  action     text not null check (action in ('sent', 'contact', 'approved', 'returned', 'taken_down', 'hidden', 'shown')),
  note       text
);
create index if not exists company_changes_company on public.company_changes (company_id, id desc);
alter table public.company_changes enable row level security;
revoke all on public.company_changes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The switch and the two permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('companies', 'Member companies', 'Members can''t see or list companies. Staff can still check them.', 40)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'companies', 'promos', 'chat', 'settings'));
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('companies.use',   'companies', 'See member companies and list their own',                   350, true, true, true),
  ('companies.check', 'companies', 'Check member companies: approve, send back or take down',   360, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'companies' where key = 'companies.use';
insert into public.role_permissions (role, perm, granted) values
  ('super_admin', 'companies.use', true),   ('admin', 'companies.use', true),   ('member', 'companies.use', true),
  ('super_admin', 'companies.check', true), ('admin', 'companies.check', true), ('member', 'companies.check', false)
on conflict (role, perm) do nothing;

-- As in 014, but members may also hold companies.use.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and k not in ('points.send', 'companies.use') then false  -- members never get admin features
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
    when r = 'member' and k not in ('points.send', 'companies.use') then 'Members never get admin features.'
    else null
  end;
$$;

-- ---------------------------------------------------------------------------
-- What an owner typed, made safe to show
-- ---------------------------------------------------------------------------
-- One line: no invisible or text-direction characters (a pasted number often brings some), single spaces, null when empty.
create or replace function public._co_line(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(btrim(regexp_replace(regexp_replace(coalesce(t, ''),
    '[\u0001-\u0008\u000e-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b-\u200f\u202a-\u202e\u2060-\u206f\u3164\ufeff\uffa0\ufff9-\ufffb]', '', 'g'),
    '[\t\n\u000b\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+', ' ', 'g')), '');
$$;

-- The same for a longer text, which keeps its lines (never more than one empty line in a row).
create or replace function public._co_text(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select nullif(btrim(regexp_replace(string_agg(coalesce(public._co_line(line), ''), E'\n' order by n), '\n{3,}', E'\n\n', 'g'), E'\n'), '')
  from regexp_split_to_table(replace(coalesce(t, ''), E'\r\n', E'\n'), '[\n\r\u2028\u2029]') with ordinality as x(line, n);
$$;

-- "+65 (8123) 4567" -> "+65 8123 4567". Null when it isn't a full number with its country code.
create or replace function public._co_phone(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when t ~ '^\+[0-9 ().-]+$' and regexp_replace(t, '[^0-9]', '', 'g') ~ '^[1-9][0-9]{7,14}$'
    then '+' || btrim(regexp_replace(t, '[^0-9]+', ' ', 'g')) end;
$$;

-- The company as it is saved, or the first problem in words for the owner. Anything not listed here is dropped.
create or replace function public._co_clean(c jsonb, out clean jsonb, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_name text; v_about text; v_area text; v_person text; v_phone text; v_whatsapp text; v_email text; v_website text;
  v_fields jsonb; v_services jsonb := '[]'::jsonb;
  s jsonb; s_name text; s_about text;
begin
  if c is null or jsonb_typeof(c) <> 'object' or octet_length(c::text) > 40000 then
    problem := 'This can''t be saved. Please check what you typed.'; return;
  end if;

  v_name := public._co_line(c ->> 'name');
  if v_name is null or char_length(v_name) not between 2 and 80 then
    problem := 'Give the company''s name (2 to 80 characters).'; return;
  end if;

  if jsonb_typeof(c -> 'fields') = 'array' then
    select jsonb_agg(f.key order by f.sort) into v_fields from public.company_fields f where c -> 'fields' ? f.key;
  end if;
  if v_fields is null or jsonb_array_length(v_fields) > 3 then
    problem := 'Choose 1 to 3 types of business.'; return;
  end if;

  v_about := public._co_text(c ->> 'about');
  if v_about is null or char_length(v_about) not between 10 and 1000 then
    problem := 'Say in a few words what the company does (10 to 1,000 characters).'; return;
  end if;

  if jsonb_typeof(c -> 'services') = 'array' then
    for s in select * from jsonb_array_elements(c -> 'services') loop
      continue when jsonb_typeof(s) <> 'object';
      s_name := public._co_line(s ->> 'name');
      s_about := public._co_line(s ->> 'about');
      continue when s_name is null and s_about is null;  -- a row left empty
      if s_name is null or char_length(s_name) not between 2 and 80 then
        problem := 'Give each service a name (2 to 80 characters).'; return;
      end if;
      if char_length(s_about) > 200 then
        problem := 'Keep the words about each service to 200 characters.'; return;
      end if;
      v_services := v_services || jsonb_build_object('name', s_name, 'about', s_about);
    end loop;
  end if;
  if jsonb_array_length(v_services) not between 1 and 10 then
    problem := 'List 1 to 10 services.'; return;
  end if;

  v_area := public._co_line(c ->> 'area');
  if char_length(v_area) > 80 then
    problem := 'Keep "Where you work" to 80 characters.'; return;
  end if;
  v_person := public._co_line(c ->> 'contact_name');
  if char_length(v_person) > 60 then
    problem := 'Keep the contact person''s name to 60 characters.'; return;
  end if;

  if public._co_line(c ->> 'phone') is not null then
    v_phone := public._co_phone(public._co_line(c ->> 'phone'));
    if v_phone is null then problem := 'Check the phone number. Start with + and the country code, like +65 8123 4567.'; return; end if;
  end if;
  if public._co_line(c ->> 'whatsapp') is not null then
    v_whatsapp := public._co_phone(public._co_line(c ->> 'whatsapp'));
    if v_whatsapp is null then problem := 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.'; return; end if;
  end if;

  -- Plain characters only, so an address can't carry extra receivers or words into the email app.
  v_email := public._co_line(c ->> 'email');
  if v_email is not null and (char_length(v_email) > 254
     or v_email !~* '^[a-z0-9._+''-]+@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$') then
    problem := 'Check the email address.'; return;
  end if;

  -- Only web pages, never javascript: or the like, and no user name before the real address.
  v_website := public._co_line(c ->> 'website');
  if v_website is not null then
    if v_website !~* '^https?://' then v_website := 'https://' || v_website; end if;
    if char_length(v_website) > 200
       or v_website !~* '^https?://([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+([a-z]{2,}|xn--[a-z0-9-]+)(:[0-9]{1,5})?([/?#][^\s<>"''\\]*)?$' then
      problem := 'Check the website address, like www.example.com.'; return;
    end if;
  end if;

  if coalesce(v_phone, v_whatsapp, v_email, v_website) is null then
    problem := 'Give at least one way to contact the company: phone, WhatsApp, email or website.'; return;
  end if;

  clean := jsonb_strip_nulls(jsonb_build_object(
    'name', v_name, 'fields', v_fields, 'about', v_about, 'services', v_services, 'area', v_area,
    'contact_name', v_person, 'phone', v_phone, 'whatsapp', v_whatsapp, 'email', v_email, 'website', v_website));
end;
$$;

create or replace function public._co_log(company uuid, what text, why text default null) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.company_changes (company_id, by_email, action, note)
  values (company, (select email from public.profiles where id = auth.uid()), what, why);
$$;

create or replace function public._co_fields() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('key', key, 'label', label, 'words', words) order by sort, key), '[]'::jsonb)
  from public.company_fields;
$$;

create or replace function public._co_off() returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', false, 'error', 'not_allowed', 'message', 'Member companies aren''t open to you right now.');
$$;

-- ---------------------------------------------------------------------------
-- For members
-- ---------------------------------------------------------------------------
-- Every company on view, without its contact details: those come one company at a time, from company_open().
create or replace function public.companies_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'companies', (
    select coalesce(jsonb_agg(
      (co.live - array['contact_name', 'phone', 'whatsapp', 'email', 'website'])
        || jsonb_build_object('id', co.id, 'mine', co.owner_id = auth.uid())
      order by lower(co.live ->> 'name'), co.id), '[]'::jsonb)
    from public.companies co join public.profiles p on p.id = co.owner_id
    where co.live is not null and not co.hidden and p.status = 'approved'));
end;
$$;

-- One company on view, with the contact details its owner chose to show.
create or replace function public.company_open(target uuid) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  found_one jsonb;
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select co.live || jsonb_build_object('id', co.id, 'mine', co.owner_id = auth.uid()) into found_one
  from public.companies co join public.profiles p on p.id = co.owner_id
  where co.id = target and co.live is not null and not co.hidden and p.status = 'approved';
  if not found then
    return public._pt_err('not_found', 'This company isn''t listed any more.');
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'company', found_one);
end;
$$;

-- The caller's own companies, on view or not.
create or replace function public.my_companies() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'limit', 5, 'companies', (
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'live', live, 'draft', draft, 'state', state, 'note', note, 'hidden', hidden)
      order by created_at, id), '[]'::jsonb)
    from public.companies where owner_id = auth.uid()));
end;
$$;

-- Adds a company (target null) or changes one of the caller's own. The whole company is sent each time.
create or replace function public.company_save(target uuid, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  clean jsonb;
  problem text;
  co public.companies;
  shown jsonb;
  -- What works at once: nothing in it can carry words that staff should have checked.
  quick constant text[] := array['phone', 'whatsapp', 'email'];
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select x.clean, x.problem into clean, problem from public._co_clean(content) x;
  if problem is not null then
    return public._pt_err('not_valid', problem);
  end if;

  -- One save at a time for each member, so two quick taps can't pass the limit or add a company twice.
  perform 1 from public.profiles where id = me for no key update;
  if exists (select 1 from public.companies where owner_id = me and id is distinct from target
             and lower(coalesce(draft, live) ->> 'name') = lower(clean ->> 'name')) then
    return public._pt_err('same_name', 'You have already listed a company with this name.');
  end if;

  if target is null then
    if (select count(*) from public.companies where owner_id = me) >= 5 then
      return public._pt_err('too_many', 'You can list up to 5 companies.');
    end if;
    insert into public.companies (owner_id, draft) values (me, clean) returning * into co;
    perform public._co_log(co.id, 'sent');
    return jsonb_build_object('ok', true, 'id', co.id, 'state', co.state);
  end if;

  select * into co from public.companies where id = target and owner_id = me for update;
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if (select count(*) from public.company_changes where company_id = co.id and changed_at > now() - interval '1 day') >= 60 then
    return public._pt_err('too_fast', 'That''s a lot of changes for one day. Please try again tomorrow.');
  end if;

  shown := co.live;
  if shown is not null then
    shown := (shown - quick) || (select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from jsonb_each(clean) where key = any (quick));
    -- A person's name they no longer want shown goes at once; a new one waits for the check. So does a website they remove.
    if shown -> 'contact_name' is distinct from clean -> 'contact_name' then shown := shown - 'contact_name'; end if;
    if not clean ? 'website' then shown := shown - 'website'; end if;
    if shown <> co.live then
      perform public._co_log(co.id, 'contact');
    end if;
  end if;

  if shown = clean then  -- everything in it is approved already
    update public.companies set live = shown, draft = null, state = 'approved', note = null, rev = rev + 1
    where id = co.id returning * into co;
  elsif co.state = 'waiting' and clean = co.draft then  -- the same again, for example after a lost answer
    update public.companies set live = shown where id = co.id returning * into co;
  else
    update public.companies set live = shown, draft = clean, state = 'waiting', note = null, rev = rev + 1, sent_at = now()
    where id = co.id returning * into co;
    perform public._co_log(co.id, 'sent');
  end if;
  return jsonb_build_object('ok', true, 'id', co.id, 'state', co.state);
end;
$$;

-- The owner hides their company or shows it again. Needs no check, because the approved words don't change.
create or replace function public.company_show(target uuid, show boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  was boolean;
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  select hidden into was from public.companies where id = target and owner_id = auth.uid() for update;
  if not found or show is null then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if was = show then
    update public.companies set hidden = not show where id = target;
    perform public._co_log(target, case when show then 'shown' else 'hidden' end);
  end if;
  return jsonb_build_object('ok', true, 'hidden', not show);
end;
$$;

create or replace function public.company_delete(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('companies.use') then
    return public._co_off();
  end if;
  delete from public.companies where id = target and owner_id = auth.uid();
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- For staff. These work while the switch is off, so companies can be ready before members see them.
-- ---------------------------------------------------------------------------
create or replace function public.companies_waiting() returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.has_perm('companies.check') then
    (select count(*)::integer from public.companies co join public.profiles p on p.id = co.owner_id
     where co.state = 'waiting' and p.status = 'approved') else 0 end;
$$;

-- Every company, those waiting first (longest wait on top). The owner's own email and phone only for those who may see the Clients list.
create or replace function public.companies_to_check() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  clients boolean := public.has_perm('clients.view');
begin
  if not public.has_perm('companies.check') then
    return public._pt_err('not_admin', 'You don''t have permission to check companies.');
  end if;
  return jsonb_build_object('ok', true, 'fields', public._co_fields(), 'companies', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', co.id, 'live', co.live, 'draft', co.draft, 'state', co.state, 'note', co.note, 'hidden', co.hidden, 'rev', co.rev,
      'sent_at', co.sent_at, 'checked_at', co.checked_at, 'checked_by', co.checked_by_email,
      'owner', jsonb_build_object('name', p.name, 'member_no', p.member_no, 'status', p.status, 'me', p.id = auth.uid(),
        'email', case when clients then p.email end, 'phone', case when clients then p.phone end),
      'history', (select coalesce(jsonb_agg(jsonb_build_object('at', h.changed_at, 'by', h.by_email, 'action', h.action, 'note', h.note) order by h.id desc), '[]'::jsonb)
                  from (select * from public.company_changes where company_id = co.id order by id desc limit 10) h))
      order by co.state <> 'waiting', case when co.state = 'waiting' then co.sent_at end, lower(coalesce(co.draft, co.live) ->> 'name'), co.id), '[]'::jsonb)
    from public.companies co join public.profiles p on p.id = co.owner_id));
end;
$$;

-- decision: approve (show the version that was sent), return (don't, and say why) or take_down (stop showing the
-- approved version, and say why). The owner reads the reason. seen_rev: the version the person had on screen.
create or replace function public.company_check(target uuid, seen_rev integer, decision text, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  co public.companies;
  why text := public._co_line(reason);
  mail text := (select email from public.profiles where id = auth.uid());
begin
  if not public.has_perm('companies.check') then
    return public._pt_err('not_admin', 'You don''t have permission to check companies.');
  end if;
  select * into co from public.companies where id = target for update;
  if not found then
    return public._pt_err('not_found', 'This company isn''t there any more.');
  end if;
  if co.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This company changed while you were looking. Check the new version.');
  end if;
  if co.owner_id = auth.uid() and public.my_role() not in ('developer', 'super_admin') then
    return public._pt_err('own_company', 'Someone else on the staff must check your own company.');
  end if;

  if decision = 'approve' and co.draft is not null then
    update public.companies set live = draft, draft = null, state = 'approved', note = null,
      rev = rev + 1, checked_at = now(), checked_by_email = mail where id = co.id;
    perform public._co_log(co.id, 'approved');
    return jsonb_build_object('ok', true, 'state', 'approved');
  end if;
  if not coalesce((decision = 'return' and co.draft is not null) or (decision = 'take_down' and co.live is not null), false) then
    return public._pt_err('nothing', 'There is nothing to do for this company now.');
  end if;
  if why is null or char_length(why) not between 3 and 300 then
    return public._pt_err('bad_reason', 'Say why, so the member knows what to change (3 to 300 characters).');
  end if;
  update public.companies set
    live = case when decision = 'take_down' then null else live end,
    draft = coalesce(draft, live), state = 'returned', note = why,
    rev = rev + 1, checked_at = now(), checked_by_email = mail where id = co.id;
  perform public._co_log(co.id, case when decision = 'take_down' then 'taken_down' else 'returned' end, why);
  return jsonb_build_object('ok', true, 'state', 'returned');
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._co_line(text)', 'public._co_text(text)', 'public._co_phone(text)', 'public._co_clean(jsonb)',
    'public._co_log(uuid, text, text)', 'public._co_fields()', 'public._co_off()',
    'public._perm_lock(text, text)', 'public._perm_lock_reason(text, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.companies_list()', 'public.company_open(uuid)', 'public.my_companies()', 'public.company_save(uuid, jsonb)',
    'public.company_show(uuid, boolean)', 'public.company_delete(uuid)', 'public.companies_waiting()',
    'public.companies_to_check()', 'public.company_check(uuid, integer, text, text)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------
-- Club rewards, partner offers and the reasons for giving points (same as migrations/019_club_rewards.sql).
-- ---------------------------------------------------------------------
-- =====================================================================
-- AnchorClub — club rewards, partner offers and the reasons for giving points
-- (run once in Supabase -> SQL Editor, AFTER 018). Safe to re-run: rewards, partners,
-- reasons, swaps, the switches and the permissions somebody set are kept.
--
-- A member swaps points for a reward from the club, or for an offer from a partner the
-- club approved. The points are used up: nobody receives them, a partner included. No
-- money moves here. docs/club-rewards.md has the choices and the reasons.
--
-- * reward_claims  one row for each swap, with a short code to show at the counter. It keeps
--                  its own copy of the words and the points, so an offer that staff change or
--                  stop later never changes what a member already has.
-- * point_ledger   gets one line for the points used (reward_spend) and one if they are given
--                  back (reward_return). points_admin_audit() counts them.
-- * Two switches, club_rewards and partner_offers. Off stops new swaps only: what a member
--   already has can still be used.
-- * point_reasons  the only reasons for giving points. Staff edit the list. Taking points back
--                  still asks for a reason in words.
-- * The tables are closed. Everything goes through the functions below.
--
-- RUN THIS FILE AGAIN after re-running 014 or 018: they put back a lock that doesn't know the new
-- permissions, and 014 puts back the old top-up functions. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.point_reasons (
  id           bigint generated always as identity primary key,
  label        text not null check (char_length(label) between 3 and 60),
  usual_points bigint check (usual_points between 1 and 999999999999),  -- filled in for staff, who can change it
  is_active    boolean not null default true,
  created_at   timestamptz not null default now()
);
create unique index if not exists point_reasons_label on public.point_reasons (lower(label));
-- The first list, once. No usual amounts: those are the club's to set.
insert into public.point_reasons (label)
select v.label from (values (1, 'Helped the club'), (2, 'Came to a club event'), (3, 'Used a club service'),
                            (4, 'Bought from a partner or member company')) v(n, label)
where not exists (select 1 from public.point_reasons) order by v.n;

create table if not exists public.partners (
  id             uuid primary key default gen_random_uuid(),
  name           text not null check (char_length(name) between 2 and 80),
  about          text check (char_length(about) <= 300),              -- where to find them
  member_company boolean not null default false,
  company_id     uuid unique references public.companies (id) on delete set null,
  is_active      boolean not null default true,
  created_at     timestamptz not null default now()
);

create table if not exists public.rewards (
  id         uuid primary key default gen_random_uuid(),
  partner_id uuid references public.partners (id),                    -- null: a reward from the club itself
  title      text not null check (char_length(title) between 2 and 80),
  about      text check (char_length(about) <= 1000),
  how_to_use text check (char_length(how_to_use) <= 300),
  points     bigint not null check (points between 1 and 999999999),
  stock      integer check (stock between 0 and 1000000),             -- how many in all; null: no limit
  per_member integer check (per_member between 1 and 1000),           -- null: no limit
  valid_days integer not null default 30 check (valid_days between 1 and 365),
  last_day   date,                                                    -- the last day to swap AND to use it
  is_active  boolean not null default true,
  rev        integer not null default 1,                              -- goes up with every change, so nobody swaps for what they didn't see
  created_at timestamptz not null default now()
);
create index if not exists rewards_partner on public.rewards (partner_id);

create table if not exists public.reward_claims (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique check (code ~ '^[2-9A-HJKMNP-Z]{8}$'),
  reward_id  uuid not null references public.rewards (id),
  member_id  uuid references public.profiles (id) on delete set null,
  partner_id uuid references public.partners (id),
  words      jsonb not null,                                          -- as it was at the swap
  points     bigint not null check (points > 0),
  state      text not null default 'open' check (state in ('open', 'used', 'cancelled')),
  swapped_at timestamptz not null default now(),
  use_by     date not null,
  used_at    timestamptz,
  used_by_email      text,
  cancelled_at       timestamptz,
  cancelled_by_email text,
  note       text check (char_length(note) <= 200),                   -- why it was cancelled
  constraint reward_claims_used      check (state <> 'used' or used_at is not null),
  constraint reward_claims_cancelled check ((state = 'cancelled') = (cancelled_at is not null))
);
create index if not exists reward_claims_reward on public.reward_claims (reward_id);
create index if not exists reward_claims_member on public.reward_claims (member_id, swapped_at desc);
create index if not exists reward_claims_newest on public.reward_claims (swapped_at desc);

do $$
declare t text;
begin
  foreach t in array array['point_reasons', 'partners', 'rewards', 'reward_claims'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check check (kind in (
  'admin_issue', 'admin_remove', 'transfer_out', 'transfer_in', 'gift_hold', 'gift_claim', 'gift_refund',
  'stock_issue', 'stock_remove', 'topup_out', 'topup_in', 'topup_reverse', 'topup_return', 'type_issue', 'type_in',
  'reward_spend', 'reward_return'));           -- points used up in a swap / given back

-- ---------------------------------------------------------------------------
-- The switches and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('club_rewards',   'Club rewards',   'Nobody can swap points for a club reward. A reward somebody already has can still be used.', 50),
  ('partner_offers', 'Partner offers', 'Nobody can swap points for a partner''s offer. An offer somebody already has can still be used.', 60)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('points.reasons',     'points', 'Change the list of reasons for giving points',                               225, true, true, false),
  ('rewards.use',        'promos', 'Swap points for club rewards',                                               430, true, true, true),
  ('partner_offers.use', 'promos', 'Swap points for partner offers',                                             440, true, true, true),
  ('rewards.manage',     'promos', 'Add and change rewards, partners and their offers',                          450, true, true, false),
  ('rewards.confirm',    'promos', 'Confirm rewards at the counter, or cancel one and give its points back',     460, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys k set feature = v.feature
from (values ('rewards.use', 'club_rewards'), ('partner_offers.use', 'partner_offers')) v(key, feature)
where k.key = v.key;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('points.reasons', 'rewards.use', 'partner_offers.use', 'rewards.manage', 'rewards.confirm')
on conflict (role, perm) do nothing;

-- As in 018, but what a member may hold comes from the list itself (default_member), so a later step needs no new lock.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql stable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and not exists (select 1 from public.permission_keys p where p.key = k and p.default_member) then false  -- members never get admin features
    else null
  end;
$$;

create or replace function public._perm_lock_reason(r text, k text) returns text
language sql stable set search_path = public as $$
  select case
    when r = 'developer' then 'The Developer always has every permission.'
    when k in ('news.read', 'offers.use') then 'Everyone can read News and use My offers.'
    when k = 'points.create' then 'Only the Developer and Super Admins create points.'
    when k = 'permissions.manage' then 'Only the Developer and Super Admins open the Permissions page.'
    when k = 'points.request_stock' and r = 'super_admin' then 'Super Admins create points instead.'
    when r = 'member' and k = 'points.request_stock' then 'Only admins hold top-up stock.'
    when r = 'member' and not exists (select 1 from public.permission_keys p where p.key = k and p.default_member) then 'Members never get admin features.'
    else null
  end;
$$;

-- ---------------------------------------------------------------------------
-- Reasons for giving points
-- ---------------------------------------------------------------------------
-- The reason as the list has it, or null when it isn't on the list.
create or replace function public._pt_reason(t text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select label from public.point_reasons where is_active and lower(label) = lower(public._co_line(t));
$$;

create or replace function public._pt_bad_reason() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select public._pt_err('bad_reason', 'Choose a reason from the list: '
    || (select string_agg(label, ', ' order by id) from public.point_reasons where is_active) || '.');
$$;

-- For whoever gives points or edits the list. Those that are off are only for the second.
create or replace function public.point_reasons_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  edits boolean := public.has_perm('points.reasons');
begin
  if not (edits or public.is_super_admin() or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to see the reasons.');
  end if;
  return jsonb_build_object('ok', true, 'reasons', (
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'label', label, 'usual_points', usual_points, 'on', is_active) order by id), '[]'::jsonb)
    from public.point_reasons where is_active or edits));
end;
$$;

-- Adds a reason (target null) or changes one. The history keeps the words that were used at the time.
create or replace function public.point_reason_save(target bigint, reason_label text, usual_points bigint, turn_on boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  clean text := public._co_line(reason_label);
  saved public.point_reasons;
begin
  if not public.has_perm('points.reasons') then
    return public._pt_err('not_admin', 'You don''t have permission to change the reasons.');
  end if;
  lock table public.point_reasons in share row exclusive mode;  -- one change at a time, so the last one can't be turned off by two people
  if clean is null or char_length(clean) not between 3 and 60 then
    return public._pt_err('not_valid', 'Give the reason in 3 to 60 characters.');
  elsif usual_points is not null and usual_points not between 1 and 999999999999 then
    return public._pt_err('not_valid', 'The usual points must be at least 1, or empty.');
  elsif turn_on is null then
    return public._pt_err('not_valid', 'Say whether the reason is on or off.');
  elsif exists (select 1 from public.point_reasons r where lower(r.label) = lower(clean) and r.id is distinct from target) then
    return public._pt_err('same_name', 'This reason is on the list already.');
  elsif not turn_on and not exists (select 1 from public.point_reasons r where r.is_active and r.id is distinct from target) then
    return public._pt_err('last_one', 'Keep at least one reason on, or nobody can give points.');
  end if;
  if target is null then
    if (select count(*) from public.point_reasons) >= 50 then
      return public._pt_err('too_many', 'The list can hold 50 reasons. Change an old one instead.');
    end if;
    insert into public.point_reasons (label, usual_points, is_active) values (clean, point_reason_save.usual_points, turn_on) returning * into saved;
  else
    update public.point_reasons r set label = clean, usual_points = point_reason_save.usual_points, is_active = turn_on
    where r.id = target returning * into saved;
    if not found then
      return public._pt_err('not_found', 'This reason isn''t there any more.');
    end if;
  end if;
  perform public._rw_log('reason', to_jsonb(saved) - 'created_at');
  return jsonb_build_object('ok', true, 'id', saved.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rewards: helpers
-- ---------------------------------------------------------------------------
-- Who changed a reward, a partner or a reason, for whoever may read the points log.
create or replace function public._rw_log(what text, detail jsonb) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (auth.uid(), (select email from public.profiles where id = auth.uid()), what, jsonb_strip_nulls(detail)::text);
$$;

-- Days are the club's: Singapore time, which is also Malaysia's.
create or replace function public._rw_today() returns date
language sql stable set search_path = public, pg_temp as $$
  select (now() at time zone 'Asia/Singapore')::date;
$$;

-- A member company is a partner only while members can see that company (the rule of companies_list()).
create or replace function public._rw_partner_ok(target uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.is_active and (not p.member_company or (co.live is not null and not co.hidden and o.status = 'approved'))
                   from public.partners p left join public.companies co on co.id = p.company_id left join public.profiles o on o.id = co.owner_id
                   where p.id = target), false);
$$;

create or replace function public._rw_partner_name(target uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(co.live ->> 'name', p.name) from public.partners p left join public.companies co on co.id = p.company_id where p.id = target;
$$;

-- How many of a reward are gone, for everybody or for one member. One that ran out unused, or was cancelled, is free again.
create or replace function public._rw_taken(target uuid, who uuid default null) returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::integer from public.reward_claims
  where reward_id = target and (who is null or member_id = who)
    and (state = 'used' or (state = 'open' and use_by >= public._rw_today()));
$$;

-- The last day of something swapped today.
create or replace function public._rw_use_by(r public.rewards) returns date
language sql stable set search_path = public, pg_temp as $$
  select least(public._rw_today() + r.valid_days, r.last_day);
$$;

-- 8 characters without 0, O, 1, I and L, so it can be read out.
create or replace function public._rw_new_code() returns text
language sql volatile set search_path = public, pg_temp as $$
  select string_agg(substr('23456789ABCDEFGHJKMNPQRSTUVWXYZ', 1 + (get_byte(b, i) % 31), 1), '')
  from (select extensions.gen_random_bytes(8) b) x, generate_series(0, 7) i;
$$;

-- What was typed or scanned ("abcd-efgh", "ACRW1.ABCDEFGH") as a code, or null.
create or replace function public._rw_code(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when c ~ '^[2-9A-HJKMNP-Z]{8}$' then c end
  from (select regexp_replace(regexp_replace(upper(coalesce(t, '')), '^\s*ACRW1\.', ''), '[\s-]', '', 'g') c) x;
$$;

-- One swap, for the member who made it. 'ended': its last day has passed.
create or replace function public._rw_view(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select c.words || jsonb_build_object('id', c.id, 'code', c.code, 'points', c.points, 'swapped_at', c.swapped_at, 'use_by', c.use_by,
    'used_at', c.used_at, 'cancelled_at', c.cancelled_at, 'note', c.note,
    'state', case when c.state = 'open' and c.use_by < public._rw_today() then 'ended' else c.state end,
    'own_cancel', c.state = 'open' and c.use_by >= public._rw_today() and c.partner_id is null,
    'use_now', c.state = 'open' and c.use_by >= public._rw_today() and c.partner_id is not null);
$$;

-- 'staff' for everything, 'partner' for the owner of a member company that is a partner, else null.
create or replace function public._rw_counter() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.has_perm('rewards.confirm') then 'staff'
    when public.my_role() is not null and exists (select 1 from public.partners p join public.companies co on co.id = p.company_id
                                                 where co.owner_id = auth.uid()) then 'partner' end;
$$;

create or replace function public._rw_is_mine(partner uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.partners p join public.companies co on co.id = p.company_id where p.id = partner and co.owner_id = auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- For members
-- ---------------------------------------------------------------------------
-- What can be swapped for now, and what the caller has. The second part doesn't depend on the switches.
create or replace function public.rewards_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  club boolean := public.has_perm('rewards.use');
  offers boolean := public.has_perm('partner_offers.use');
begin
  if public.my_role() is null then
    return public._pt_err('not_allowed', 'Rewards aren''t open to you right now.');
  end if;
  return jsonb_build_object('ok', true, 'club', club, 'partners', offers, 'counter', public._rw_counter(),
    'balance', coalesce((select balance from public.point_accounts where member_id = me), 0),
    'pin_set', exists (select 1 from public.point_pins where member_id = me and pin_hash is not null),
    'rewards', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', r.id, 'rev', r.rev, 'title', r.title, 'about', r.about, 'how_to_use', r.how_to_use, 'points', r.points,
        'partner', public._rw_partner_name(r.partner_id), 'partner_about', p.about, 'company_id', p.company_id,
        -- greatest() skips null, which would turn "no limit" into "none left".
        'left', case when r.stock is not null then greatest(0, r.stock - public._rw_taken(r.id)) end,
        'per_member', r.per_member, 'mine_left', case when r.per_member is not null then greatest(0, r.per_member - public._rw_taken(r.id, me)) end,
        'last_day', r.last_day, 'use_by', public._rw_use_by(r)) order by r.points, lower(r.title), r.id), '[]'::jsonb)
      from public.rewards r left join public.partners p on p.id = r.partner_id
      where r.is_active and (r.last_day is null or r.last_day >= public._rw_today())
        and case when r.partner_id is null then club else offers and public._rw_partner_ok(r.partner_id) end),
    'mine', (
      select coalesce(jsonb_agg(public._rw_view(c) order by c.state = 'open' and c.use_by >= public._rw_today() desc, c.swapped_at desc, c.id), '[]'::jsonb)
      from (select * from public.reward_claims where member_id = me
            order by state = 'open' and use_by >= public._rw_today() desc, swapped_at desc limit 50) c));
end;
$$;

-- For the menu: how many the caller can still use, and whether they confirm other people's.
create or replace function public.rewards_me() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', true, 'counter', public._rw_counter(), 'open', case when public.my_role() is null then 0 else
    (select count(*) from public.reward_claims where member_id = auth.uid() and state = 'open' and use_by >= public._rw_today()) end);
$$;

-- Swaps points for one reward. seen_rev: the version on the member's screen, so nobody pays a price they didn't see.
create or replace function public.reward_swap(target uuid, seen_rev integer, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  pin_err text;
  r public.rewards;
  c public.reward_claims;
  bal bigint;
begin
  res := public._pt_actor_check(me);  -- also takes one request of a member at a time
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'reward_swap', jsonb_build_object('reward', target, 'rev', seen_rev));
  if res is not null then return res; end if;
  perform public._pt_sweep_own(me);  -- points of Send codes that ran out count again

  -- Lock order: the reward (so the last one can't go twice), then the balance.
  select * into r from public.rewards where id = target for update;
  if not found or not public.has_perm(case when r.partner_id is null then 'rewards.use' else 'partner_offers.use' end) then
    res := public._pt_err('not_open', 'This isn''t open right now.');
  elsif not r.is_active or r.last_day < public._rw_today() or (r.partner_id is not null and not public._rw_partner_ok(r.partner_id)) then
    res := public._pt_err('gone', 'This isn''t offered any more.');
  elsif r.rev is distinct from seen_rev then
    res := public._pt_err('changed', 'This changed while you were looking. Check it again first.');
  elsif public._rw_taken(r.id) >= r.stock then
    res := public._pt_err('none_left', 'There are none left.');
  elsif public._rw_taken(r.id, me) >= r.per_member then
    res := public._pt_err('limit', case when r.per_member = 1 then 'You''ve already had this one. It''s one for each member.'
                                        else 'You''ve already had this ' || r.per_member || ' times, the most for each member.' end);
  else
    select balance into bal from public.point_accounts where member_id = me for update;
    if bal < r.points then
      res := public._pt_err('not_enough', 'You need ' || r.points || ' points and have ' || bal || '.');
    else
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      else
        loop
          insert into public.reward_claims (code, reward_id, member_id, partner_id, words, points, use_by)
          values (public._rw_new_code(), r.id, me, r.partner_id, jsonb_strip_nulls(jsonb_build_object(
                    'title', r.title, 'about', r.about, 'how_to_use', r.how_to_use, 'partner', public._rw_partner_name(r.partner_id),
                    'partner_about', (select about from public.partners where id = r.partner_id))),
                  r.points, public._rw_use_by(r))
          on conflict (code) do nothing returning * into c;
          exit when found;
        end loop;
        bal := public._pt_post(me, -r.points, 'reward_spend', null, c.id,
                               left(r.title || coalesce(' (' || (c.words ->> 'partner') || ')', ''), 200));
        res := jsonb_build_object('ok', true, 'balance', bal, 'claim', public._rw_view(c));
      end if;
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- "Use now": the member marks a partner's offer as used, in front of the partner, who may have no login.
-- A club reward is only ever confirmed by staff.
create or replace function public.reward_use_now(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.reward_claims;
begin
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

-- ---------------------------------------------------------------------------
-- At the counter: staff, or the owner of the partner's member company for its own offers
-- ---------------------------------------------------------------------------
-- Why this code can't be used, or null. The caller holds the row.
create or replace function public._rw_why_not(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when c.state = 'used' then public._pt_err('used', 'Already used on ' || to_char(c.used_at at time zone 'Asia/Singapore', 'DD Mon YYYY, HH24:MI') || '.')
    when c.state = 'cancelled' then public._pt_err('cancelled', 'This was cancelled and the points were given back.')
    when c.use_by < public._rw_today() then public._pt_err('ended', 'The last day to use this was ' || to_char(c.use_by, 'DD Mon YYYY') || '.')
    when not public._pt_member_ok(c.member_id) then public._pt_err('member_blocked', 'This member can''t use rewards right now. Please ask the club.')
  end;
$$;

create or replace function public._rw_use(c public.reward_claims) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  res jsonb := public._rw_why_not(c);
begin
  if res is not null then return res; end if;
  update public.reward_claims set state = 'used', used_at = now(), used_by_email = (select email from public.profiles where id = auth.uid())
  where id = c.id returning * into c;
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c));
end;
$$;

-- What a code is, before anything happens. Staff also see whose it is; a partner doesn't.
create or replace function public.reward_code_look(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
  why jsonb;
begin
  if public._rw_counter() is null then
    return public._pt_err('not_admin', 'You don''t have permission to confirm rewards.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.reward_claims x where x.code = public._rw_code(reward_code_look.code);
  if not found or not (staff or public._rw_is_mine(c.partner_id)) then
    return public._pt_err('not_found', case when staff then 'No reward has this code. Check the 8 characters.' else 'This code isn''t for one of your offers.' end);
  end if;
  why := coalesce(public._rw_why_not(c), public._rw_not_your_own(c));
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c) || jsonb_build_object('why_not', why ->> 'message',
    'who', case when staff then public._pt_label(c.member_id) end, 'used_by', case when staff then c.used_by_email end));
end;
$$;

-- Nobody confirms or cancels their own, except a Super Admin, or a club with one person in charge would be stuck.
create or replace function public._rw_not_your_own(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when c.member_id = auth.uid() and not public.is_super_admin()
    then public._pt_err('own_reward', 'This one is yours, so someone else must confirm it.') end;
$$;

create or replace function public.reward_code_use(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
begin
  if public._rw_counter() is null then
    return public._pt_err('not_admin', 'You don''t have permission to confirm rewards.');
  elsif not public._pt_rate_hit(auth.uid()) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.reward_claims x where x.code = public._rw_code(reward_code_use.code) for update;
  if not found or not (staff or public._rw_is_mine(c.partner_id)) then
    return public._pt_err('not_found', 'This code isn''t one you can confirm.');
  end if;
  return coalesce(public._rw_not_your_own(c), public._rw_use(c));
end;
$$;

-- Gives the points back. A member: their own club reward, while it can be used. Staff: any, also one that ran out
-- or was marked as used by mistake, and they say why. A partner's offer isn't the member's to cancel, because the
-- partner may have given the discount already.
create or replace function public.reward_cancel(target uuid, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
  why text := public._co_line(reason);
  res jsonb;
  bal bigint;
begin
  select * into c from public.reward_claims where id = target for update;
  if not found or c.member_id is null or not (staff or c.member_id = me) then
    return public._pt_err('not_found', 'This isn''t there any more.');
  elsif c.state = 'cancelled' then
    return public._rw_why_not(c);
  end if;
  if c.member_id = me and c.partner_id is null and c.state = 'open' and c.use_by >= public._rw_today() then
    res := public._pt_actor_check(me);
    if res is not null then return res; end if;
  elsif not staff then
    return public._pt_err('staff_only', 'Please ask the club to cancel this one.');
  else
    res := public._rw_not_your_own(c);
    if res is not null then return res; end if;
    if why is null or char_length(why) not between 3 and 100 then
      return public._pt_err('bad_reason', 'Say why, so the member can read it (3 to 100 characters).');
    end if;
  end if;
  perform 1 from public.point_accounts where member_id = c.member_id for update;
  update public.reward_claims set state = 'cancelled', cancelled_at = now(), note = why,
    cancelled_by_email = (select email from public.profiles where id = me) where id = c.id returning * into c;
  bal := public._pt_post(c.member_id, c.points, 'reward_return', null, c.id, left((c.words ->> 'title') || coalesce(': ' || why, ''), 200));
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c)) || case when c.member_id = me then jsonb_build_object('balance', bal) else '{}' end;
end;
$$;

-- The newest swaps. Staff: all, or those that fit a code, a title, a name or a Card ID. A partner: only what was used with
-- them, without names or codes.
create or replace function public.reward_claims_recent(find text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  part text := lower(public._co_line(find));
  as_who text := public._rw_counter();
begin
  if as_who is null then
    return public._pt_err('not_admin', 'You don''t have permission to see this.');
  elsif as_who = 'partner' then
    return jsonb_build_object('ok', true, 'claims', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.words ->> 'title', 'points', c.points, 'state', c.state, 'used_at', c.used_at) order by c.used_at desc), '[]'::jsonb)
      from (select * from public.reward_claims where state = 'used' and public._rw_is_mine(partner_id) order by used_at desc limit 50) c));
  end if;
  return jsonb_build_object('ok', true, 'claims', (
    select coalesce(jsonb_agg(public._rw_view(c) || jsonb_build_object('who', coalesce(public._pt_label(c.member_id), 'Deleted account'),
      'me', c.member_id = auth.uid(), 'used_by', c.used_by_email, 'cancelled_by', c.cancelled_by_email) order by c.swapped_at desc, c.id), '[]'::jsonb)
    from (select x.* from public.reward_claims x left join public.profiles p on p.id = x.member_id
          where part is null or x.code = public._rw_code(part) or strpos(lower(p.name), part) > 0 or strpos(lower(x.words ->> 'title'), part) > 0
             or lpad(p.member_no::text, 8, '0') = lpad(part, 8, '0')
          order by x.swapped_at desc limit 50) c));
end;
$$;

-- ---------------------------------------------------------------------------
-- For staff who set the rewards. These work while the switches are off.
-- ---------------------------------------------------------------------------
create or replace function public.rewards_manage() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change rewards.');
  end if;
  return jsonb_build_object('ok', true, 'today', public._rw_today(),
    'rewards', (
      select coalesce(jsonb_agg(to_jsonb(r) - 'created_at' || jsonb_build_object(
        'used', (select count(*) from public.reward_claims c where c.reward_id = r.id and c.state = 'used'),
        'open', (select count(*) from public.reward_claims c where c.reward_id = r.id and c.state = 'open' and c.use_by >= public._rw_today()))
        order by not r.is_active, lower(r.title), r.id), '[]'::jsonb) from public.rewards r),
    'partners', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._rw_partner_name(p.id), 'about', p.about, 'company_id', p.company_id,
        'member_company', p.member_company, 'is_active', p.is_active, 'on_view', public._rw_partner_ok(p.id)) order by not p.is_active, lower(p.name), p.id), '[]'::jsonb)
      from public.partners p),
    -- Member companies that aren't partners yet.
    'companies', (
      select coalesce(jsonb_agg(jsonb_build_object('id', co.id, 'name', co.live ->> 'name') order by lower(co.live ->> 'name'), co.id), '[]'::jsonb)
      from public.companies co join public.profiles o on o.id = co.owner_id
      where co.live is not null and not co.hidden and o.status = 'approved' and not exists (select 1 from public.partners p where p.company_id = co.id)));
end;
$$;

-- Adding a partner is the club's approval. content: name, about, company_id (only when adding), is_active.
create or replace function public.partner_save(target uuid, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  p public.partners;
  v_name text := public._co_line(content ->> 'name');
  v_about text := public._co_text(content ->> 'about');
  v_company uuid;
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change partners.');
  end if;
  lock table public.partners in share row exclusive mode;  -- one change at a time, so a double tap can't add a partner twice
  if target is not null then
    select * into p from public.partners where id = target;
    if not found then return public._pt_err('not_found', 'This partner isn''t there any more.'); end if;
    v_company := p.company_id;
    if p.member_company then v_name := public._rw_partner_name(p.id); end if;
  elsif coalesce(content ->> 'company_id', '') <> '' then
    select co.id, co.live ->> 'name' into v_company, v_name from public.companies co join public.profiles o on o.id = co.owner_id
    where co.id::text = content ->> 'company_id' and co.live is not null and not co.hidden and o.status = 'approved';
    if not found then return public._pt_err('not_found', 'This company isn''t on the list of member companies.'); end if;
  end if;
  if v_name is null or char_length(v_name) not between 2 and 80 then
    return public._pt_err('not_valid', 'Give the partner''s name (2 to 80 characters).');
  elsif char_length(v_about) > 300 then
    return public._pt_err('not_valid', 'Keep where to find the partner to 300 characters.');
  elsif jsonb_typeof(content -> 'is_active') is distinct from 'boolean' then
    return public._pt_err('not_valid', 'Say whether the partner is on or off.');
  elsif exists (select 1 from public.partners x where x.id is distinct from target and (lower(public._rw_partner_name(x.id)) = lower(v_name) or x.company_id = v_company)) then
    return public._pt_err('same_name', 'This partner is on the list already.');
  end if;
  if target is null then
    insert into public.partners (name, about, member_company, company_id, is_active)
    values (v_name, v_about, v_company is not null, v_company, (content -> 'is_active')::boolean) returning * into p;
  else
    update public.partners set name = v_name, about = v_about, is_active = (content -> 'is_active')::boolean where id = target returning * into p;
  end if;
  perform public._rw_log('partner', to_jsonb(p) - 'created_at');
  return jsonb_build_object('ok', true, 'id', p.id);
end;
$$;

-- A whole number inside a range; empty is null. ok says whether it was one of the two.
create or replace function public._rw_int(t text, low integer, high integer, out n integer, out ok boolean)
language plpgsql immutable set search_path = public, pg_temp as $$
begin
  ok := true;
  if coalesce(btrim(t), '') = '' then return; end if;
  if btrim(t) !~ '^[0-9]{1,9}$' then ok := false; return; end if;
  n := btrim(t)::integer;
  ok := n between low and high;
end;
$$;

-- Adds a reward (target null) or changes one. partner_id counts only when adding. What members already have stays as it was.
create or replace function public.reward_save(target uuid, seen_rev integer, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r public.rewards;
  v public.rewards;
  problem text;
  x record;
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change rewards.');
  end if;
  if target is not null then
    select * into r from public.rewards where id = target for update;
    if not found then
      return public._pt_err('not_found', 'This reward isn''t there any more.');
    elsif r.rev is distinct from seen_rev then
      return public._pt_err('changed', 'Somebody else changed this meanwhile. Check the new version first.');
    end if;
    v.partner_id := r.partner_id;
  else
    lock table public.rewards in share row exclusive mode;  -- a double tap can't add it twice
    if coalesce(content ->> 'partner_id', '') <> '' then
      select id into v.partner_id from public.partners where id::text = content ->> 'partner_id';
      if not found then return public._pt_err('not_found', 'Choose a partner from the list.'); end if;
    end if;
  end if;

  v.title := public._co_line(content ->> 'title');
  v.about := public._co_text(content ->> 'about');
  v.how_to_use := public._co_text(content ->> 'how_to_use');
  if v.title is null or char_length(v.title) not between 2 and 80 then problem := 'Give it a name (2 to 80 characters).';
  elsif char_length(v.about) > 1000 then problem := 'Keep the description to 1,000 characters.';
  elsif char_length(v.how_to_use) > 300 then problem := 'Keep "How to use it" to 300 characters.';
  elsif jsonb_typeof(content -> 'is_active') is distinct from 'boolean' then problem := 'Say whether it is on or off.';
  end if;
  if problem is not null then return public._pt_err('not_valid', problem); end if;
  v.is_active := (content -> 'is_active')::boolean;

  select * into x from public._rw_int(content ->> 'points', 1, 999999999);
  if not x.ok or x.n is null then return public._pt_err('not_valid', 'Give the points it takes, a whole number from 1.'); end if;
  v.points := x.n;
  select * into x from public._rw_int(content ->> 'stock', 0, 1000000);
  if not x.ok then return public._pt_err('not_valid', 'How many there are: a whole number, or empty for no limit.'); end if;
  v.stock := x.n;
  select * into x from public._rw_int(content ->> 'per_member', 1, 1000);
  if not x.ok then return public._pt_err('not_valid', 'How many for each member: from 1, or empty for no limit.'); end if;
  v.per_member := x.n;
  select * into x from public._rw_int(content ->> 'valid_days', 1, 365);
  if not x.ok or x.n is null then return public._pt_err('not_valid', 'Give the days to use it, from 1 to 365.'); end if;
  v.valid_days := x.n;
  begin
    v.last_day := nullif(btrim(content ->> 'last_day'), '')::date;
  exception when others then
    return public._pt_err('not_valid', 'Check the last day.');
  end;
  if v.is_active and v.last_day < public._rw_today() then
    return public._pt_err('not_valid', 'The last day has passed. Choose a later one, or turn it off.');
  elsif exists (select 1 from public.rewards o where o.is_active and v.is_active and o.id is distinct from target
                and o.partner_id is not distinct from v.partner_id and lower(o.title) = lower(v.title)) then
    return public._pt_err('same_name', 'There is one with this name already.');
  end if;

  if target is null then
    insert into public.rewards (partner_id, title, about, how_to_use, points, stock, per_member, valid_days, last_day, is_active)
    values (v.partner_id, v.title, v.about, v.how_to_use, v.points, v.stock, v.per_member, v.valid_days, v.last_day, v.is_active) returning * into r;
  else
    update public.rewards set title = v.title, about = v.about, how_to_use = v.how_to_use, points = v.points, stock = v.stock,
      per_member = v.per_member, valid_days = v.valid_days, last_day = v.last_day, is_active = v.is_active, rev = rev + 1
    where id = target returning * into r;
  end if;
  perform public._rw_log('reward', to_jsonb(r) - 'created_at');
  return jsonb_build_object('ok', true, 'id', r.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- The points functions of 014, changed: a reason from the list when points are given, and points used up in the check
-- ---------------------------------------------------------------------------
-- points_topup_pay gets one more argument, so the version without it goes.
drop function if exists public.points_topup_pay(text, text, uuid);
create or replace function public.points_topup_pay(code text, pin text, idem_key uuid, reason text default null)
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
  why text;
begin
  if not (sa or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to top up.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'topup',
           jsonb_build_object('code', cid) || case when reason is null then '{}'::jsonb else jsonb_build_object('reason', reason) end);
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
    elsif c.kind = 'request' and reason is not null and public._pt_reason(reason) is null then
      res := public._pt_bad_reason();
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
        -- An app from before 0.6.0 can't send a reason. That is saved as such, so top-ups go on until everybody has the new one.
        why := coalesce(public._pt_reason(reason), 'No reason chosen (older app)') || coalesce(' · ' || c.note, '');
        if c.kind = 'stock_request' then
          bal := public._pt_post_stock(c.creator_id, c.amount, 'stock_issue', me, c.id, c.note);
        elsif sa then
          bal := public._pt_post(c.creator_id, c.amount, 'admin_issue', me, c.id, why);
        else
          left_stock := public._pt_post_stock(me, -c.amount, 'topup_out', c.creator_id, c.id, why);
          bal := public._pt_post(c.creator_id, c.amount, 'topup_in', me, c.id, why);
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
  -- Given points carry the reason as the list has it; points taken back carry the words typed.
  why text := case when amount > 0 then public._pt_reason(reason) else trim(reason) end;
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
  elsif amount > 0 and public._pt_reason(reason) is null then
    res := public._pt_bad_reason();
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
               null, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'created', amount > 0);
    elsif amount > 0 then
      my_stock := public._pt_post_stock(me, -amount, 'topup_out', target, null, why);
      bal := public._pt_post(target, amount, 'topup_in', me, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    else
      bal := public._pt_post(target, amount, 'topup_reverse', me, null, why);
      my_stock := public._pt_post_stock(me, -amount, 'topup_return', target, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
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
  spent bigint;      -- used up in swaps, less what was given back
  in_swaps bigint;   -- the same, from the swaps themselves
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
  select coalesce(-sum(amount), 0) into spent from public.point_ledger where kind in ('reward_spend', 'reward_return');
  select coalesce(sum(points), 0) into in_swaps from public.reward_claims where state <> 'cancelled';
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
    'balanced', issued = balances + stocks + held + spent and spent = in_swaps and jsonb_array_length(bad) = 0,
    'issued', issued, 'created_by_super_admin', by_sa, 'created_by', by_each,
    'balances', balances, 'stock', stocks, 'held_in_codes', held, 'used_up', spent,
    'mismatched_members', bad,
    'checked_at', now());
end;
$function$;

-- As in 014, with a where. Without it Supabase's API refuses the update, so "Pause all transfers" and the limits did nothing.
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
      updated_by_email = (select email from public.profiles where id = me)
    where id;
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    return public._pt_err('bad_settings', 'A setting is outside its allowed range.');
  end;
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (me, (select email from public.profiles where id = me), 'settings', changes::text);
  return jsonb_build_object('ok', true);
end;
$function$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._perm_lock(text, text)', 'public._perm_lock_reason(text, text)', 'public._pt_reason(text)', 'public._pt_bad_reason()',
    'public._rw_log(text, jsonb)', 'public._rw_today()', 'public._rw_partner_ok(uuid)', 'public._rw_partner_name(uuid)',
    'public._rw_taken(uuid, uuid)', 'public._rw_use_by(public.rewards)', 'public._rw_new_code()', 'public._rw_code(text)',
    'public._rw_view(public.reward_claims)', 'public._rw_counter()', 'public._rw_is_mine(uuid)', 'public._rw_why_not(public.reward_claims)',
    'public._rw_use(public.reward_claims)', 'public._rw_not_your_own(public.reward_claims)',
    'public._rw_int(text, integer, integer)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.point_reasons_list()', 'public.point_reason_save(bigint, text, bigint, boolean)', 'public.rewards_list()', 'public.rewards_me()',
    'public.reward_swap(uuid, integer, text, uuid)', 'public.reward_use_now(uuid)', 'public.reward_code_look(text)', 'public.reward_code_use(text)',
    'public.reward_cancel(uuid, text)', 'public.reward_claims_recent(text)', 'public.rewards_manage()', 'public.partner_save(uuid, jsonb)',
    'public.reward_save(uuid, integer, jsonb)', 'public.points_topup_pay(text, text, uuid, text)',
    'public.points_admin_adjust(uuid, bigint, text, text, uuid)', 'public.points_admin_audit()',
    'public.points_admin_set_settings(jsonb)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Introductions between members, and deal records (same as migrations/020_introductions_deals.sql).
-- ---------------------------------------------------------------------
-- =====================================================================
-- AnchorClub — introductions between members, and deal records
-- (run once in Supabase -> SQL Editor, AFTER 019). Safe to re-run: introductions, deals,
-- the switches and the permissions somebody set are kept.
--
-- The club keeps a record of who brought whom together and of the deals that came from it. It
-- signs nothing, takes no payment and is no party to any contract. No points are given for an
-- introduction or a deal. docs/introductions-deals.md has the choices and the reasons.
--
-- * introductions       one row for each: who started it, why, and where it stands.
-- * introduction_sides  the two members in it: their answer, and the contact details they typed
--                       at their own yes. The other one gets those only after BOTH said yes. They
--                       are wiped when it is over, and go with the member's account.
-- * deals               what the two agreed, always from an introduction where both said yes. The
--                       other member confirms it. Staff add the commission by the club's own
--                       agreement, for an invoice made outside the app.
-- * deal_changes        every version and every step of a deal. Lines are only added.
-- * Amounts are exact decimals (numeric). They travel as text and are never rounded.
-- * Only the two members of a deal and staff with deals.manage see it. Not the member who
--   introduced them, and not staff who only see introductions.
-- * The tables are closed. Everything goes through the functions below.
-- * Two switches, introductions and deal_records. Off stops new ones only.
--
-- After re-running 014 or 018, run 019 again: they put back a lock that doesn't know the
-- permissions below. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.introductions (
  id          uuid primary key default gen_random_uuid(),
  kind        text not null check (kind in ('club', 'member', 'asked')),  -- by staff, by a member for two others, or a member for themselves
  starter_id  uuid references public.profiles (id) on delete set null,
  why         text not null check (char_length(why) between 5 and 500),
  state       text not null default 'open' check (state in ('open', 'met', 'over')),
  answer_by   date not null,                      -- still 'open' after this day counts as over: see _in_state()
  created_at  timestamptz not null default now(),
  met_at      timestamptz,                        -- when the second one said yes
  over_at     timestamptz,
  over_how    text check (over_how in ('no', 'withdrawn', 'ended', 'stopped')),
  over_by     uuid references public.profiles (id) on delete set null,
  note        text check (char_length(note) <= 200),  -- why staff stopped it
  request_key uuid not null,                      -- the same key again is the same request, not a second one
  constraint introductions_once unique (starter_id, request_key),
  constraint introductions_fits check ((state = 'over') = (over_how is not null) and (over_how is null) = (over_at is null)
    and (state <> 'met' or met_at is not null) and (state <> 'open' or met_at is null))
);
create index if not exists introductions_newest on public.introductions (created_at desc);

create table if not exists public.introduction_sides (
  introduction_id uuid not null references public.introductions (id) on delete cascade,
  n           smallint not null check (n in (1, 2)),
  member_id   uuid not null references public.profiles (id) on delete cascade,
  label       text not null,                      -- what the others see before both said yes
  company_id  uuid references public.companies (id) on delete set null,
  answer      text check (answer in ('yes', 'no')),
  answered_at timestamptz,
  contact     jsonb,                              -- phone, whatsapp, email: only what this member typed for this introduction
  thanked_at  timestamptz,
  thanks      text check (char_length(thanks) <= 200),
  primary key (introduction_id, n),
  constraint introduction_sides_two unique (introduction_id, member_id)
);
create index if not exists introduction_sides_member on public.introduction_sides (member_id);

-- A new currency is one row here. decimals: how many the money has (yen have none).
create table if not exists public.deal_currencies (
  code     text primary key check (code ~ '^[A-Z]{3}$'),
  label    text not null,
  decimals smallint not null check (decimals between 0 and 3),
  sort     integer not null
);
insert into public.deal_currencies (code, label, decimals, sort) values
  ('SGD', 'Singapore dollar', 2, 10), ('MYR', 'Malaysian ringgit', 2, 20), ('USD', 'US dollar', 2, 30), ('EUR', 'Euro', 2, 40),
  ('GBP', 'British pound', 2, 50), ('AUD', 'Australian dollar', 2, 60), ('BND', 'Brunei dollar', 2, 70), ('CNY', 'Chinese yuan', 2, 80),
  ('HKD', 'Hong Kong dollar', 2, 90), ('IDR', 'Indonesian rupiah', 2, 100), ('INR', 'Indian rupee', 2, 110), ('JPY', 'Japanese yen', 0, 120),
  ('KRW', 'Korean won', 0, 130), ('PHP', 'Philippine peso', 2, 140), ('THB', 'Thai baht', 2, 150), ('TWD', 'Taiwan dollar', 2, 160),
  ('VND', 'Vietnamese dong', 0, 170), ('AED', 'UAE dirham', 2, 180)
on conflict (code) do nothing;

create table if not exists public.deals (
  id              uuid primary key default gen_random_uuid(),
  no              bigint generated always as identity unique,   -- the number people use: D-000012
  introduction_id uuid not null references public.introductions (id),
  -- The two members, in the order of the introduction. The names stay when an account is deleted: the club's books need them.
  member1         uuid references public.profiles (id) on delete set null,
  member2         uuid references public.profiles (id) on delete set null,
  name1           text not null,
  name2           text not null,
  card1           bigint,
  card2           bigint,
  what            text not null check (char_length(what) between 3 and 120),
  amount          numeric not null check (amount > 0 and amount < 1000000000000000),
  currency        text not null references public.deal_currencies (code),
  day             date not null,
  seller          smallint not null check (seller in (1, 2)),   -- who provided it and is paid by the other
  ok1             boolean not null default false,
  ok2             boolean not null default false,
  state           text not null default 'waiting' check (state in ('waiting', 'wrong', 'confirmed', 'cancelled')),
  settled         boolean not null default false,               -- confirmed by the club without both members
  note            text check (char_length(note) <= 200),        -- why it is wrong, cancelled or settled
  rev             integer not null default 1,                   -- goes up with every change, so nobody confirms what they didn't see
  created_by      uuid references public.profiles (id) on delete set null,
  created_side    smallint check (created_side in (1, 2)),      -- null: the club
  created_at      timestamptz not null default now(),
  confirmed_at    timestamptz,
  request_key     uuid not null,
  -- For staff only.
  commission      numeric check (commission >= 0),              -- null: not decided. 0: none
  commission_from smallint check (commission_from in (1, 2)),
  commission_basis text check (char_length(commission_basis) <= 200),
  invoice_no      text check (char_length(invoice_no) <= 40),
  invoiced_on     date,
  constraint deals_once unique (created_by, request_key),
  constraint deals_confirmed  check ((state = 'confirmed') = (confirmed_at is not null) and (state <> 'confirmed' or settled or (ok1 and ok2))),
  constraint deals_commission check (commission is null or (state = 'confirmed' and commission <= amount and (commission = 0 or commission_from is not null))),
  constraint deals_invoiced   check (invoiced_on is null or (commission > 0))
);
create index if not exists deals_introduction on public.deals (introduction_id);
create index if not exists deals_member1 on public.deals (member1);
create index if not exists deals_member2 on public.deals (member2);
create index if not exists deals_day on public.deals (day desc);

create table if not exists public.deal_changes (
  id       bigint generated always as identity primary key,
  deal_id  uuid not null references public.deals (id),
  at       timestamptz not null default now(),
  side     smallint,                               -- which of the two did it; null: the club
  by_email text,                                   -- only for the club's own steps
  action   text not null check (action in ('recorded', 'corrected', 'confirmed', 'wrong', 'cancelled', 'settled', 'commission', 'invoiced', 'not_invoiced')),
  terms    jsonb,                                  -- the deal, or the commission, as it was from then on
  note     text
);
create index if not exists deal_changes_deal on public.deal_changes (deal_id, id);

do $$
declare t text;
begin
  foreach t in array array['introductions', 'introduction_sides', 'deal_currencies', 'deals', 'deal_changes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- The switches and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('introductions', 'Introductions', 'Nobody can start an introduction or say yes to one. Members who have met still see each other''s details.', 70),
  ('deal_records',  'Deal records',  'Members can''t record new deals. Old records are kept and can still be confirmed or corrected.', 80)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- They go with the group companies, so the list of groups (018) stays as it is.
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('introductions.use',    'companies', 'Introduce two members, or ask to be introduced',                       370, true, true,  true),
  ('introductions.manage', 'companies', 'See every introduction, introduce members for the club, or stop one',  380, true, true,  false),
  ('deals.use',            'companies', 'Record a deal with a member they were introduced to',                  390, true, true,  true),
  ('deals.manage',         'companies', 'See every deal and its amount, and note commission and invoices',      400, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys k set feature = v.feature
from (values ('introductions.use', 'introductions'), ('deals.use', 'deal_records')) v(key, feature)
where k.key = v.key;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('introductions.use', 'introductions.manage', 'deals.use', 'deals.manage')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- Introductions: helpers
-- ---------------------------------------------------------------------------
-- The caller, when they are an approved member with a password of their own. After an admin reset, somebody else knows the
-- temporary one, so contact details and amounts wait until they have chosen a new one.
create or replace function public._in_me() returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select id from public.profiles where id = auth.uid() and status = 'approved' and not coalesce(must_change_password, false);
$$;

create or replace function public._in_off(what text) returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select public._pt_err('not_allowed', what || ' aren''t open to you right now.');
$$;

-- Where it stands today: also over when nobody answered in time, or when one of the two left the club before both said yes.
create or replace function public._in_state(i public.introductions) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when i.state = 'open' and (i.answer_by < public._rw_today()
      or (select count(*) from public.introduction_sides s where s.introduction_id = i.id) < 2) then 'over' else i.state end;
$$;

-- What a member shares at their yes. Only what they typed; at least one way to reach them.
create or replace function public._in_contact(c jsonb, out clean jsonb, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_phone text := public._co_line(c ->> 'phone');
  v_whatsapp text := public._co_line(c ->> 'whatsapp');
  v_email text := public._co_line(c ->> 'email');
begin
  if v_phone is not null and public._co_phone(v_phone) is null then
    problem := 'Check the phone number. Start with + and the country code, like +65 8123 4567.';
  elsif v_whatsapp is not null and public._co_phone(v_whatsapp) is null then
    problem := 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.';
  elsif v_email is not null and (char_length(v_email) > 254 or v_email !~* '^[a-z0-9._+''-]+@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$') then
    problem := 'Check the email address.';
  elsif coalesce(v_phone, v_whatsapp, v_email) is null then
    problem := 'Give at least one way to reach you: phone, WhatsApp or email.';
  else
    clean := jsonb_strip_nulls(jsonb_build_object('phone', public._co_phone(v_phone), 'whatsapp', public._co_phone(v_whatsapp), 'email', v_email));
  end if;
end;
$$;

-- Does a text give away an email address or a phone number? Dates and years are not one.
create or replace function public._in_tells(t text) returns boolean
language sql immutable set search_path = public, pg_temp as $$
  select t ~* '[a-z0-9._%+-]+@[a-z0-9-]+\.[a-z]'
    or regexp_replace(t, '\m([0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}|[0-9]{1,2}[-/.][0-9]{1,2}[-/.][0-9]{2,4}|(19|20)[0-9]{2} ?[-/] ?(19|20)[0-9]{2})\M', ' x ', 'g')
       ~ '[0-9]([ ().-]{0,2}[0-9]){7,}';
$$;

-- The member meant by {"company": id} or {"card": "12", "name": "Amy Tan"}. The name is asked so that a wrong number never
-- reaches a stranger, and so that numbers can't be tried one after another to read names. Two of their names are enough (one,
-- when they have only one), and only the words typed are shown to the others.
create or replace function public._in_who(w jsonb, out member uuid, out label text, out company uuid, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  card text := regexp_replace(coalesce(w ->> 'card', ''), '\s', '', 'g');
  typed text[] := regexp_split_to_array(lower(public._co_line(w ->> 'name')), ' ');
begin
  if coalesce(w ->> 'company', '') <> '' then
    if public.has_perm('companies.use') then
      select co.id, co.owner_id, co.live ->> 'name' into company, member, label
      from public.companies co join public.profiles p on p.id = co.owner_id
      where co.id::text = w ->> 'company' and co.live is not null and not co.hidden and p.status = 'approved';
    end if;
    if member is null then problem := 'This company isn''t listed any more.'; end if;
    return;
  end if;
  if card !~ '^[0-9]{1,12}$' or typed is null then
    problem := 'Choose a company, or type the Card ID and the name of the member.'; return;
  end if;
  select p.id, x.shown into member, label
  from public.profiles p cross join lateral (
    -- The registered name first, then the name they chose for their card.
    select string_agg(t.word, ' ' order by t.n) as shown
    from (values (1, p.name), (2, p.display_name)) names(k, full_name), regexp_split_to_table(names.full_name, '\s+') with ordinality t(word, n)
    where lower(t.word) = any (typed)
    group by names.k, names.full_name
    having array_agg(lower(t.word)) @> typed and cardinality(typed) >= least(2, cardinality(regexp_split_to_array(names.full_name, '\s+')))
    order by names.k limit 1) x
  where p.member_no = card::bigint and p.status = 'approved' and char_length(x.shown) >= 2;
  if member is null then problem := 'No member has this Card ID and name. Type both as on their Earth Card, with at least two of their names.'; end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Introductions: for members
-- ---------------------------------------------------------------------------
-- one: {"me": true} to ask for yourself, or a member. two: the other member. Each is {"company": id} or {"card", "name"}.
-- contact: only when one is me. Asking is the caller's own yes; everybody else is asked.
create or replace function public.introduction_start(one jsonb, two jsonb, why text, contact jsonb, request_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  staff boolean := public.has_perm('introductions.manage');
  asks boolean := coalesce(one -> 'me' = 'true'::jsonb, false);
  words text := public._co_text(introduction_start.why);
  a record; b record; c record;
  shared jsonb;
  i public.introductions;
begin
  if me is null or not public.has_perm('introductions.use') then
    return public._in_off('Introductions');
  elsif introduction_start.request_key is null then
    return public._pt_err('key_required', 'Missing request key.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  perform 1 from public.profiles where id = me for no key update;  -- one request of a member at a time
  select * into i from public.introductions x where x.starter_id = me and x.request_key = introduction_start.request_key;
  if found then
    return jsonb_build_object('ok', true, 'id', i.id);
  end if;

  if words is null or char_length(words) not between 5 and 500 then
    return public._pt_err('not_valid', 'Say in a few words why they should meet (5 to 500 characters).');
  elsif public._in_tells(words) then
    return public._pt_err('not_valid', 'Leave phone numbers and email addresses out of your words. They get each other''s details when both have said yes.');
  end if;
  if asks then
    select * into c from public._in_contact(introduction_start.contact);
    if c.problem is not null then return public._pt_err('not_valid', c.problem); end if;
    shared := c.clean;
    select id as member, name as label, null::uuid as company, null::text as problem into a from public.profiles where id = me;
  else
    select * into a from public._in_who(one);
    if a.problem is not null then return public._pt_err('not_found', a.problem); end if;
  end if;
  select * into b from public._in_who(two);
  if b.problem is not null then
    return public._pt_err('not_found', b.problem);
  elsif asks and b.member = me then
    return public._pt_err('self', 'That''s you. Choose somebody else.');
  elsif not asks and me in (a.member, b.member) then
    return public._pt_err('self', 'One of these is you. Choose "Me and another member" instead.');
  elsif a.member = b.member then
    -- Not the reason, because two companies of one owner would give away that they are.
    return public._pt_err('not_possible', case when staff then 'Both are the same member.' else 'These two can''t be introduced. Please choose somebody else, or ask the club.' end);
  end if;

  if not staff and ((select count(*) from public.introductions x where x.starter_id = me and public._in_state(x) = 'open') >= 10
     or (select count(*) from public.introductions x where x.starter_id = me and x.created_at > now() - interval '1 day') >= 20) then
    return public._pt_err('too_many', 'You have many introductions waiting. Please wait until some are answered.');
  end if;

  -- The same two at the same moment, from two people: one after the other.
  perform pg_advisory_xact_lock(hashtextextended('introduction:' || least(a.member, b.member) || ':' || greatest(a.member, b.member), 0));
  if exists (select 1 from public.introductions x join public.introduction_sides s on s.introduction_id = x.id and s.member_id = a.member
             join public.introduction_sides t on t.introduction_id = x.id and t.member_id = b.member where public._in_state(x) <> 'over') then
    return public._pt_err('already', case when staff then 'These two are introduced already, or have been asked and haven''t answered yet.'
      when asks then 'You may have an introduction with this member already. Look under My introductions.'
      else 'These two can''t be introduced right now. They may know each other already.' end);
  end if;
  -- After a no, or no answer, only that person can start again for 90 days. The club's staff can always.
  if not staff and exists (
    select 1 from public.introductions x join public.introduction_sides s on s.introduction_id = x.id and s.member_id = a.member
      join public.introduction_sides t on t.introduction_id = x.id and t.member_id = b.member
    where coalesce(x.over_at, x.answer_by::timestamptz) > now() - interval '90 days'
      and (x.over_how = 'stopped'
        or (x.over_how = 'no' and ((s.answer = 'no' and s.member_id <> me) or (t.answer = 'no' and t.member_id <> me)))
        or (x.state = 'open' and ((s.answer is null and s.member_id <> me) or (t.answer is null and t.member_id <> me))))) then
    return public._pt_err('not_again', case when asks then 'You asked not long ago. You can ask again about three months after that, or ask the club.'
      else 'These two can''t be introduced right now. Please ask the club.' end);
  end if;

  insert into public.introductions (kind, starter_id, why, answer_by, request_key)
  values (case when asks then 'asked' when staff then 'club' else 'member' end, me, words, public._rw_today() + 30, introduction_start.request_key)
  returning * into i;
  insert into public.introduction_sides (introduction_id, n, member_id, label, company_id, answer, answered_at, contact)
  values (i.id, 1, a.member, a.label, a.company, case when asks then 'yes' end, case when asks then now() end, shared),
         (i.id, 2, b.member, b.label, b.company, null, null, null);
  return jsonb_build_object('ok', true, 'id', i.id);
end;
$$;

-- Says yes and types what the other one gets. Said again: changes those details.
create or replace function public.introduction_accept(target uuid, contact jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  i public.introductions;
  mine public.introduction_sides;
  c record;
begin
  if me is null or not public.has_perm('introductions.use') then
    return public._in_off('Introductions');
  end if;
  select * into i from public.introductions where id = target for update;
  select * into mine from public.introduction_sides s where s.introduction_id = target and s.member_id = me;
  if mine.member_id is null then
    return public._pt_err('not_found', 'This introduction isn''t there any more.');
  elsif public._in_state(i) = 'over' then
    return public._pt_err('over', 'This introduction is over, so it can''t be answered any more.');
  end if;
  select * into c from public._in_contact(introduction_accept.contact);
  if c.problem is not null then
    return public._pt_err('not_valid', c.problem);
  end if;
  update public.introduction_sides s set answer = 'yes', answered_at = case when mine.answer = 'yes' then s.answered_at else now() end, contact = c.clean
  where s.introduction_id = i.id and s.n = mine.n;
  if i.state = 'open' and not exists (select 1 from public.introduction_sides s where s.introduction_id = i.id and s.answer is distinct from 'yes') then
    update public.introductions set state = 'met', met_at = now() where id = i.id returning * into i;
  end if;
  return jsonb_build_object('ok', true, 'state', i.state);
end;
$$;

-- One of the two: a no, taking a yes back, or (after both said yes) no longer sharing. Whoever started it: taking it back
-- while it waits. Staff: stopping it, with a reason both can read. The contact details are wiped each time.
-- Works while the feature is off, because it only ever shares less.
create or replace function public.introduction_close(target uuid, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  i public.introductions;
  side smallint;
  how text;
  words text := public._co_line(reason);
begin
  if me is null then
    return public._in_off('Introductions');
  end if;
  select * into i from public.introductions where id = target for update;
  select n into side from public.introduction_sides s where s.introduction_id = target and s.member_id = me;
  if i.id is null or (side is null and i.starter_id is distinct from me and not public.has_perm('introductions.manage')) then
    return public._pt_err('not_found', 'This introduction isn''t there any more.');
  elsif public._in_state(i) = 'over' then
    return public._pt_err('over', 'This introduction is over already.');
  end if;
  if i.state = 'open' and i.starter_id = me then how := 'withdrawn';
  elsif side is not null then how := case i.state when 'open' then 'no' else 'ended' end;
  elsif not public.has_perm('introductions.manage') then
    return public._pt_err('met', 'Both have said yes, so it is theirs now.');
  elsif words is null or char_length(words) not between 3 and 200 then
    return public._pt_err('bad_reason', 'Say why. Both members can read it (3 to 200 characters).');
  else how := 'stopped';
  end if;
  update public.introduction_sides s set contact = null, answer = case when how = 'no' and s.n = side then 'no' else s.answer end,
    answered_at = case when how = 'no' and s.n = side then now() else s.answered_at end where s.introduction_id = i.id;
  update public.introductions set state = 'over', over_how = how, over_at = now(), over_by = me, note = case when how = 'stopped' then words end where id = i.id;
  return jsonb_build_object('ok', true);
end;
$$;

-- A thank you to whoever brought them together: words, never points. Once for each of the two.
create or replace function public.introduction_thank(target uuid, words text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  said text := public._co_line(words);
begin
  if me is null then
    return public._in_off('Introductions');
  elsif char_length(said) > 200 then
    return public._pt_err('not_valid', 'Keep your words to 200 characters.');
  end if;
  update public.introduction_sides s set thanked_at = coalesce(s.thanked_at, now()), thanks = case when s.thanked_at is null then said else s.thanks end
  from public.introductions i
  where s.introduction_id = target and s.member_id = me and i.id = target and i.met_at is not null and i.kind <> 'asked' and i.starter_id is not null;
  if not found then
    return public._pt_err('not_found', 'There is nobody to thank for this one.');
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- For the menu: how many things wait for the caller, and whether there is anything to see at all while a switch is off.
create or replace function public.introductions_me() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with me as (select public._in_me() as id)
  select jsonb_build_object('ok', true,
    'introductions', (select case when public.has_perm('introductions.use') then count(*) else 0 end from me join public.introduction_sides s on s.member_id = me.id
      join public.introductions i on i.id = s.introduction_id where s.answer is null and public._in_state(i) = 'open'),
    'deals', (select count(*) from me join public.deals d on me.id in (d.member1, d.member2)
      where (d.state = 'waiting' and not case when d.member1 = me.id then d.ok1 else d.ok2 end)
         or (d.state = 'wrong' and case when d.member1 = me.id then d.ok1 else d.ok2 end)),
    'any', exists (select 1 from me join public.introduction_sides s on s.member_id = me.id)
      or exists (select 1 from me join public.introductions i on i.starter_id = me.id)
      or exists (select 1 from me join public.deals d on me.id in (d.member1, d.member2)));
$$;

-- What the caller is in, or started. Before both said yes: the other's label only. A no is never shown as somebody's no.
create or replace function public.introductions_mine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
begin
  if me is null then
    return public._in_off('Introductions');
  end if;
  return jsonb_build_object('ok', true, 'can_start', public.has_perm('introductions.use'), 'can_deal', public.has_perm('deals.use'), 'list', (
    select coalesce(jsonb_agg(x.item order by x.rank, x.created_at desc, x.id), '[]'::jsonb) from (
      select i.id, i.created_at,
        case when st.now = 'open' and mine.n is not null and mine.answer is null then 0 when st.now = 'open' then 1 when st.now = 'met' then 2 else 3 end as rank,
        jsonb_strip_nulls(jsonb_build_object(
          'id', i.id, 'kind', i.kind, 'why', i.why, 'created_at', i.created_at, 'answer_by', i.answer_by, 'met_at', i.met_at,
          'mine', i.starter_id = me,
          'from', case when i.starter_id is distinct from me then coalesce((select name from public.profiles where id = i.starter_id), 'A former member') end,
          'state', case when st.now = 'open' and mine.n is not null and mine.answer is null then 'answer' when st.now = 'open' then 'waiting' else st.now end,
          -- Why it is over, without saying who said no or who didn't answer.
          'over', case when st.now = 'over' then case when i.over_how in ('stopped', 'ended') then i.over_how
            when i.over_how in ('no', 'withdrawn') and i.over_by = me then 'by_me' else 'not_ahead' end end,
          'note', i.note)
        || case when mine.n is null then jsonb_build_object('two', (select jsonb_agg(s.label order by s.n) from public.introduction_sides s where s.introduction_id = i.id),
             'thanks', (select coalesce(jsonb_agg(jsonb_build_object('who', s.label, 'words', s.thanks) order by s.thanked_at), '[]'::jsonb)
                        from public.introduction_sides s where s.introduction_id = i.id and s.thanked_at is not null))
           else jsonb_build_object('other', coalesce(ot.label, 'A former member'), 'company_id', ot.company_id,
             -- The whole name and the details: only after both said yes, and only while both share them.
             'name', case when i.met_at is not null then op.name end,
             'contact', case when st.now = 'met' and op.status = 'approved' then ot.contact end,
             'away', case when st.now = 'met' and op.status is distinct from 'approved' then true end,
             'my_contact', case when st.now <> 'over' then mine.contact end,
             'can_thank', i.met_at is not null and i.kind <> 'asked' and i.starter_id is not null and mine.thanked_at is null,
             'thanked', mine.thanked_at is not null,
             'can_deal', i.met_at is not null and op.id is not null and public.has_perm('deals.use')) end) as item
      from public.introductions i
        left join public.introduction_sides mine on mine.introduction_id = i.id and mine.member_id = me
        left join public.introduction_sides ot on ot.introduction_id = i.id and ot.n = 3 - mine.n
        left join public.profiles op on op.id = ot.member_id
        cross join lateral (select public._in_state(i) as now) st
      where (mine.n is not null or i.starter_id = me)
        -- Asked, but over before they answered: nothing to see.
        and not (st.now = 'over' and mine.n is not null and mine.answer is null and i.starter_id is distinct from me)
      order by 3, 2 desc limit 100) x));
end;
$$;

-- ---------------------------------------------------------------------------
-- Introductions: for staff. Who, when and what was answered; never the contact details they shared. Works while the feature is off.
-- ---------------------------------------------------------------------------
create or replace function public.introductions_all(find text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  part text := lower(public._co_line(find));
begin
  if public._in_me() is null or not public.has_perm('introductions.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to see introductions.');
  end if;
  return jsonb_build_object('ok', true,
    'counts', (select jsonb_build_object('open', count(*) filter (where s = 'open'), 'met', count(*) filter (where met), 'over', count(*) filter (where s = 'over' and not met))
               from (select public._in_state(i) as s, i.met_at is not null as met from public.introductions i) c),
    'list', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', x.id, 'kind', x.kind, 'why', x.why, 'note', x.note, 'created_at', x.created_at, 'answer_by', x.answer_by, 'met_at', x.met_at, 'over_at', x.over_at,
        'by', coalesce(public._pt_label(x.starter_id), 'Deleted account'), 'state', public._in_state(x),
        'how', case when public._in_state(x) = 'over' then coalesce(x.over_how, 'no_answer') end,
        'over_by', case when x.over_how is not null then coalesce(public._pt_label(x.over_by), 'Deleted account') end,
        'sides', (select jsonb_agg(case when s.n is null then jsonb_build_object('who', 'Deleted account') else jsonb_build_object('who', public._pt_label(s.member_id),
                    'label', s.label, 'answer', s.answer, 'answered_at', s.answered_at, 'thanked', s.thanked_at is not null, 'me', s.member_id = auth.uid()) end order by g.n)
                  from (values (1), (2)) g(n) left join public.introduction_sides s on s.introduction_id = x.id and s.n = g.n)) order by x.created_at desc, x.id), '[]'::jsonb)
      from (select i.* from public.introductions i
            where part is null or strpos(lower(public._pt_label(i.starter_id)), part) > 0
              or exists (select 1 from public.introduction_sides s where s.introduction_id = i.id and strpos(lower(s.label || ' ' || public._pt_label(s.member_id)), part) > 0)
            order by i.created_at desc limit 200) x));
end;
$$;

-- ---------------------------------------------------------------------------
-- Deals: helpers
-- ---------------------------------------------------------------------------
create or replace function public._de_text(n numeric, cur text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select round(n, (select decimals from public.deal_currencies where code = cur))::text;
$$;

-- "12,500.00" as an exact number, or what is wrong with it. Never rounds.
create or replace function public._de_amount(t text, cur text, out n numeric, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v text := public._co_line(t);
  places integer := (select decimals from public.deal_currencies where code = cur);
begin
  if places is null then
    problem := 'Choose a currency from the list.';
  elsif v is null or v !~ '^([0-9]{1,15}|[0-9]{1,3}(,[0-9]{3}){1,4})(\.[0-9]+)?$' then
    problem := 'Type the amount in numbers, like 12500 or 12,500.00.';
  elsif char_length(coalesce(substring(v from '\.([0-9]+)$'), '')) > places then
    problem := case places when 0 then cur || ' has no cents. Type a whole number.' else 'Type the amount with at most ' || places || ' numbers after the point.' end;
  else
    n := replace(v, ',', '')::numeric;
  end if;
end;
$$;

create or replace function public._de_day(t text, out d date, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if coalesce(btrim(t), '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then problem := 'Give the day.'; return; end if;
  d := btrim(t)::date;
  if d > public._rw_today() then d := null; problem := 'The day can''t be in the future.'; end if;
exception when others then
  d := null; problem := 'Check the day.';
end;
$$;

create or replace function public._de_terms(d public.deals) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('what', d.what, 'amount', public._de_text(d.amount, d.currency), 'currency', d.currency, 'day', d.day, 'seller', d.seller);
$$;

create or replace function public._de_log(d public.deals, side smallint, what text, terms jsonb, note text) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.deal_changes (deal_id, side, by_email, action, terms, note)
  values (d.id, side, case when side is null then (select email from public.profiles where id = auth.uid()) end, what, terms, note);
$$;

create or replace function public._de_currencies() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_agg(jsonb_build_object('code', code, 'label', label, 'decimals', decimals) order by sort, code) from public.deal_currencies;
$$;

-- A deal as one of its two members sees it. Nothing about commission or invoices, only that the club has closed it.
create or replace function public._de_view(d public.deals, side smallint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select public._de_terms(d) - 'seller' || jsonb_build_object(
    'id', d.id, 'no', d.no, 'rev', d.rev, 'introduction_id', d.introduction_id, 'other', case side when 1 then d.name2 else d.name1 end,
    'i_sold', d.seller = side, 'by', case when d.created_side is null then 'club' when d.created_side = side then 'me' else 'other' end,
    'state', case when d.state = 'waiting' and not (case side when 1 then d.ok1 else d.ok2 end) then 'confirm' else d.state end,
    'said_wrong', d.state = 'wrong' and not (case side when 1 then d.ok1 else d.ok2 end),
    'settled', d.settled, 'note', d.note, 'locked', d.state = 'confirmed' or d.state = 'cancelled',
    'can_cancel', d.state in ('waiting', 'wrong') and d.created_side = side,
    'history', (select coalesce(jsonb_agg(jsonb_build_object('at', h.at, 'by', case when h.side is null then 'club' when h.side = _de_view.side then 'me' else 'other' end,
                 'action', h.action, 'note', h.note, 'terms', case when h.terms is not null then h.terms - 'seller' || jsonb_build_object('i_sold', (h.terms ->> 'seller')::integer = _de_view.side) end) order by h.id), '[]'::jsonb)
               from public.deal_changes h where h.deal_id = d.id and h.action not in ('commission', 'invoiced', 'not_invoiced')));
$$;

-- ---------------------------------------------------------------------------
-- Deals: recording and correcting
-- ---------------------------------------------------------------------------
-- Records a deal (target null, for the introduction it came from) or corrects one (target and seen_rev). content: what, amount,
-- currency, day, seller. A member says seller 'me' or 'other'. Staff add "as": "club", say seller 1 or 2, and why they correct.
-- Whoever types it agrees to it; the other member confirms. After a correction they confirm again.
create or replace function public.deal_save(target uuid, introduction uuid, seen_rev integer, content jsonb, request_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  club boolean := coalesce(content ->> 'as' = 'club', false);
  i public.introductions;
  d public.deals;
  before public.deals;
  s1 public.introduction_sides;
  s2 public.introduction_sides;
  side smallint;
  words text := public._co_line(content ->> 'what');
  reason text := public._co_line(content ->> 'reason');
  money record; dated record;
  sold smallint;
begin
  if me is null then
    return public._in_off('Deal records');
  elsif club and not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to work with deals.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;

  if target is null then
    if not club and not public.has_perm('deals.use') then
      return public._in_off('Deal records');
    elsif deal_save.request_key is null then
      return public._pt_err('key_required', 'Missing request key.');
    end if;
    perform 1 from public.profiles where id = me for no key update;  -- one request of a person at a time
    select * into d from public.deals x where x.created_by = me and x.request_key = deal_save.request_key;
    if found then
      return jsonb_build_object('ok', true, 'id', d.id, 'no', d.no);
    end if;
    select * into i from public.introductions where id = introduction for update;  -- so the two can't record the same deal at the same moment
    select * into s1 from public.introduction_sides s where s.introduction_id = i.id and s.n = 1;
    select * into s2 from public.introduction_sides s where s.introduction_id = i.id and s.n = 2;
    if s1.member_id = me then side := 1; elsif s2.member_id = me then side := 2; end if;
    if i.id is null or (not club and side is null) then
      return public._pt_err('not_found', 'This introduction isn''t there any more.');
    elsif i.met_at is null then
      return public._pt_err('not_met', 'A deal can be recorded after both have said yes to the introduction.');
    elsif s1.member_id is null or s2.member_id is null then
      return public._pt_err('gone', 'One of the two has left the club, so a new deal can''t be recorded.');
    end if;
  else
    select * into d from public.deals where id = target for update;
    if d.member1 = me then side := 1; elsif d.member2 = me then side := 2; end if;
    if d.id is null or (not club and side is null) then
      return public._pt_err('not_found', 'This deal isn''t there any more.');
    elsif d.rev is distinct from seen_rev then
      return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
    elsif d.state = 'cancelled' then
      return public._pt_err('cancelled', 'This record was cancelled.');
    elsif d.invoiced_on is not null then
      return public._pt_err('invoiced', case when club then 'It is marked as invoiced. Take that back first.' else 'The club has closed this record. Please ask the club to correct it.' end);
    elsif not club and d.state = 'confirmed' then
      return public._pt_err('confirmed', 'Both of you confirmed this deal. Please ask the club to correct it.');
    end if;
    select * into i from public.introductions where id = d.introduction_id;
  end if;
  if club then
    if side is not null and not public.is_super_admin() then
      return public._pt_err('own_deal', 'This deal is yours, so someone else must do this for the club.');
    elsif target is not null and (reason is null or char_length(reason) not between 3 and 200) then
      return public._pt_err('bad_reason', 'Say why you correct it. Both members can read it (3 to 200 characters).');
    end if;
    side := null;
  end if;

  if words is null or char_length(words) not between 3 and 120 then
    return public._pt_err('not_valid', 'Say what the deal is for (3 to 120 characters).');
  end if;
  select * into money from public._de_amount(content ->> 'amount', content ->> 'currency');
  if money.problem is not null then return public._pt_err('not_valid', money.problem); end if;
  if money.n <= 0 then return public._pt_err('not_valid', 'The amount must be more than 0.'); end if;
  select * into dated from public._de_day(content ->> 'day');
  if dated.problem is not null then return public._pt_err('not_valid', dated.problem); end if;
  if dated.d < (i.met_at at time zone 'Asia/Singapore')::date then
    return public._pt_err('not_valid', 'The day is before the introduction (' || to_char(i.met_at at time zone 'Asia/Singapore', 'DD Mon YYYY') || '). Only deals after that go here.');
  end if;
  sold := case content ->> 'seller' when '1' then 1 when '2' then 2 when 'me' then side when 'other' then 3 - side end;
  if sold is null then return public._pt_err('not_valid', 'Say who provides it and gets paid.'); end if;

  if exists (select 1 from public.deals x where x.introduction_id = i.id and x.id is distinct from target and x.state <> 'cancelled'
             and x.day = dated.d and x.amount = money.n and x.currency = content ->> 'currency' and lower(x.what) = lower(words)) then
    return public._pt_err('same', 'This deal is recorded already. If it is a second one, say so in "What it is for".');
  end if;

  if target is null then
    if not club and (select count(*) from public.deals x where x.created_by = me and x.created_at > now() - interval '1 day') >= 30 then
      return public._pt_err('too_many', 'That''s a lot of deals for one day. Please try again tomorrow, or ask the club.');
    end if;
    insert into public.deals (introduction_id, member1, member2, name1, name2, card1, card2, what, amount, currency, day, seller, ok1, ok2, created_by, created_side, request_key)
    select i.id, p1.id, p2.id, p1.name, p2.name, p1.member_no, p2.member_no, words, money.n, content ->> 'currency', dated.d, sold,
      coalesce(side = 1, false), coalesce(side = 2, false), me, side, deal_save.request_key
    from public.profiles p1, public.profiles p2 where p1.id = s1.member_id and p2.id = s2.member_id returning * into d;
    perform public._de_log(d, side, 'recorded', public._de_terms(d), null);
  else
    before := d;
    if (d.what, d.amount, d.currency, d.day, d.seller) is not distinct from (words, money.n, content ->> 'currency', dated.d, sold) then
      return public._pt_err('nothing', 'Nothing is changed.');
    end if;
    update public.deals set what = words, amount = money.n, currency = content ->> 'currency', day = dated.d, seller = sold,
      ok1 = coalesce(side = 1, false), ok2 = coalesce(side = 2, false), state = 'waiting', settled = false, confirmed_at = null, note = null, rev = rev + 1,
      commission = null, commission_from = null, commission_basis = null where id = d.id returning * into d;
    perform public._de_log(d, side, 'corrected', public._de_terms(d), reason);
    if before.commission is not null then  -- it was worked out for the earlier version
      perform public._de_log(d, null, 'commission', null, 'Cleared by the correction');
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', d.id, 'no', d.no);
end;
$$;

-- One of the two: confirm (it is right), wrong (it isn't, and why) or cancel (their own record, before both confirmed).
create or replace function public.deal_answer(target uuid, seen_rev integer, decision text, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  d public.deals;
  side smallint;
  agreed boolean;
  words text := public._co_line(reason);
begin
  if me is null then
    return public._in_off('Deal records');
  end if;
  select * into d from public.deals where id = target for update;
  if d.member1 = me then side := 1; agreed := d.ok1; elsif d.member2 = me then side := 2; agreed := d.ok2; end if;
  if side is null then
    return public._pt_err('not_found', 'This deal isn''t there any more.');
  elsif d.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
  elsif d.state = 'cancelled' then
    return public._pt_err('cancelled', 'This record was cancelled.');
  elsif d.state = 'confirmed' then
    return public._pt_err('confirmed', 'This deal is confirmed. Please ask the club to correct it.');
  end if;

  if decision = 'confirm' then
    if agreed then return public._pt_err('nothing', 'You have confirmed it already. The other member hasn''t.'); end if;
    if side = 1 then d.ok1 := true; else d.ok2 := true; end if;
    update public.deals set ok1 = d.ok1, ok2 = d.ok2, note = null, rev = rev + 1, state = case when d.ok1 and d.ok2 then 'confirmed' else 'waiting' end,
      confirmed_at = case when d.ok1 and d.ok2 then now() end where id = d.id returning * into d;
    perform public._de_log(d, side, 'confirmed', null, null);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  if decision = 'wrong' then
    if words is null or char_length(words) not between 3 and 200 then
      return public._pt_err('bad_reason', 'Say what is wrong. The other member and the club can read it (3 to 200 characters).');
    end if;
    update public.deals set ok1 = ok1 and side <> 1, ok2 = ok2 and side <> 2, state = 'wrong', note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, side, 'wrong', null, words);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  if decision = 'cancel' and d.created_side = side then
    update public.deals set state = 'cancelled', note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, side, 'cancelled', null, words);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  return public._pt_err('nothing', 'There is nothing to do for this deal now.');
end;
$$;

create or replace function public.deals_mine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
begin
  if me is null then
    return public._in_off('Deal records');
  end if;
  return jsonb_build_object('ok', true, 'can_record', public.has_perm('deals.use'), 'today', public._rw_today(), 'currencies', public._de_currencies(),
    -- Those a deal can be recorded with.
    'pairs', (select coalesce(jsonb_agg(jsonb_build_object('introduction_id', i.id, 'other', p.name, 'since', (i.met_at at time zone 'Asia/Singapore')::date) order by lower(p.name), i.met_at), '[]'::jsonb)
      from public.introduction_sides mine join public.introductions i on i.id = mine.introduction_id join public.introduction_sides ot on ot.introduction_id = i.id and ot.n = 3 - mine.n
        join public.profiles p on p.id = ot.member_id where mine.member_id = me and i.met_at is not null),
    'deals', (select coalesce(jsonb_agg(public._de_view(d, case when d.member1 = me then 1 else 2 end::smallint)
        order by d.state <> 'waiting' and d.state <> 'wrong', d.day desc, d.no desc), '[]'::jsonb)
      from (select * from public.deals where me in (member1, member2) order by state not in ('waiting', 'wrong'), day desc, no desc limit 200) d));
end;
$$;

-- ---------------------------------------------------------------------------
-- Deals: for staff with deals.manage. Works while the feature is off.
-- ---------------------------------------------------------------------------
-- Every deal with a day in the range (empty: all), and what they add up to, each currency by itself.
create or replace function public.deals_all(from_day date default null, to_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if public._in_me() is null or not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to see deals.');
  end if;
  return jsonb_build_object('ok', true, 'today', public._rw_today(), 'currencies', public._de_currencies(),
    'totals', (select coalesce(jsonb_agg(jsonb_build_object('currency', t.currency, 'confirmed', public._de_text(t.confirmed, t.currency),
        'to_invoice', public._de_text(t.to_invoice, t.currency), 'invoiced', public._de_text(t.invoiced, t.currency)) order by c.sort, t.currency), '[]'::jsonb)
      from (select currency, coalesce(sum(amount) filter (where state = 'confirmed'), 0) as confirmed,
              coalesce(sum(commission) filter (where invoiced_on is null), 0) as to_invoice, coalesce(sum(commission) filter (where invoiced_on is not null), 0) as invoiced
            from public.deals where (from_day is null or day >= from_day) and (to_day is null or day <= to_day) and state <> 'cancelled' group by currency) t
        join public.deal_currencies c on c.code = t.currency),
    'deals', (select coalesce(jsonb_agg(public._de_terms(d) || jsonb_build_object(
        'id', d.id, 'no', d.no, 'rev', d.rev, 'introduction_id', d.introduction_id, 'state', d.state, 'settled', d.settled, 'note', d.note,
        'names', jsonb_build_array(d.name1, d.name2), 'cards', jsonb_build_array(d.card1, d.card2), 'here', jsonb_build_array(d.member1 is not null, d.member2 is not null),
        'ok', jsonb_build_array(d.ok1, d.ok2), 'own', auth.uid() in (d.member1, d.member2), 'confirmed_at', d.confirmed_at,
        'commission', public._de_text(d.commission, d.currency), 'commission_from', d.commission_from, 'commission_basis', d.commission_basis,
        'invoice_no', d.invoice_no, 'invoiced_on', d.invoiced_on,
        'introduced_by', case i.kind when 'asked' then null else coalesce(public._pt_label(i.starter_id), 'Deleted account') end, 'kind', i.kind,
        'introduced_on', (i.met_at at time zone 'Asia/Singapore')::date,
        'history', (select jsonb_agg(jsonb_build_object('at', h.at, 'by', case h.side when 1 then d.name1 when 2 then d.name2 else coalesce(h.by_email, 'The club') end,
                      'action', h.action, 'note', h.note, 'terms', h.terms) order by h.id) from public.deal_changes h where h.deal_id = d.id))
        order by d.day desc, d.no desc), '[]'::jsonb)
      from (select * from public.deals where (from_day is null or day >= from_day) and (to_day is null or day <= to_day) order by day desc, no desc limit 5000) d
        join public.introductions i on i.id = d.introduction_id));
end;
$$;

-- action: settle (confirm for the club, when a member can't or doesn't answer; with a reason), commission (amount, from 1 or 2,
-- basis; an empty amount: not decided), invoiced (invoice_no, day), not_invoiced and cancel (each with a reason).
create or replace function public.deal_manage(target uuid, seen_rev integer, action text, content jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  d public.deals;
  words text := public._co_line(content ->> 'reason');
  basis text := public._co_line(content ->> 'basis');
  no_text text := public._co_line(content ->> 'invoice_no');
  payer smallint := case content ->> 'from' when '1' then 1 when '2' then 2 end;
  money record; dated record;
begin
  if me is null or not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to work with deals.');
  end if;
  select * into d from public.deals where id = target for update;
  if d.id is null then
    return public._pt_err('not_found', 'This deal isn''t there any more.');
  elsif d.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
  elsif me in (d.member1, d.member2) and not public.is_super_admin() then
    return public._pt_err('own_deal', 'This deal is yours, so someone else must do this for the club.');
  elsif action in ('settle', 'not_invoiced', 'cancel') and (words is null or char_length(words) not between 3 and 200) then
    return public._pt_err('bad_reason', 'Say why (3 to 200 characters).');
  end if;

  if action = 'settle' and d.state in ('waiting', 'wrong') then
    update public.deals set state = 'confirmed', settled = true, confirmed_at = now(), note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'settled', null, words);
  elsif action = 'cancel' and d.state <> 'cancelled' and d.invoiced_on is null then
    update public.deals set state = 'cancelled', settled = false, confirmed_at = null, note = words, rev = rev + 1,
      commission = null, commission_from = null, commission_basis = null where id = d.id returning * into d;
    perform public._de_log(d, null, 'cancelled', null, words);
  elsif action = 'commission' and d.state = 'confirmed' and d.invoiced_on is null then
    if char_length(basis) > 200 then return public._pt_err('not_valid', 'Keep the note to 200 characters.'); end if;
    if public._co_line(content ->> 'amount') is null then
      update public.deals set commission = null, commission_from = null, commission_basis = null, rev = rev + 1 where id = d.id returning * into d;
    else
      select * into money from public._de_amount(content ->> 'amount', d.currency);
      if money.problem is not null then return public._pt_err('not_valid', money.problem);
      elsif money.n > d.amount then return public._pt_err('not_valid', 'The commission is more than the deal. Check the amount.');
      elsif money.n > 0 and payer is null then return public._pt_err('not_valid', 'Say who the club invoices.');
      end if;
      update public.deals set commission = money.n, commission_from = case when money.n > 0 then payer end, commission_basis = basis, rev = rev + 1 where id = d.id returning * into d;
    end if;
    perform public._de_log(d, null, 'commission', jsonb_strip_nulls(jsonb_build_object('amount', public._de_text(d.commission, d.currency), 'currency', d.currency,
      'from', case d.commission_from when 1 then d.name1 when 2 then d.name2 end)), basis);
  elsif action = 'invoiced' and d.commission > 0 and d.invoiced_on is null then
    if char_length(no_text) > 40 then return public._pt_err('not_valid', 'Keep the invoice number to 40 characters.'); end if;
    select * into dated from public._de_day(coalesce(nullif(btrim(content ->> 'day'), ''), public._rw_today()::text));
    if dated.problem is not null then return public._pt_err('not_valid', dated.problem);
    elsif dated.d < d.day then return public._pt_err('not_valid', 'The invoice can''t be from before the deal.');
    end if;
    update public.deals set invoice_no = no_text, invoiced_on = dated.d, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'invoiced', jsonb_strip_nulls(jsonb_build_object('invoice_no', no_text, 'day', dated.d)), null);
  elsif action = 'not_invoiced' and d.invoiced_on is not null then
    update public.deals set invoice_no = null, invoiced_on = null, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'not_invoiced', null, words);
  else
    return public._pt_err('nothing', case when d.invoiced_on is not null then 'It is marked as invoiced. Take that back first.' else 'There is nothing to do for this deal now.' end);
  end if;
  return jsonb_build_object('ok', true, 'state', d.state);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._in_me()', 'public._in_off(text)', 'public._in_state(public.introductions)', 'public._in_contact(jsonb)', 'public._in_tells(text)', 'public._in_who(jsonb)',
    'public._de_text(numeric, text)', 'public._de_amount(text, text)', 'public._de_day(text)', 'public._de_terms(public.deals)',
    'public._de_log(public.deals, smallint, text, jsonb, text)', 'public._de_currencies()', 'public._de_view(public.deals, smallint)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.introduction_start(jsonb, jsonb, text, jsonb, uuid)', 'public.introduction_accept(uuid, jsonb)', 'public.introduction_close(uuid, text)',
    'public.introduction_thank(uuid, text)', 'public.introductions_me()', 'public.introductions_mine()', 'public.introductions_all(text)',
    'public.deal_save(uuid, uuid, integer, jsonb, uuid)', 'public.deal_answer(uuid, integer, text, text)', 'public.deals_mine()',
    'public.deals_all(date, date)', 'public.deal_manage(uuid, integer, text, jsonb)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Safety fixes (same as migrations/021_safety_fixes.sql).
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- Two-step login for staff (same as migrations/022_two_step_login.sql).
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- Chat on the server (same as migrations/023_chat.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub — chat on the server (stage 12)
-- (run once in Supabase -> SQL Editor, AFTER 022). Safe to re-run: groups, phones, waiting
-- messages, the switch and the permissions somebody set are kept.
--
-- Each phone is the home of its own messages. The server only passes them on, and drops the
-- words when every phone has them, or after 30 days. docs/chat.md is the plan; the numbers
-- (R1, F3, D11) are the ones there. docs/chat-server.md says what is built and why.
--
-- * chats         one row a group. last_no: the newest number given. dropped_no: up to here some
--                 words are gone, so a phone that has less is missing something.
-- * chat_people   who is in, from which number (from_no), and stay: new at each joining.
-- * chat_phones   the app on one phone. At most two for a person.
-- * chat_got      for each phone and group: everything up to got_no is saved there.
-- * chat_waiting  THE WORDS, only until every phone has them.
-- * chat_facts    who, when, which number, a fingerprint. Never words. 12 months, delete marks as long as the group.
-- * chat_log      what was done to groups and by whom. 12 months.
-- * chat_rate     chat's own speed counter, so writing never stops paying with points.
-- * The tables are closed. Everything goes through the functions below.
-- * Order of locks everywhere: the group's row first, several groups by id, then the speed counter.
--
-- RUN THIS FILE AGAIN after re-running 014, 018 or 019: they put back a list of permission groups or
-- a lock that doesn't know chat. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.chat_settings (
  id       boolean primary key default true check (id),   -- one row
  swept_at timestamptz not null default now()
);
insert into public.chat_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.chats (
  id         uuid primary key,                            -- made by the phone that opens it, so a repeat opens it once
  name       text not null check (char_length(name) between 2 and 40),
  colour     smallint not null default 0 check (colour between 0 and 4),
  who        text not null default 'all' check (who in ('all', 'staff')),   -- who may write
  owner_id   uuid references public.profiles (id) on delete set null,
  last_no    bigint not null default 0,
  dropped_no bigint not null default 0,
  gone_no    bigint not null default 0,                   -- numbers the delete marks
  rev        bigint not null default 1,                   -- goes up when the name, the people or a person's name change
  opened_at  timestamptz not null default now(),
  closed_at  timestamptz
) with (fillfactor = 50);
create index if not exists chats_owner on public.chats (owner_id);

create table if not exists public.chat_people (
  chat_id   uuid not null references public.chats (id) on delete cascade,
  person_id uuid not null references public.profiles (id) on delete cascade,
  stay      uuid not null default gen_random_uuid(),
  from_no   bigint not null default 0,                    -- sees only what is newer
  read_no   bigint not null default 0,
  joined_at timestamptz not null default now(),
  left_at   timestamptz,                                  -- null: in it now
  left_no   bigint,
  left_how  text check (left_how in ('left', 'removed')),
  shut_at   timestamptz,                                  -- not approved any more since then
  primary key (chat_id, person_id)
) with (fillfactor = 70);
create index if not exists chat_people_person on public.chat_people (person_id);

create table if not exists public.chat_phones (
  id         uuid primary key,                            -- a random number the app made and keeps with its messages
  person_id  uuid not null references public.profiles (id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 40),
  session_id uuid,                                        -- the login it uses
  added_at   timestamptz not null default now(),
  seen_at    timestamptz not null default now(),
  out_at     timestamptz                                  -- logged out
) with (fillfactor = 70);
create index if not exists chat_phones_person on public.chat_phones (person_id);

create table if not exists public.chat_got (
  phone_id uuid not null references public.chat_phones (id) on delete cascade,
  chat_id  uuid not null references public.chats (id) on delete cascade,
  got_no   bigint not null default 0,
  primary key (phone_id, chat_id)
) with (fillfactor = 70);
create index if not exists chat_got_chat on public.chat_got (chat_id);

create table if not exists public.chat_waiting (
  chat_id  uuid not null references public.chats (id) on delete cascade,
  no       bigint not null,
  id       uuid not null,
  sender   uuid references public.profiles (id) on delete cascade,
  kind     text not null,                                 -- text, system; later steps add their own
  body     text,                                          -- null: deleted while it waited
  salt     text,                                          -- made by the sender's phone; with it the fingerprint can be checked
  reply_to uuid,                                          -- only the id: the phone shows its own copy (R10)
  data     jsonb,                                         -- for the app, in a system line
  at       timestamptz not null default now(),
  primary key (chat_id, no)
);
create index if not exists chat_waiting_at on public.chat_waiting (at);

create table if not exists public.chat_facts (
  id      uuid primary key,
  chat_id uuid not null references public.chats (id) on delete cascade,
  no      bigint not null,
  sender  uuid,                                           -- stays when the account is gone: a number without a name
  kind    text not null,
  print   text,                                           -- sha256 of id, salt and words
  at      timestamptz not null default now(),
  gone_no bigint,                                         -- the delete mark
  gone_by text check (gone_by in ('sender', 'staff')),
  unique (chat_id, no)
);
create index if not exists chat_facts_gone on public.chat_facts (chat_id, gone_no) where gone_no is not null;
create index if not exists chat_facts_at on public.chat_facts (at);

create table if not exists public.chat_log (
  id      bigint generated always as identity primary key,
  at      timestamptz not null default now(),
  by_id   uuid,
  by_name text,
  chat_id uuid,
  chat    text,                                           -- its name then
  what    text not null,
  person  text,
  note    text
);
create index if not exists chat_log_at on public.chat_log (at);

create table if not exists public.chat_rate (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  minute_at timestamptz not null default now(), minute_n integer not null default 0,
  hour_at   timestamptz not null default now(), hour_n   integer not null default 0,
  acts_at   timestamptz not null default now(), acts_n   integer not null default 0   -- everything but sending
);

do $$
declare t text;
begin
  foreach t in array array['chat_settings', 'chats', 'chat_people', 'chat_phones', 'chat_got', 'chat_waiting', 'chat_facts', 'chat_log', 'chat_rate'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. The switch and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat', 'Chat', 'Nobody can write or receive messages. Chats stay on the phones, and waiting messages wait up to 30 days.', 100)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'companies', 'promos', 'chat', 'settings'));
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.use',         'chat', 'Use chat in the phone app',                                470, true, true, true),
  ('chat.open_groups', 'chat', 'Open chat groups and choose who is in them',               475, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat' where key = 'chat.use';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('chat.use', 'chat.open_groups')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Helpers
-- ---------------------------------------------------------------------------
-- The caller, while their login lives. A login token works up to an hour after its login is ended; chat doesn't.
create or replace function public._chat_me() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.profiles p
  where p.id = (select auth.uid())
    and exists (select 1 from auth.sessions s where s.user_id = p.id and s.id::text = (select auth.jwt()) ->> 'session_id');
$$;

create or replace function public._chat_no(what text default null) returns jsonb
language sql immutable set search_path = '' as $$
  select public._pt_err('not_allowed', coalesce(what, 'Chat isn''t open to you right now.'));
$$;
-- The same words for "doesn't exist" and "not yours".
create or replace function public._chat_unknown() returns jsonb
language sql immutable set search_path = '' as $$ select public._pt_err('not_found', 'This group isn''t there any more.'); $$;

create or replace function public._chat_name(p public.profiles) returns text
language sql immutable set search_path = '' as $$ select coalesce(nullif(p.display_name, ''), p.name); $$;

create or replace function public._chat_ms(t timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from t) * 1000)::bigint; $$;

create or replace function public._chat_print(id uuid, salt text, body text) returns text
language sql immutable set search_path = '' as $$
  select encode(extensions.digest(convert_to(id::text || ':' || salt || ':' || body, 'UTF8'), 'sha256'), 'hex');
$$;

-- 20 messages a minute and 300 an hour; 60 other things a minute.
create or replace function public._chat_fast(person uuid, sends boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare r public.chat_rate;
begin
  insert into public.chat_rate (person_id) values (person) on conflict (person_id) do nothing;
  select * into r from public.chat_rate where person_id = person for update;
  if sends then
    if r.minute_at < now() - interval '1 minute' then r.minute_at := now(); r.minute_n := 0; end if;
    if r.hour_at < now() - interval '1 hour' then r.hour_at := now(); r.hour_n := 0; end if;
    if r.minute_n >= 20 or r.hour_n >= 300 then return true; end if;
    r.minute_n := r.minute_n + 1; r.hour_n := r.hour_n + 1;
  else
    if r.acts_at < now() - interval '1 minute' then r.acts_at := now(); r.acts_n := 0; end if;
    if r.acts_n >= 60 then return true; end if;
    r.acts_n := r.acts_n + 1;
  end if;
  update public.chat_rate set minute_at = r.minute_at, minute_n = r.minute_n, hour_at = r.hour_at, hour_n = r.hour_n, acts_at = r.acts_at, acts_n = r.acts_n
  where person_id = person;
  return false;
end;
$$;

-- "Look now": only the group's id and a number, only to people in it now whose app was here in the last 3 minutes, each on a
-- channel of their own. Supabase keeps these for days, so never words. A lost one does no harm: the next pull catches up.
create or replace function public._chat_signal(p_chat uuid, p_no bigint, also uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then return; end if;
  execute $q$
    select realtime.send(jsonb_build_object('chat', $1, 'no', $2), 'chat', 'inbox:' || w.id, true)
    from (select person_id as id from public.chat_people where chat_id = $1 and left_at is null and shut_at is null union select $3 where $3 is not null) w
    where exists (select 1 from public.chat_phones f where f.person_id = w.id and f.out_at is null and f.seen_at > now() - interval '3 minutes')
  $q$ using p_chat, p_no, also;
end;
$$;

-- Drops what every phone has. Call it with the group's row locked. A phone counts while its person is in the group, for 24 hours
-- after they left (they can undo), and for 90 days after it was last seen.
create or replace function public._chat_trim(p_chat uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  low bigint;
begin
  select min(g.got_no) into low
  from public.chat_got g
  join public.chat_phones f on f.id = g.phone_id and f.out_at is null and f.seen_at > now() - interval '90 days'
  join public.chat_people p on p.chat_id = g.chat_id and p.person_id = f.person_id and (p.left_at is null or p.left_at > now() - interval '24 hours')
  where g.chat_id = p_chat;
  if low is null then select last_no into low from public.chats where id = p_chat; end if;
  delete from public.chat_waiting where chat_id = p_chat and no <= low;
  update public.chats set dropped_no = least(low, last_no) where id = p_chat and dropped_no < least(low, last_no);
end;
$$;

-- Gives the next number and puts an event in the box. The update locks the group's row, so numbers have no gaps and no doubles (R3).
create or replace function public._chat_put(p_chat uuid, p_id uuid, p_sender uuid, p_kind text, p_body text, p_salt text, p_reply uuid, p_data jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare n bigint;
begin
  update public.chats set last_no = last_no + 1 where id = p_chat returning last_no into n;
  insert into public.chat_facts (id, chat_id, no, sender, kind, print) values (p_id, p_chat, n, p_sender, p_kind,
    case when p_salt is not null then public._chat_print(p_id, p_salt, p_body) end);
  insert into public.chat_waiting (chat_id, no, id, sender, kind, body, salt, reply_to, data) values (p_chat, n, p_id, p_sender, p_kind, p_body, p_salt, p_reply, p_data);
  perform public._chat_signal(p_chat, n);
  return n;
end;
$$;

-- A line everybody in the group sees, like "Gallen added Mei", and the same for the club's log.
create or replace function public._chat_line(p_chat uuid, line text, p_data jsonb, what text, person text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if line is not null then
    perform public._chat_put(p_chat, gen_random_uuid(), (select id from public.profiles where id = (select auth.uid())), 'system', line, null, null, p_data);
  end if;
  insert into public.chat_log (by_id, by_name, chat_id, chat, what, person)
  select (select auth.uid()), (select name from public.profiles where id = (select auth.uid())), c.id, c.name, _chat_line.what, _chat_line.person
  from public.chats c where c.id = p_chat;
end;
$$;

-- Puts somebody in, seeing from now on (F2). Their phones start here too. Call it with the group's row locked.
create or replace function public._chat_join(p_chat uuid, person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n bigint := (select last_no from public.chats where id = p_chat);
begin
  insert into public.chat_people (chat_id, person_id, from_no, read_no) values (p_chat, person, n, n)
  on conflict (chat_id, person_id) do update set stay = gen_random_uuid(), from_no = n, read_no = n, joined_at = now(), left_at = null, left_no = null, left_how = null, shut_at = null;
  insert into public.chat_got (phone_id, chat_id, got_no) select f.id, p_chat, n from public.chat_phones f where f.person_id = person and f.out_at is null
  on conflict (phone_id, chat_id) do update set got_no = n;
end;
$$;

-- What somebody else's role may do in chat, by their account and not by how they are logged in (a colleague's code can't be asked here).
create or replace function public._chat_may(person uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(public._perm_lock(r.role, k), (select granted from public.role_permissions x where x.role = r.role and x.perm = k), false)
    from (select case when p.is_developer then 'developer' when p.is_super_admin then 'super_admin' when p.is_admin then 'admin' else 'member' end as role
          from public.profiles p where p.id = person and p.status = 'approved') r), false);
$$;

-- The owner left, lost the role or isn't approved any more: another staff member in the group runs it, the one who is in it longest.
-- With none there, a Super Admin is put in, from now on. A line says so (F9). Call it with the group's row locked.
create or replace function public._chat_next_owner(p_chat uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.chats;
  heir uuid; shown text;
begin
  select * into c from public.chats where id = p_chat;
  select p.id into heir
  from public.profiles p left join public.chat_people m on m.chat_id = p_chat and m.person_id = p.id and m.left_at is null
  where p.is_admin and public._chat_may(p.id, 'chat.open_groups') and p.id is distinct from c.owner_id and (m.person_id is not null or p.is_super_admin)
  order by (m.person_id is null), m.joined_at, p.is_developer, p.registered_at limit 1;
  update public.chats set owner_id = heir, rev = rev + 1 where id = p_chat;
  if heir is null then return; end if;
  if not exists (select 1 from public.chat_people where chat_id = p_chat and person_id = heir and left_at is null) then
    perform public._chat_join(p_chat, heir);
  end if;
  select public._chat_name(p) into shown from public.profiles p where p.id = heir;
  perform public._chat_line(p_chat, shown || ' runs this group now', jsonb_build_object('what', 'owner', 'who', heir), 'owner', shown);
end;
$$;

-- Everything about a group that a phone shows. Never a phone number or an email address.
create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', c.name, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

-- May the caller run this group? Only a group they are in themselves: nobody adds themselves to read along (D2).
create or replace function public._chat_runs(p_chat uuid, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and public.has_perm('chat.use') and public.has_perm('chat.open_groups')
    and exists (select 1 from public.chat_people where chat_id = p_chat and person_id = me and left_at is null);
$$;

-- Three places where step 024 (care and control) adds its own rules: why somebody can't write anywhere right now, what every pull also
-- brings, and what else time takes away. Made only when they are missing, so running this file again never switches those rules off.
do $$
begin
  if to_regprocedure('public._chat_halt(uuid)') is null then
    execute 'create function public._chat_halt(me uuid) returns jsonb language sql stable security definer set search_path = '''' as ''select null::jsonb''';
  end if;
  if to_regprocedure('public._chat_care(uuid)') is null then
    execute 'create function public._chat_care(me uuid) returns jsonb language sql stable security definer set search_path = '''' as ''select null::jsonb''';
  end if;
  if to_regprocedure('public._chat_care_sweep()') is null then
    execute 'create function public._chat_care_sweep() returns void language sql security definer set search_path = '''' as ''select''';
  end if;
end $$;

-- What time takes away. A pull starts it, at most once an hour, so nothing has to be set up in Supabase.
create or replace function public._chat_sweep() returns void
language plpgsql security definer set search_path = '' as $$
declare
  c record;
begin
  perform 1 from public.chat_settings where swept_at < now() - interval '1 hour' for update skip locked;
  if not found then return; end if;
  update public.chat_settings set swept_at = now() where id;
  delete from public.chats where closed_at < now() - interval '30 days';
  for c in select k.id, (select max(w.no) from public.chat_waiting w where w.chat_id = k.id and w.at < now() - interval '30 days') as old
           from public.chats k order by k.id for update of k loop
    if c.old is not null then                                                       -- D11: 30 days, then dropped
      delete from public.chat_waiting where chat_id = c.id and no <= c.old;
      update public.chats set dropped_no = greatest(dropped_no, c.old) where id = c.id;
    end if;
    -- F10: a wrong tap on Reject costs nothing for 7 days.
    delete from public.chat_people where chat_id = c.id and shut_at < now() - interval '7 days';
    if found then update public.chats set rev = rev + 1 where id = c.id; end if;
    perform public._chat_trim(c.id);
  end loop;
  delete from public.chat_phones where greatest(seen_at, out_at) < now() - interval '400 days';
  delete from public.chat_facts where at < now() - interval '12 months' and gone_no is null;   -- D12
  delete from public.chat_log where at < now() - interval '12 months';
  perform public._chat_care_sweep();
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Phones
-- ---------------------------------------------------------------------------
create or replace function public._chat_my_phones(me uuid, this uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'this', f.id = this, 'added', public._chat_ms(f.added_at), 'seen', public._chat_ms(f.seen_at)) order by f.added_at), '[]'::jsonb)
  from public.chat_phones f where f.person_id = me and f.out_at is null and f.seen_at > now() - interval '90 days';
$$;

-- The app calls this at each login and first start. A phone starts empty: from now on (F14).
create or replace function public.chat_phone_add(phone uuid, phone_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  sid uuid := ((select auth.jwt()) ->> 'session_id')::uuid;
  f public.chat_phones;
  shown text := left(coalesce(nullif(trim(regexp_replace(phone_name, '[[:cntrl:]]', '', 'g')), ''), 'Phone'), 40);
  c record;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if phone is null then return public._pt_err('not_valid', 'Missing phone.'); end if;
  -- Wait for the groups first, so that nothing is dropped between here and this phone's own numbers.
  for c in select k.id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.left_at is null order by k.id for update of k loop end loop;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;   -- also: one at a time for a person
  select * into f from public.chat_phones where id = phone;
  if found and f.person_id <> me then return public._pt_err('not_valid', 'This phone belongs to another account.'); end if;
  if f.id is not null and f.out_at is not null and f.session_id = sid then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  end if;
  if f.id is null or f.out_at is not null or f.seen_at < now() - interval '90 days' then
    if (select count(*) from public.chat_phones x where x.person_id = me and x.id <> phone and x.out_at is null and x.seen_at > now() - interval '90 days') >= 2 then
      return public._pt_err('two_phones', 'Chat works on two phones at most. Log one of them out first.') || jsonb_build_object('phones', public._chat_my_phones(me, null));
    end if;
  end if;
  insert into public.chat_phones (id, person_id, name, session_id) values (phone, me, shown, sid)
  on conflict (id) do update set name = shown, session_id = sid, seen_at = now(), out_at = null,
    added_at = case when chat_phones.out_at is null then chat_phones.added_at else now() end;
  insert into public.chat_got (phone_id, chat_id, got_no)
  select phone, k.id, k.last_no from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.left_at is null
  on conflict (phone_id, chat_id) do nothing;
  return jsonb_build_object('ok', true, 'phones', public._chat_my_phones(me, phone));
end;
$$;

-- Logs one of the caller's phones out: this one (its own login ends in the app), or a lost one, whose login ends here at once.
create or replace function public.chat_phone_out(phone uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  f public.chat_phones;
  c record;
begin
  if me is null then return public._chat_no(); end if;
  for c in select k.id from public.chats k join public.chat_got g on g.chat_id = k.id and g.phone_id = phone order by k.id for update of k loop end loop;
  update public.chat_phones set out_at = now() where id = phone and person_id = me and out_at is null returning * into f;
  if not found then return jsonb_build_object('ok', true); end if;
  for c in select chat_id from public.chat_got where phone_id = phone loop perform public._chat_trim(c.chat_id); end loop;
  delete from public.chat_got where phone_id = phone;
  if f.session_id::text is distinct from (select auth.jwt()) ->> 'session_id' then
    delete from auth.sessions where id = f.session_id and user_id = me;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Passing on
-- ---------------------------------------------------------------------------
-- Why this person can't write in this group now, or null.
create or replace function public._chat_why_not(p_chat uuid, me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.chats;
  halt jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into c from public.chats k where k.id = p_chat
    and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me and m.left_at is null);
  if not found then
    if exists (select 1 from public.chat_people m where m.chat_id = p_chat and m.person_id = me) then return public._pt_err('not_in', 'You are not in this group any more.'); end if;
    return public._chat_unknown();
  end if;
  if c.closed_at is not null then return public._pt_err('closed', 'This group is closed.'); end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

-- One message. The phone makes the id and the salt. The same id again gets the first answer (R1, R2).
create or replace function public.chat_push(chat uuid, id uuid, body text, salt text, reply_to uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  no jsonb;
  n bigint;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  select * into old from public.chat_facts f where f.id = chat_push.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if chat_push.id is null or salt is null or salt !~ '^[0-9a-f]{32}$' then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if body is null or trim(body) = '' then return public._pt_err('not_valid', 'Write something first.'); end if;
  if char_length(body) > 2000 then return public._pt_err('not_valid', 'This message is too long (2,000 characters at most).'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  n := public._chat_put(chat, chat_push.id, me, 'text', body, salt, reply_to, null);
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()));
exception when unique_violation then
  return public._pt_err('not_valid', 'This message can''t be sent.');   -- the same id at the same moment in another group
end;
$$;

-- "Everything up to this number is saved on my phone": [{"chat", "stay", "no"}, ...]. Said only after the phone has saved it (P3).
create or replace function public._chat_ack(phone uuid, me uuid, got jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a record;
begin
  for a in
    select k.id, k.last_no, x.no from public.chats k
    join lateral (select max((e ->> 'no')::numeric)::bigint as no, min(e ->> 'stay') as stay
                  from jsonb_array_elements(got) e where e ->> 'chat' = k.id::text and e ->> 'no' ~ '^[0-9]{1,15}$') x on x.no is not null
    join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.stay::text = x.stay
    join public.chat_got g on g.chat_id = k.id and g.phone_id = phone and g.got_no < least(x.no, k.last_no)
    order by k.id for update of k
  loop
    update public.chat_got set got_no = greatest(got_no, least(a.no, a.last_no)) where phone_id = phone and chat_id = a.id;
    perform public._chat_trim(a.id);
  end loop;
end;
$$;
create or replace function public.chat_ack(phone uuid, got jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  elsif jsonb_typeof(got) is distinct from 'array' or jsonb_array_length(got) > 500 then
    return public._pt_err('not_valid', 'Something went wrong. Please try again.');
  end if;
  perform public._chat_ack(phone, me, got);
  return jsonb_build_object('ok', true);
end;
$$;

-- Everything new for this phone, in all its groups, in one call. have: [{"chat", "stay", "no", "gone", "rev"}, ...], the phone's own
-- numbers: they count, not what the server believes, so an older copy of the phone's store catches up by itself.
-- open false: chat is shut for this person. Delete marks still come (R4, F10), so somebody who left or was rejected doesn't keep
-- on showing what was deleted.
create or replace function public.chat_pull(phone uuid, have jsonb default '[]') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  may boolean;
  f public.chat_phones;
  mine jsonb;
  events jsonb;
  marks jsonb;
begin
  select * into f from public.chat_phones x where x.id = phone and x.person_id = me and x.out_at is null;
  if me is null or not found then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  if jsonb_typeof(have) is distinct from 'array' or jsonb_array_length(have) > 500 then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  if f.seen_at < now() - interval '90 days' then
    -- Its place was given up. It goes on from its own numbers, and the gap is shown (R6).
    return public._pt_err('phone_new', 'This phone was away for a long time.');
  end if;
  if f.seen_at < now() - interval '30 seconds' then update public.chat_phones set seen_at = now() where id = phone; end if;
  may := public.has_perm('chat.use');
  if may then
    perform public._chat_sweep();
    perform public._chat_ack(phone, me, have);
  end if;

  -- The groups first: a message that comes in after this line is then never skipped.
  select coalesce(jsonb_agg(g.j order by g.id), '[]'::jsonb) into mine from (
    select k.id, jsonb_build_object('id', k.id, 'stay', m.stay, 'state', case when m.left_at is not null then m.left_how when k.closed_at is not null then 'closed' else 'open' end,
        'last', case when m.left_at is null then k.last_no else m.left_no end, 'read', m.read_no,
        'from', case when h.stay = m.stay::text then greatest(least(h.no, k.last_no), m.from_no) else coalesce(g.got_no, m.from_no) end,
        'missing', m.left_at is null and case when h.stay = m.stay::text then greatest(least(h.no, k.last_no), m.from_no) else coalesce(g.got_no, m.from_no) end < k.dropped_no,
        'gone', case when h.gone is null then k.gone_no else h.gone end,
        'undo', case when m.left_how = 'left' and m.left_at > now() - interval '24 hours' and k.closed_at is null then public._chat_ms(m.left_at + interval '24 hours') end)
      || case when m.left_at is null and may and h.rev is distinct from k.rev then jsonb_build_object('info', public._chat_info(k, me)) else '{}'::jsonb end as j
    from public.chat_people m
    join public.chats k on k.id = m.chat_id
    left join public.chat_got g on g.phone_id = phone and g.chat_id = k.id
    left join lateral (select e ->> 'stay' as stay, (e ->> 'no')::bigint as no, (e ->> 'gone')::bigint as gone, (e ->> 'rev')::bigint as rev
                       from jsonb_array_elements(have) e
                       where e ->> 'chat' = k.id::text and e ->> 'no' ~ '^[0-9]{1,15}$' and e ->> 'gone' ~ '^[0-9]{1,15}$' and coalesce(e ->> 'rev', '0') ~ '^[0-9]{1,15}$' limit 1) h on true
    where m.person_id = me
  ) g;

  if may then
    select coalesce(jsonb_agg(e.j order by e.chat_id, e.no), '[]'::jsonb) into events from (
      select w.chat_id, w.no, jsonb_strip_nulls(jsonb_build_object('chat', w.chat_id, 'no', w.no, 'id', w.id, 'by', w.sender, 'kind', w.kind, 'body', w.body, 'salt', w.salt,
        're', w.reply_to, 'data', w.data, 'at', public._chat_ms(w.at), 'gone', case when w.body is null and w.kind <> 'system' then coalesce(x.gone_by, 'sender') end)) as j
      from jsonb_array_elements(mine) c
      join public.chat_waiting w on w.chat_id = (c ->> 'id')::uuid and w.no > (c ->> 'from')::bigint
      left join public.chat_facts x on x.id = w.id and w.body is null
      where c ->> 'state' in ('open', 'closed')
      order by w.chat_id, w.no limit 101) e;
  else
    events := '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(d.j order by d.chat_id, d.gone_no), '[]'::jsonb) into marks from (
    select x.chat_id, x.gone_no, jsonb_build_object('chat', x.chat_id, 'id', x.id, 'gone', x.gone_no, 'by', x.gone_by) as j
    from jsonb_array_elements(mine) c
    join public.chat_facts x on x.chat_id = (c ->> 'id')::uuid and x.gone_no > (c ->> 'gone')::bigint and x.no <= (c ->> 'last')::bigint
    order by x.chat_id, x.gone_no limit 501) d;

  return jsonb_build_object('ok', true, 'open', may, 'chats', mine,
    'events', case when jsonb_array_length(events) > 100 then events - 100 else events end,
    'gone', case when jsonb_array_length(marks) > 500 then marks - 500 else marks end,
    'more', jsonb_array_length(events) > 100 or jsonb_array_length(marks) > 500,
    'phones', public._chat_my_phones(me, phone), 'at', public._chat_ms(now()), 'care', case when may then public._chat_care(me) end);
end;
$$;

-- Only goes up, and never past what there is (R11). Shared by the person's own phones.
create or replace function public.chat_read(chat uuid, no bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  update public.chat_people m set read_no = least(chat_read.no, k.last_no) from public.chats k
  where k.id = m.chat_id and m.chat_id = chat and m.person_id = me and m.left_at is null and m.read_no < least(chat_read.no, k.last_no);
  return jsonb_build_object('ok', true);
end;
$$;

-- How far everybody has received and read, asked for when a chat is open. got null: no phone with chat yet.
create or replace function public.chat_seen(chat uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_people m where m.chat_id = chat and m.person_id = me and m.left_at is null) then return public._chat_unknown(); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', m.person_id, 'from', m.from_no, 'read', m.read_no,
      'got', (select max(g.got_no) from public.chat_got g join public.chat_phones f on f.id = g.phone_id where f.person_id = m.person_id and g.chat_id = m.chat_id))), '[]'::jsonb)
    from public.chat_people m where m.chat_id = chat and m.left_at is null and m.shut_at is null and m.person_id <> me));
end;
$$;

-- "For everyone", by the person who wrote it, up to 12 months. The words go from the box at once, the mark tells every phone (F5, R4, R5).
create or replace function public._chat_gone(p_id uuid, p_by text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c uuid := (select chat_id from public.chat_facts where id = p_id);
  n bigint;
begin
  update public.chats set gone_no = gone_no + 1 where id = c returning gone_no into n;
  update public.chat_facts set gone_no = n, gone_by = p_by where id = p_id;
  update public.chat_waiting set body = null, salt = null, reply_to = null, data = null where id = p_id and chat_id = c;
  perform public._chat_signal(c, 0);
end;
$$;
create or replace function public.chat_delete(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = chat_delete.id) for update;
  select * into x from public.chat_facts f where f.id = chat_delete.id;
  if not found or x.sender is distinct from me or x.kind = 'system' then return public._pt_err('not_found', 'This message can''t be deleted for everyone any more.'); end if;
  if x.gone_no is not null then return jsonb_build_object('ok', true); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many at once. Please wait a minute.'); end if;
  perform public._chat_gone(x.id, 'sender');
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Groups, for staff
-- ---------------------------------------------------------------------------
create or replace function public._chat_clean_name(t text) returns text
language sql immutable set search_path = '' as $$
  select nullif(trim(regexp_replace(regexp_replace(t, '[[:cntrl:]]|[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]', '', 'g'), '\s+', ' ', 'g')), '');
$$;

-- People to choose from: approved members, 50 at a time. words: part of a name, or the Card ID. element: all of one element.
create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.open_groups')) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

-- Adds people to a group whose row is locked. skip_left: when a whole element is added, whoever left this group before stays out.
create or replace function public._chat_add(p_chat uuid, people uuid[], skip_left boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  names text[] := '{}';
  p record;
  room integer := 50 - (select count(*) from public.chat_people where chat_id = p_chat and left_at is null);
begin
  for p in
    select x.id, public._chat_name(x) as shown from public.profiles x
    left join public.chat_people m on m.chat_id = p_chat and m.person_id = x.id
    where x.id = any (people) and x.status = 'approved' and (m.person_id is null or (m.left_at is not null and not skip_left))
    order by x.registered_at limit 51
  loop
    if cardinality(names) >= room then return public._pt_err('full', 'A group has 50 people at most.'); end if;
    perform public._chat_join(p_chat, p.id);
    names := names || p.shown;
  end loop;
  return jsonb_build_object('ok', true, 'names', to_jsonb(names));
end;
$$;

create or replace function public._chat_names(names jsonb) returns text
language sql immutable set search_path = '' as $$
  select case jsonb_array_length(names) when 1 then names ->> 0 when 2 then (names ->> 0) || ' and ' || (names ->> 1)
    else (names ->> 0) || ', ' || (names ->> 1) || ' and ' || (jsonb_array_length(names) - 2) || ' more' end;
$$;

create or replace function public.chat_open(chat uuid, name text, colour integer, who text, people uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  title text := public._chat_clean_name(name);
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  r jsonb;
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.open_groups')) then return public._chat_no('You can''t open groups right now.'); end if;
  if exists (select 1 from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me where k.id = chat) then
    return jsonb_build_object('ok', true, 'id', chat);                         -- the answer to the first try was lost
  end if;
  if chat is null or title is null or char_length(title) not between 2 and 40 then return public._pt_err('not_valid', 'Give the group a name (2 to 40 characters).'); end if;
  if coalesce(colour, -1) not between 0 and 4 or coalesce(who, '') not in ('all', 'staff') then return public._pt_err('not_valid', 'Choose a colour and who may write.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  begin
    insert into public.chats (id, name, colour, who, owner_id) values (chat, title, colour, who, me);
    perform public._chat_join(chat, me);
    perform public._chat_line(chat, shown || ' opened this group', jsonb_build_object('what', 'opened'), 'opened');
    r := public._chat_add(chat, array_remove(coalesce(people, '{}'), me), false);
    if not (r ->> 'ok')::boolean then raise exception using errcode = 'AC001'; end if;
    if jsonb_array_length(r -> 'names') > 0 then
      perform public._chat_line(chat, shown || ' added ' || public._chat_names(r -> 'names'), jsonb_build_object('what', 'added'), 'added', (select string_agg(v, ', ') from jsonb_array_elements_text(r -> 'names') v));
    end if;
  exception when sqlstate 'AC001' then return r;                                -- too many people: nothing of the group stays
    when unique_violation then return public._chat_unknown();
  end;
  return jsonb_build_object('ok', true, 'id', chat);
end;
$$;

create or replace function public.chat_edit(chat uuid, name text, colour integer, who text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  title text := public._chat_clean_name(name);
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  c public.chats;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  if title is null or char_length(title) not between 2 and 40 then return public._pt_err('not_valid', 'Give the group a name (2 to 40 characters).'); end if;
  if coalesce(colour, -1) not between 0 and 4 or coalesce(who, '') not in ('all', 'staff') then return public._pt_err('not_valid', 'Choose a colour and who may write.'); end if;
  select * into c from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if c.closed_at is not null then return public._pt_err('closed', 'This group is closed.'); end if;
  if c.name <> title and public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  update public.chats k set name = title, colour = chat_edit.colour, who = chat_edit.who, rev = rev + 1 where k.id = chat;
  if c.name <> title then perform public._chat_line(chat, shown || ' named this group "' || title || '"', jsonb_build_object('what', 'named'), 'named', title); end if;
  if c.who <> chat_edit.who then
    perform public._chat_line(chat, case chat_edit.who when 'staff' then 'Only staff can write now' else 'Everyone can write now' end, jsonb_build_object('what', 'who'), 'who may write: ' || chat_edit.who);
  end if;
  if c.name = title and c.who = chat_edit.who then perform public._chat_signal(chat, 0); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- people by hand, or everybody of one element once (F1).
create or replace function public.chat_add(chat uuid, people uuid[], element text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  r jsonb;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null for update;
  if not found then return public._pt_err('closed', 'This group is closed.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if element is not null then
    people := array(select p.id from public.profiles p where p.status = 'approved' and p.membership_type::text = element and not p.is_super_admin
      and not exists (select 1 from public.chat_people m where m.chat_id = chat_add.chat and m.person_id = p.id));
  end if;
  begin
    r := public._chat_add(chat, coalesce(people, '{}'), element is not null);
    if not (r ->> 'ok')::boolean then raise exception using errcode = 'AC001'; end if;
  exception when sqlstate 'AC001' then return r;
  end;
  if jsonb_array_length(r -> 'names') > 0 then
    update public.chats k set rev = rev + 1 where k.id = chat;
    perform public._chat_line(chat, shown || ' added ' || public._chat_names(r -> 'names'), jsonb_build_object('what', 'added'), 'added', (select string_agg(v, ', ') from jsonb_array_elements_text(r -> 'names') v));
  end if;
  return jsonb_build_object('ok', true, 'added', jsonb_array_length(r -> 'names'));
end;
$$;

-- Out of a group: by staff, or by the person themselves (F8). What their phones have stays there; nothing more arrives.
create or replace function public._chat_out(p_chat uuid, person uuid, how text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  shown text := (select public._chat_name(p) from public.profiles p where p.id = person);
  by_name text := (select public._chat_name(p) from public.profiles p where p.id = (select auth.uid()));
begin
  update public.chat_people m set left_at = now(), left_how = how, left_no = k.last_no from public.chats k
  where k.id = m.chat_id and m.chat_id = p_chat and m.person_id = person and m.left_at is null;
  if not found then return; end if;
  update public.chats set rev = rev + 1 where id = p_chat;
  perform public._chat_line(p_chat, case how when 'left' then shown || ' left' else by_name || ' removed ' || shown end, jsonb_build_object('what', how, 'who', person), how, shown);
  if (select owner_id from public.chats where id = p_chat) = person then perform public._chat_next_owner(p_chat); end if;
  perform public._chat_signal(p_chat, 0, person);                              -- their app closes the group at once
end;
$$;
create or replace function public.chat_remove(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  if person = me then return public._pt_err('self', 'Use Leave group for yourself.'); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  perform public._chat_out(chat, person, 'removed');
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_leave(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  if not found then return public._chat_unknown(); end if;
  perform public._chat_out(chat, me, 'left');
  return jsonb_build_object('ok', true);
end;
$$;
-- Within 24 hours: back in as if nothing happened. Whoever left does it themselves, whoever was removed is put back by staff.
create or replace function public.chat_undo(chat uuid, person uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  target uuid := coalesce(person, me);
  shown text;
begin
  if me is null or not public.has_perm('chat.use') or (target <> me and not coalesce(public._chat_runs(chat, me), false)) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = target) for update;
  if not found then return public._chat_unknown(); end if;
  if (select count(*) from public.chat_people m where m.chat_id = chat and m.left_at is null) >= 50 then return public._pt_err('full', 'A group has 50 people at most.'); end if;
  update public.chat_people m set left_at = null, left_how = null, left_no = null
  where m.chat_id = chat and m.person_id = target and m.left_at > now() - interval '24 hours' and m.left_how = case when target = me then 'left' else 'removed' end;
  if not found then return public._pt_err('too_late', 'This can''t be undone any more.'); end if;
  select public._chat_name(p) into shown from public.profiles p where p.id = target;
  update public.chats k set rev = rev + 1 where k.id = chat;
  perform public._chat_line(chat, shown || ' is back', jsonb_build_object('what', 'back', 'who', target), 'back', shown);
  return jsonb_build_object('ok', true);
end;
$$;
-- The owner gives the group to another staff member in it.
create or replace function public.chat_hand_over(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null for update;
  if not found then return public._pt_err('closed', 'This group is closed.'); end if;
  if not public._chat_may(person, 'chat.open_groups') or not exists (select 1 from public.chat_people m where m.chat_id = chat and m.person_id = person and m.left_at is null) then
    return public._pt_err('not_valid', 'Choose a staff member who is in this group.');
  end if;
  update public.chats k set owner_id = person, rev = rev + 1 where k.id = chat and k.owner_id is distinct from person;
  if found then
    select public._chat_name(p) into shown from public.profiles p where p.id = person;
    perform public._chat_line(chat, shown || ' runs this group now', jsonb_build_object('what', 'owner', 'who', person), 'owner', shown);
  end if;
  return jsonb_build_object('ok', true);
end;
$$;
-- Closed: nobody writes, and it can be opened again for 30 days (F12).
create or replace function public.chat_close(chat uuid, shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
begin
  if shut is null or not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  update public.chats k set closed_at = case when shut then now() end, rev = rev + 1 where k.id = chat and (k.closed_at is null) = shut;
  if found then
    perform public._chat_line(chat, shown || case when shut then ' closed this group' else ' opened this group again' end, jsonb_build_object('what', case when shut then 'closed' else 'reopened' end), case when shut then 'closed' else 'reopened' end);
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. What happens to members elsewhere counts in chat too
-- ---------------------------------------------------------------------------
create or replace function public._chat_person_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  if old.status = 'approved' and new.status <> 'approved' then
    update public.chat_people set shut_at = now() where person_id = new.id and left_at is null;
  elsif old.status <> 'approved' and new.status = 'approved' then
    update public.chat_people set shut_at = null where person_id = new.id;
  end if;
  for c in select k.id, k.owner_id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = new.id and m.left_at is null order by k.id for update of k loop
    update public.chats set rev = rev + 1 where id = c.id;
    if c.owner_id = new.id and not public._is_staff_account(new.id) then perform public._chat_next_owner(c.id); end if;
    perform public._chat_signal(c.id, 0);
  end loop;
  return null;
end;
$$;
drop trigger if exists chat_person_changed on public.profiles;
create trigger chat_person_changed after update on public.profiles for each row
  when ((old.name, old.display_name, old.status, old.is_admin, old.is_super_admin, old.membership_type, old.member_no)
     is distinct from (new.name, new.display_name, new.status, new.is_admin, new.is_super_admin, new.membership_type, new.member_no))
  execute function public._chat_person_changed();

-- An account is deleted: phones show "Former member" for them from then on (F11). Their words still waiting go with them.
create or replace function public._chat_person_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  for c in select k.id, k.owner_id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = old.id order by k.id for update of k loop
    perform public._chat_put(c.id, gen_random_uuid(), null, 'system', null, null, null, jsonb_build_object('what', 'former', 'who', old.id));
    update public.chats set rev = rev + 1 where id = c.id;
    if c.owner_id = old.id then perform public._chat_next_owner(c.id); end if;
  end loop;
  return old;
end;
$$;
drop trigger if exists chat_person_gone on public.profiles;
create trigger chat_person_gone before delete on public.profiles for each row execute function public._chat_person_gone();

-- ---------------------------------------------------------------------------
-- 8. Who may call what, and who may listen
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
  foreach f in array array['chat_phone_add(uuid, text)', 'chat_phone_out(uuid)', 'chat_push(uuid, uuid, text, text, uuid)', 'chat_ack(uuid, jsonb)', 'chat_pull(uuid, jsonb)',
    'chat_read(uuid, bigint)', 'chat_seen(uuid)', 'chat_delete(uuid)', 'chat_people_find(text, text, text)', 'chat_open(uuid, text, integer, text, uuid[])',
    'chat_edit(uuid, text, integer, text)', 'chat_add(uuid, uuid[], text)', 'chat_remove(uuid, uuid)', 'chat_leave(uuid)', 'chat_undo(uuid, uuid)',
    'chat_hand_over(uuid, uuid)', 'chat_close(uuid, boolean)'] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- Each person hears only their own channel, and nobody may send on any.
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "chat: only my own inbox" on realtime.messages';
    execute $p$create policy "chat: only my own inbox" on realtime.messages for select to authenticated
      using (realtime.messages.extension = 'broadcast' and (select realtime.topic()) = 'inbox:' || (select auth.uid()))$p$;
  end if;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Care and control for chat (same as migrations/024_chat_care.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub — care and control for chat (stage 15)
-- (run once in Supabase -> SQL Editor, AFTER 023). Safe to re-run: reports, stops, blocks,
-- the chat rules and the contact somebody wrote are kept.
--
-- docs/chat.md is the plan (F5, F6, F11, F12), docs/chat-care.md says what is built and why.
--
-- * chat_reports  what a member reported: the message and up to 5 before and after it, sent by the
--                 REPORTER'S phone, because the server has no words (D13). Each one is checked against the
--                 fingerprint the server kept. The words go 90 days after the report is closed.
-- * chat_stops    who can't write in chat, until when, and why.
-- * chat_blocks   whose messages somebody doesn't want to see. Their phone hides them.
-- * chat_agreed   who said yes to which version of the chat rules.
-- * chat_settings gets: the pause for everybody, the chat rules with their own switch, the contact.
-- * Who may handle a report depends on whom it is about, as they were then AND as they are now: a member -> all staff
--   with the permission, an admin -> Super Admins, a Super Admin -> the Developer, the Developer -> Super Admins.
-- * Every look at a report, every removal, stop and pause is in chat_log.
--
-- RUN 024 AGAIN after the undo of 024. Running 023 again changes nothing here.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.chat_reports (
  id          uuid primary key,                           -- made by the phone, so a repeat is one report
  at          timestamptz not null default now(),
  by_id       uuid references public.profiles (id) on delete set null,
  chat_id     uuid not null,
  chat        text not null,                              -- its name then
  message_id  uuid not null,
  sender      uuid,
  rank        smallint not null,                          -- what the sender was then: 0 member, 1 admin, 2 Super Admin, 3 Developer
  shown       text, registered text, card bigint,         -- the sender's names then
  reason      text not null check (reason in ('rude', 'spam', 'unsuitable', 'other')),
  note        text,
  items       jsonb,                                      -- the words; null 90 days after closing
  closed_at   timestamptz, closed_by uuid, closed_name text,
  outcome     text
);
create index if not exists chat_reports_at on public.chat_reports (at);
create index if not exists chat_reports_by on public.chat_reports (by_id);
create index if not exists chat_reports_message on public.chat_reports (message_id);

create table if not exists public.chat_stops (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  until     timestamptz,                                  -- null: until somebody lifts it
  reason    text not null,
  by_id     uuid, by_name text,
  at        timestamptz not null default now()
);
create table if not exists public.chat_blocks (
  person_id uuid not null references public.profiles (id) on delete cascade,
  blocked   uuid not null references public.profiles (id) on delete cascade,
  at        timestamptz not null default now(),
  primary key (person_id, blocked)
);
create index if not exists chat_blocks_blocked on public.chat_blocks (blocked);
create table if not exists public.chat_agreed (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  rev       integer not null,
  at        timestamptz not null default now()
);

alter table public.chat_log      add column if not exists about       smallint;
alter table public.chat_settings add column if not exists paused_at   timestamptz;
alter table public.chat_settings add column if not exists paused_name text;
alter table public.chat_settings add column if not exists rules_on    boolean not null default true;
alter table public.chat_settings add column if not exists rules_rev   integer not null default 1;
alter table public.chat_settings add column if not exists contact     text;
alter table public.chat_settings add column if not exists rules       text not null default
'1. Be kind. No insults, threats or hate.
2. No spam, scams or chain messages.
3. Share only what is yours to share. Nothing private about somebody else.
4. Never give anybody your password or points PIN. The club never asks for them.
5. Anybody can report a message. The club then sees it with a few messages around it, and may remove it or stop somebody from writing.';

do $$
declare t text;
begin
  foreach t in array array['chat_reports', 'chat_stops', 'chat_blocks', 'chat_agreed'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Two more permissions
-- ---------------------------------------------------------------------------
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.moderate', 'chat', 'Handle chat reports, remove messages and stop somebody from writing', 480, true, true, false),
  ('chat.settings', 'chat', 'Change the chat rules and the contact, and pause all chat',          485, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin, default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('chat.moderate', 'chat.settings')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Helpers
-- ---------------------------------------------------------------------------
-- 0 member, 1 admin, 2 Super Admin, 3 Developer, by their account. Null: no such account.
create or replace function public._chat_rank(person uuid) returns smallint
language sql stable security definer set search_path = '' as $$
  select (case when not p.is_admin then 0 when p.is_developer and p.is_super_admin then 3 when p.is_super_admin then 2 else 1 end)::smallint
  from public.profiles p where p.id = person;
$$;

-- May this person, as they are logged in now, judge what somebody of that rank did? Never about themselves.
create or replace function public._chat_judges(me uuid, about uuid, about_rank integer) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and about is distinct from me and public.has_perm('chat.moderate') and case coalesce(about_rank, 0)
    when 0 then coalesce(public.my_role(), 'member') <> 'member'
    when 2 then public.my_role() = 'developer'
    else public.my_role() in ('super_admin', 'developer') end;            -- an admin, or the Developer
$$;
create or replace function public._chat_sees(r public.chat_reports, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_judges(me, r.sender, r.rank) and public._chat_judges(me, r.sender, coalesce(public._chat_rank(r.sender), 0));
$$;

-- p_about: the rank of the person it is about, so that nobody reads in the log that they were reported.
create or replace function public._chat_note(what text, person text, note text, p_about integer default null, p_chat uuid default null, p_chat_name text default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.chat_log (by_id, by_name, chat_id, chat, what, person, note, about)
  select (select auth.uid()), (select name from public.profiles where id = (select auth.uid())), p_chat, coalesce(p_chat_name, (select name from public.chats where id = p_chat)), what, person, note, p_about;
$$;

-- Everybody's phone looks at once, for a pause or new rules.
create or replace function public._chat_ring_all() returns void
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  for c in select id from public.chats where closed_at is null loop perform public._chat_signal(c.id, 0); end loop;
end;
$$;

-- "3 January 2027", in the club's time.
create or replace function public._chat_day(t timestamptz) returns text
language sql stable set search_path = '' as $$ select to_char(t at time zone 'Asia/Singapore', 'FMDD FMMonth YYYY'); $$;

-- The three places step 023 left open for this step.
-- Why this person can't write anywhere in chat right now, or null.
create or replace function public._chat_halt(me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  s public.chat_settings;
  x public.chat_stops;
begin
  select * into s from public.chat_settings where id;
  if s.paused_at is not null then return public._pt_err('paused', 'Chat is paused by the club.'); end if;
  select * into x from public.chat_stops where person_id = me and (until is null or until > now());
  if found then
    return public._pt_err('stopped', case when x.until is null then 'The club stopped you from writing in chat.'
      else 'The club stopped you from writing in chat until ' || public._chat_day(x.until) || '.' end);
  end if;
  if s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then
    return public._pt_err('rules', 'Read the chat rules before you write.');
  end if;
  return null;
end;
$$;

-- What a phone also learns with every pull.
create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;

create or replace function public._chat_care_sweep() returns void
language sql security definer set search_path = '' as $$
  update public.chat_reports set items = null, note = null where items is not null and closed_at < now() - interval '90 days';
  delete from public.chat_reports where closed_at < now() - interval '12 months';
  delete from public.chat_stops where until < now();
$$;

-- ---------------------------------------------------------------------------
-- 4. For every member: report, block, the rules
-- ---------------------------------------------------------------------------
-- items: [{"id", "body", "salt"}, ...] from the reporter's phone. Who wrote each one, and when, is what the server knows, not what
-- the phone says. match: the words are the ones that were sent. false: they aren't. null: can't be confirmed.
create or replace function public.chat_report(id uuid, chat uuid, message uuid, reason text, note text, items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  mine public.chat_people;
  f public.chat_facts;
  p public.profiles;
  kept jsonb;
  words text := left(public._chat_clean_name(note), 300);
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if exists (select 1 from public.chat_reports r where r.id = chat_report.id) then
    if exists (select 1 from public.chat_reports r where r.id = chat_report.id and r.by_id = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This report can''t be sent.');
  end if;
  select * into mine from public.chat_people m where m.chat_id = chat and m.person_id = me;
  if not found then return public._chat_unknown(); end if;
  if coalesce(reason, '') not in ('rude', 'spam', 'unsuitable', 'other') then return public._pt_err('not_valid', 'Pick a reason.'); end if;
  if chat_report.id is null or jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 11 then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;
  select * into f from public.chat_facts x where x.id = message and x.chat_id = chat and x.kind <> 'system';
  if not found then return public._pt_err('not_found', 'This message is too old to report.'); end if;
  if f.sender is not distinct from me then return public._pt_err('not_valid', 'This is your own message.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if (select count(*) from public.chat_reports r where r.by_id = me and r.at > now() - interval '24 hours') >= 10 then
    return public._pt_err('too_fast', 'You can send 10 reports a day. Please contact the club.');
  end if;
  if exists (select 1 from public.chat_reports r where r.by_id = me and r.message_id = message and r.closed_at is null) then return jsonb_build_object('ok', true); end if;

  -- Only messages this person could see: from their time in the group, or proven by its secret part (they were in it before, and joined again).
  with given as (
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body) end as match
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between 1 and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at)) order by s.no) into kept
  from seen s where s.n <= 5;
  if not coalesce(kept @> jsonb_build_array(jsonb_build_object('id', message)), false) then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;

  select * into p from public.profiles x where x.id = f.sender;
  insert into public.chat_reports (id, by_id, chat_id, chat, message_id, sender, rank, shown, registered, card, reason, note, items)
  values (chat_report.id, me, f.chat_id, (select k.name from public.chats k where k.id = f.chat_id), message, f.sender, coalesce(public._chat_rank(f.sender), 0),
    coalesce(public._chat_name(p), 'Former member'), p.name, p.member_no, chat_report.reason, nullif(words, ''), kept);
  return jsonb_build_object('ok', true);
end;
$$;

-- Hides somebody's messages on my phones. They aren't told. Staff can't be blocked: their messages are the club's.
create or replace function public.chat_block(person uuid, hide boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if hide then
    if person = me or public._chat_rank(person) is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
    -- The same answer for everybody I share no group with, so nobody can find out who exists.
    if not exists (select 1 from public.chat_people a join public.chat_people b on b.chat_id = a.chat_id where a.person_id = me and b.person_id = chat_block.person) then return public._pt_err('not_valid', 'Choose a member.'); end if;
    if public._is_staff_account(person) then return public._pt_err('not_valid', 'Staff can''t be blocked. You can report a message, or leave the group.'); end if;
    insert into public.chat_blocks (person_id, blocked) values (me, person) on conflict do nothing;
  else
    delete from public.chat_blocks b where b.person_id = me and b.blocked = person;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.chat_agree(rev integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if chat_agree.rev is distinct from (select s.rules_rev from public.chat_settings s where s.id) then
    return public._pt_err('changed', 'The rules have just changed. Please read them again.');
  end if;
  insert into public.chat_agreed (person_id, rev) values (me, chat_agree.rev) on conflict (person_id) do update set rev = excluded.rev, at = now() where chat_agreed.rev < excluded.rev;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. For staff: reports, removing, stopping
-- ---------------------------------------------------------------------------
-- The number for the menu.
create or replace function public.chat_care_me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true, 'reports', case when public.has_perm('chat.moderate') then
    (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, public._chat_me())) else 0 end);
$$;

create or replace function public.chat_reports_list(closed boolean default false, before timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  return jsonb_build_object('ok', true, 'reports', (select coalesce(jsonb_agg(q.j order by q.k), '[]'::jsonb) from (
    select jsonb_build_object('id', r.id, 'at', public._chat_ms(r.at), 'chat', r.chat, 'reason', r.reason, 'shown', r.shown, 'registered', r.registered, 'card', r.card,
        'late', r.closed_at is null and r.at < now() - interval '14 days', 'closed', public._chat_ms(r.closed_at), 'closed_by', r.closed_name, 'outcome', r.outcome,
        'cursor', coalesce(r.closed_at, r.at),
        'same', (select count(*) - 1 from public.chat_reports o where o.message_id = r.message_id)) as j,
      row_number() over (order by case when closed then r.closed_at end desc, r.at) as k                       -- open ones: the oldest first
    from public.chat_reports r
    where (r.closed_at is not null) = closed and public._chat_sees(r, me) and (before is null or case when closed then r.closed_at < before else r.at > before end)
    order by k limit 50) q));
end;
$$;

-- One report with its words. Each look is in the log, with who looked.
create or replace function public.chat_report_open(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  select * into r from public.chat_reports x where x.id = chat_report_open.id;
  -- The same answer for a report that isn't there and one about somebody above: an admin learns nothing about it.
  if not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  perform public._chat_note('report opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true, 'id', r.id, 'at', public._chat_ms(r.at), 'chat', r.chat, 'reason', r.reason, 'note', r.note, 'message', r.message_id,
    'shown', r.shown, 'registered', r.registered, 'card', r.card, 'person', case when public._chat_rank(r.sender) is not null then r.sender end,
    'closed', public._chat_ms(r.closed_at), 'closed_by', r.closed_name, 'outcome', r.outcome,
    'gone', exists (select 1 from public.chat_facts f where f.id = r.message_id and f.gone_no is not null),
    'stopped', (select jsonb_build_object('until', public._chat_ms(s.until), 'reason', s.reason) from public.chat_stops s where s.person_id = r.sender and (s.until is null or s.until > now())),
    'may_name', public.my_role() in ('super_admin', 'developer') and r.by_id is not null,
    'items', (select jsonb_agg(i.e || jsonb_build_object('shown', coalesce(public._chat_name(p), 'Former member'), 'registered', p.name) order by i.n)
              from jsonb_array_elements(r.items) with ordinality i(e, n) left join public.profiles p on p.id = (i.e ->> 'by')::uuid));
end;
$$;

-- Who reported: only a Super Admin or the Developer, and it is in the log.
create or replace function public.chat_report_name(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
begin
  select * into r from public.chat_reports x where x.id = chat_report_name.id;
  if me is null or not found or not public._chat_sees(r, me) or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._pt_err('not_allowed', 'Only a Super Admin can see who reported.'); end if;
  if r.by_id is null then return public._pt_err('not_found', 'This person''s account is gone.'); end if;
  perform public._chat_note('who reported was opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return (select jsonb_build_object('ok', true, 'name', p.name, 'card', p.member_no) from public.profiles p where p.id = r.by_id);
end;
$$;

create or replace function public.chat_report_close(id uuid, outcome text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  words text := left(public._chat_clean_name(outcome), 200);
begin
  select * into r from public.chat_reports x where x.id = chat_report_close.id for update;
  if me is null or not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Write in a few words what was done.'); end if;
  if r.closed_at is not null then return jsonb_build_object('ok', true); end if;
  update public.chat_reports x set closed_at = now(), closed_by = me, closed_name = (select p.name from public.profiles p where p.id = me), outcome = words where x.id = r.id;
  perform public._chat_note('report closed', r.registered, words, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true);
end;
$$;

-- Removes one message from the group on every phone. Staff can do it in a group they are in, or when it was reported to them.
create or replace function public.chat_message_remove(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t remove messages.'); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = chat_message_remove.id) for update;
  select * into x from public.chat_facts f where f.id = chat_message_remove.id and f.kind <> 'system';
  if not found or not (exists (select 1 from public.chat_people m where m.chat_id = x.chat_id and m.person_id = me and m.left_at is null)
      or exists (select 1 from public.chat_reports r where r.message_id = x.id and public._chat_sees(r, me))) then
    return public._pt_err('not_found', 'This message can''t be removed any more.');
  end if;
  if not public._chat_judges(me, x.sender, coalesce(public._chat_rank(x.sender), 0)) then return public._pt_err('not_allowed', 'You can''t remove a message of this person. Ask a Super Admin.'); end if;
  if x.gone_no is not null then return jsonb_build_object('ok', true); end if;
  perform public._chat_gone(x.id, 'staff');
  perform public._chat_note('message removed', (select p.name from public.profiles p where p.id = x.sender), null, public._chat_rank(x.sender), x.chat_id);
  return jsonb_build_object('ok', true);
end;
$$;

-- They can read, and write nowhere. days null: until somebody lifts it.
create or replace function public.chat_stop(person uuid, days integer, reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  words text := left(public._chat_clean_name(reason), 200);
  end_at timestamptz := case when days is not null then now() + make_interval(days => least(greatest(days, 1), 365)) end;
  who text := (select p.name from public.profiles p where p.id = person);
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t stop anybody.'); end if;
  if who is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
  if public._chat_rank(person) = 3 or not public._chat_judges(me, person, public._chat_rank(person)) then return public._pt_err('not_allowed', 'You can''t stop this person. Ask a Super Admin.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  insert into public.chat_stops (person_id, until, reason, by_id, by_name) values (person, end_at, words, me, (select p.name from public.profiles p where p.id = me))
  on conflict (person_id) do update set until = excluded.until, reason = excluded.reason, by_id = excluded.by_id, by_name = excluded.by_name, at = now();
  perform public._chat_note('stopped ' || case when end_at is null then 'until it is lifted' else 'until ' || public._chat_day(end_at) end, who, words, public._chat_rank(person));
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_unstop(person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t do this.'); end if;
  if not public._chat_judges(me, person, coalesce(public._chat_rank(person), 0)) then return public._pt_err('not_allowed', 'You can''t do this for this person. Ask a Super Admin.'); end if;
  delete from public.chat_stops s where s.person_id = person;
  if found then perform public._chat_note('may write again', (select p.name from public.profiles p where p.id = person), null, public._chat_rank(person)); end if;
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_stops_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'stops', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'shown', public._chat_name(p), 'card', p.member_no,
      'until', public._chat_ms(s.until), 'reason', s.reason, 'by', s.by_name, 'at', public._chat_ms(s.at), 'mine', public._chat_judges(me, p.id, public._chat_rank(p.id))) order by s.at desc), '[]'::jsonb)
    from public.chat_stops s join public.profiles p on p.id = s.person_id where s.until is null or s.until > now()));
end;
$$;

-- Everything this person wrote, in every group, on every phone (F11). For a serious case, or when somebody asks to be erased.
-- Reaches back 12 months: the server knows no older messages.
create or replace function public.chat_wipe(person uuid, reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  words text := left(public._chat_clean_name(reason), 200);
  who text := (select p.name from public.profiles p where p.id = person);
  c record; n bigint; total bigint := 0;
begin
  if me is null or not public.has_perm('chat.moderate') or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._chat_no('Only a Super Admin can do this.'); end if;
  if who is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
  if public._chat_rank(person) > 0 and not public._chat_judges(me, person, public._chat_rank(person)) then return public._pt_err('not_allowed', 'You can''t do this for this person.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  for c in select k.id from public.chats k where exists (select 1 from public.chat_facts f where f.chat_id = k.id and f.sender = person and f.kind <> 'system' and f.gone_no is null) order by k.id for update of k loop
    with m as (select f.id, row_number() over (order by f.no) as rn from public.chat_facts f where f.chat_id = c.id and f.sender = person and f.kind <> 'system' and f.gone_no is null)
    update public.chat_facts f set gone_no = k.gone_no + m.rn, gone_by = 'staff' from m, public.chats k where f.id = m.id and k.id = c.id;
    get diagnostics n = row_count;
    update public.chats k set gone_no = k.gone_no + n where k.id = c.id;
    update public.chat_waiting w set body = null, salt = null, reply_to = null, data = null where w.chat_id = c.id and w.sender = person and w.kind <> 'system';
    perform public._chat_signal(c.id, 0);
    total := total + n;
  end loop;
  perform public._chat_note('all messages removed (' || total || ')', who, words, public._chat_rank(person));
  return jsonb_build_object('ok', true, 'removed', total);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. For staff: groups, settings, the log
-- ---------------------------------------------------------------------------
-- Every group, without a word of what is written in it (D2): staff see that a group exists and who runs it.
create or replace function public.chat_groups_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not (public.has_perm('chat.moderate') or public.has_perm('chat.open_groups')) then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'may_close', public.has_perm('chat.settings'), 'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'who', k.who,
      'opened', public._chat_ms(k.opened_at), 'closed', public._chat_ms(k.closed_at), 'last', (select public._chat_ms(max(f.at)) from public.chat_facts f where f.chat_id = k.id and f.kind <> 'system'),
      'owner', (select p.name from public.profiles p where p.id = k.owner_id),
      'people', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = k.id and m.left_at is null)) order by k.closed_at nulls first, k.name), '[]'::jsonb)
    from public.chats k));
end;
$$;

-- Closes a group from outside, for when nobody who runs it is around.
create or replace function public.chat_shut(chat uuid, shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t do this.'); end if;
  if chat_shut.shut is null then return public._chat_unknown(); end if;
  update public.chats k set closed_at = case when chat_shut.shut then now() end, rev = rev + 1 where k.id = chat_shut.chat and (k.closed_at is null) = chat_shut.shut;
  if found then
    perform public._chat_line(chat_shut.chat, case when chat_shut.shut then 'The club closed this group' else 'The club opened this group again' end,
      jsonb_build_object('what', case when chat_shut.shut then 'closed' else 'reopened' end), case when chat_shut.shut then 'closed' else 'reopened' end);
  elsif not exists (select 1 from public.chats k where k.id = chat_shut.chat) then return public._chat_unknown();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.chat_settings_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'paused', public._chat_ms(s.paused_at), 'paused_by', s.paused_name, 'rules_on', s.rules_on, 'rules', s.rules, 'rev', s.rules_rev, 'contact', s.contact)
    from public.chat_settings s where s.id);
end;
$$;

-- again: everybody has to say yes once more, for a change that matters. A small correction doesn't ask.
create or replace function public.chat_settings_set(rules_on boolean, rules text, contact text, again boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t text := trim(regexp_replace(coalesce(rules, ''), '[\u0001-\u0008\u000b\u000c\u000d-\u001f\u007f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]', '', 'g'));
  c text := left(public._chat_clean_name(contact), 200);
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  if chat_settings_set.rules_on is null or char_length(t) not between 10 and 4000 then return public._pt_err('not_valid', 'Write the rules (10 to 4,000 characters).'); end if;
  update public.chat_settings s set rules_on = chat_settings_set.rules_on, rules = t, contact = nullif(c, ''), rules_rev = s.rules_rev + case when again then 1 else 0 end where s.id;
  perform public._chat_note('settings changed', null, 'rules ' || case when chat_settings_set.rules_on then 'on' else 'off' end || case when again then ', everybody is asked again' else '' end);
  perform public._chat_ring_all();
  return jsonb_build_object('ok', true);
end;
$$;

-- Nobody can write until it is turned off. Everybody can still read, and messages that were sent before still arrive (F12).
create or replace function public.chat_pause(shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t do this.'); end if;
  if shut is null then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  update public.chat_settings s set paused_at = case when shut then now() end, paused_name = case when shut then (select p.name from public.profiles p where p.id = (select auth.uid())) end
  where s.id and (s.paused_at is null) = shut;
  if found then
    perform public._chat_note(case when shut then 'all chat paused' else 'chat on again' end, null, null);
    perform public._chat_ring_all();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- What staff did. Only for those above: it also shows who looked at reports. What is about a Super Admin only the Developer sees, and the
-- other way round.
create or replace function public.chat_log_list(before bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare hide smallint := case public.my_role() when 'developer' then 3 else 2 end;
begin
  if public._chat_me() is null or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._chat_no('Only a Super Admin can see the log.'); end if;
  return jsonb_build_object('ok', true, 'log', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'at', public._chat_ms(q.at), 'by', q.by_name, 'chat', q.chat, 'what', q.what, 'person', q.person, 'note', q.note) order by q.id desc), '[]'::jsonb)
    from (select * from public.chat_log l where (before is null or l.id < before) and l.about is distinct from hide order by l.id desc limit 100) q));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Who may call what
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Alerts for chat (same as migrations/025_chat_alerts.sql).
-- ---------------------------------------------------------------------------
-- AnchorClub step 025: alerts for chat. A phone whose app is closed shows "New message". Run it once: Supabase -> SQL Editor, paste, Run.
-- Needs step 024. Running it again changes nothing. The way back: supabase/undo/025_chat_alerts.sql
--
-- How it goes: a message comes in -> the database notes which phones should hear of it -> it knocks at the function chat-alert -> that asks
-- which phones, and tells Google -> Google shows "New message" on them. How it was planned, and what the owner does: docs/chat-alerts.md
--
-- * Never words, names or numbers: Google gets "New message", the phone's address there, and the group's random id for the tap.
-- * Nothing is noted until the function has said that it holds a working key (chat_alert_setup.ready), so this step may run long before.
-- * An alert that fails never holds up a message.

-- ---------------------------------------------------------------------------
-- 1. Tables. Nobody reads them: the app and the function use the functions below
-- ---------------------------------------------------------------------------
create table if not exists public.chat_alert_setup (
  id         boolean primary key default true check (id), -- one row
  url        text,                                        -- where the function is. It says so itself
  ready      boolean not null default false,              -- it holds a key that Google accepts
  checked_at timestamptz,
  sent_at    timestamptz,                                 -- the last alert that Google took
  trouble    text, trouble_at timestamptz                 -- the last thing that went wrong
);
insert into public.chat_alert_setup (id) values (true) on conflict (id) do nothing;

create table if not exists public.chat_alert_phones (
  phone_id uuid primary key references public.chat_phones (id) on delete cascade,
  address  text not null unique,                          -- the app's number at Google. One phone has one, whoever is logged in
  at       timestamptz not null default now()
);

-- One line for a phone and a group, used again and again.
create table if not exists public.chat_alerts (
  phone_id uuid not null references public.chat_alert_phones (phone_id) on delete cascade,
  chat_id  uuid not null references public.chats (id) on delete cascade,
  no       bigint not null,                               -- the newest message to tell of
  at       timestamptz not null default now(),
  due      boolean not null default true,
  tries    smallint not null default 0,
  taken_at timestamptz,
  sent_no  bigint not null default 0, sent_at timestamptz,
  primary key (phone_id, chat_id)
) with (fillfactor = 70);
create index if not exists chat_alerts_due on public.chat_alerts (at) where due;
create index if not exists chat_alerts_chat on public.chat_alerts (chat_id);

do $$
declare t text;
begin
  foreach t in array array['chat_alert_setup', 'chat_alert_phones', 'chat_alerts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated, service_role', t);
  end loop;
  -- Supabase's own tool for calling an address from the database.
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then create extension if not exists pg_net; end if;
end $$;

insert into public.features (key, label, about, sort) values
  ('chat_alerts', 'Chat alerts', 'Phones don''t show "New message" while the app is closed. Chat itself goes on.', 105)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- ---------------------------------------------------------------------------
-- 2. A message comes in
-- ---------------------------------------------------------------------------
create or replace function public._chat_alerts_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_on from public.features where key = 'chat_alerts'), false) and exists (select 1 from public.chat_alert_setup where ready and url is not null);
$$;

-- Knocks at the function. Supabase sends it after this message is saved, and nobody waits for it. It carries nothing.
create or replace function public._chat_alert_ring() returns void
language plpgsql security definer set search_path = '' as $$
begin
  execute 'select net.http_post(url := $1, body := ''{}''::jsonb, timeout_milliseconds := 20000)' using (select url from public.chat_alert_setup);
exception when others then
  update public.chat_alert_setup set trouble = 'The database can''t reach the sender.', trouble_at = now() where id;
end;
$$;

-- Who should hear of it: everybody in the group now, but not the sender, nor who blocked the sender. While "New message" from this group
-- is still unread and less than a minute old, no second one follows: a lively group would ring all the time.
create or replace function public._chat_alert_queue() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not public._chat_alerts_on() then return null; end if;
  insert into public.chat_alerts as a (phone_id, chat_id, no)
  select p.phone_id, new.chat_id, new.no
  from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null join public.chat_alert_phones p on p.phone_id = f.id
  where m.chat_id = new.chat_id and m.left_at is null and m.shut_at is null and m.person_id is distinct from new.sender
    and not exists (select 1 from public.chat_blocks b where b.person_id = m.person_id and b.blocked = new.sender)
  order by p.phone_id
  on conflict (phone_id, chat_id) do update set no = excluded.no, at = now(), due = true, tries = 0
  where a.sent_at is null or a.sent_at < now() - interval '1 minute'
    or (select m.read_no from public.chat_people m join public.chat_phones f on f.person_id = m.person_id where f.id = a.phone_id and m.chat_id = a.chat_id) >= a.sent_no;
  if found then perform public._chat_alert_ring(); end if;
  return null;
exception when others then
  raise warning 'chat alerts: %', sqlerrm;
  return null;
end;
$$;
drop trigger if exists chat_alert_queue on public.chat_waiting;
create trigger chat_alert_queue after insert on public.chat_waiting for each row when (new.kind <> 'system') execute function public._chat_alert_queue();

-- ---------------------------------------------------------------------------
-- 3. The phone
-- ---------------------------------------------------------------------------
-- The app calls this at each start: with its address while the member wants alerts, else with null. on: the app shows its switch for them.
create or replace function public.chat_alert_set(phone uuid, address text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  end if;
  if chat_alert_set.address is null then
    delete from public.chat_alert_phones p where p.phone_id = phone;
    return jsonb_build_object('ok', true, 'on', public._chat_alerts_on());
  end if;
  if chat_alert_set.address !~ '^[A-Za-z0-9_:.-]{10,255}$' then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  -- Somebody else used the app on this phone before: from now on it is this member's.
  delete from public.chat_alert_phones p where p.address = chat_alert_set.address and p.phone_id <> phone;
  insert into public.chat_alert_phones (phone_id, address) values (phone, chat_alert_set.address)
  on conflict (phone_id) do update set address = excluded.address, at = now();
  return jsonb_build_object('ok', true, 'on', public._chat_alerts_on());
end;
$$;

-- A phone that was logged out has no address any more.
create or replace function public._chat_alert_phone_out() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_alert_phones where phone_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_alert_phone_out on public.chat_phones;
create trigger chat_alert_phone_out after update of out_at on public.chat_phones for each row when (new.out_at is not null) execute function public._chat_alert_phone_out();

-- For the website's Chat page.
create or replace function public.chat_alerts_state() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'on', coalesce((select is_on from public.features where key = 'chat_alerts'), false), 'ready', s.ready, 'checked', public._chat_ms(s.checked_at),
      'sent', public._chat_ms(s.sent_at), 'trouble', s.trouble, 'trouble_at', public._chat_ms(s.trouble_at), 'phones', (select count(*) from public.chat_alert_phones))
    from public.chat_alert_setup s);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. The function chat-alert. Their names don't begin with chat_, because steps 023 and 024 give those to members when they run again
-- ---------------------------------------------------------------------------
-- What to send now. What needs no alert any more is dropped: read, or already on the phone, or the person left, logged out or lost chat.
create or replace function public.alerts_take(how_many integer default 500) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  update public.chat_alerts a set due = false, taken_at = null where a.due and (a.at < now() - interval '1 hour' or a.tries >= 5 or not public._chat_alerts_on() or not exists (
    select 1 from public.chat_phones f join public.chat_people m on m.person_id = f.person_id and m.chat_id = a.chat_id and m.left_at is null and m.shut_at is null and m.read_no < a.no
    where f.id = a.phone_id and f.out_at is null and exists (select 1 from auth.sessions s where s.id = f.session_id) and public._chat_may(f.person_id, 'chat.use')
      and not exists (select 1 from public.chat_got g where g.phone_id = f.id and g.chat_id = a.chat_id and g.got_no >= a.no)));
  with pick as (
    select a.phone_id, a.chat_id from public.chat_alerts a where a.due and (a.taken_at is null or a.taken_at < now() - interval '30 seconds')
    order by a.at limit least(greatest(how_many, 1), 500) for update skip locked
  ), took as (
    update public.chat_alerts a set taken_at = now(), tries = a.tries + 1 from pick where a.phone_id = pick.phone_id and a.chat_id = pick.chat_id returning a.phone_id, a.chat_id, a.no
  )
  select jsonb_agg(jsonb_build_object('phone', t.phone_id, 'chat', t.chat_id, 'no', t.no, 'address', p.address)) into r from took t join public.chat_alert_phones p on p.phone_id = t.phone_id;
  return coalesce(r, '[]'::jsonb);
end;
$$;

-- How it went, for each one taken: sent; gone (Google doesn't know the address any more); later (try again); no (Google refused this one).
create or replace function public.alerts_done(results jsonb, trouble text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare e record;
begin
  for e in select * from jsonb_to_recordset(results) as x(phone uuid, chat uuid, no bigint, address text, how text) order by phone, chat loop
    if e.how = 'gone' then
      delete from public.chat_alert_phones p where p.phone_id = e.phone and p.address = e.address;
    elsif e.how = 'later' then
      update public.chat_alerts a set taken_at = null where a.phone_id = e.phone and a.chat_id = e.chat;
    else
      update public.chat_alerts a set taken_at = null, due = false, tries = 0, sent_no = case when e.how = 'sent' then e.no else a.sent_no end, sent_at = case when e.how = 'sent' then now() else a.sent_at end
      where a.phone_id = e.phone and a.chat_id = e.chat;
    end if;
  end loop;
  update public.chat_alert_setup s set sent_at = case when exists (select 1 from jsonb_array_elements(results) x where x ->> 'how' = 'sent') then now() else s.sent_at end,
    trouble = coalesce(alerts_done.trouble, s.trouble), trouble_at = case when alerts_done.trouble is not null then now() else s.trouble_at end
  where s.id;
end;
$$;

-- The function looked at its own key: here I am, and this is how I am.
create or replace function public.alerts_ready(url text, ready boolean, trouble text) returns void
language sql security definer set search_path = '' as $$
  update public.chat_alert_setup s set url = alerts_ready.url, ready = alerts_ready.ready, checked_at = now(), trouble = alerts_ready.trouble, trouble_at = case when alerts_ready.trouble is not null then now() end
  where s.id;
$$;

-- ---------------------------------------------------------------------------
-- 5. Who may call what
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['_chat_alerts_on()', '_chat_alert_ring()', '_chat_alert_queue()', '_chat_alert_phone_out()', 'chat_alert_set(uuid, text)', 'chat_alerts_state()',
    'alerts_take(integer)', 'alerts_done(jsonb, text)', 'alerts_ready(text, boolean, text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', f);
    if f like 'chat%' then execute format('grant execute on function public.%s to authenticated', f); end if;
    if f like 'alerts%' then execute format('grant execute on function public.%s to service_role', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- The phone app's newest version (same as migrations/026_phone_app.sql).
-- ---------------------------------------------------------------------------
-- AnchorClub step 026: the phone app's newest version. The website offers it, and an older app says that there is a newer one.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 025. Running it again changes nothing. The way back: supabase/undo/026_phone_app.sql
--
-- * app_versions  one row for each kind of phone: the newest version, where to get it, and the oldest one that should still be used.
-- * app_info      the website's address, for the links in the app. Empty: the app uses the one it was built with.
-- * Nobody can be locked out by a wrong number here: an app that is too old asks for the update at each start, and can still be used.
-- * Who may change it: whoever may turn features on or off ("features.manage"). Everybody may ask, also before logging in.

create table if not exists public.app_versions (
  platform text primary key check (platform in ('android', 'iphone')),
  version  text not null check (version ~ '^\d{1,3}\.\d{1,3}\.\d{1,3}$'),
  build    integer not null check (build between 1 and 1000000),
  link     text not null check (link ~ '^https://[^\s<>"'']{4,}$' and char_length(link) <= 500),
  notes    text check (char_length(notes) <= 500),
  print    text check (print ~ '^[0-9a-f]{64}$'),         -- the file's SHA-256, so that a member can check it
  oldest   integer not null default 0 check (oldest >= 0),
  at       timestamptz not null default now(),
  by_email text,
  check (oldest <= build)
);
create table if not exists public.app_info (
  id   boolean primary key default true check (id),       -- one row
  site text check (site ~ '^https://[^\s<>"'']{4,200}/$')
);
insert into public.app_info (id) values (true) on conflict (id) do nothing;
alter table public.app_versions enable row level security;
alter table public.app_info enable row level security;
revoke all on public.app_versions, public.app_info from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('phone_app', 'Phone app page', 'The website doesn''t offer the phone app, and the app doesn''t say when there is a newer one.', 110)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- For the website's page and for the app at its start. build: the app's own number, or null.
create or replace function public.app_newest(platform text, build integer default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true, 'site', (select site from public.app_info where id)) || coalesce((
    select jsonb_build_object('version', v.version, 'build', v.build, 'link', v.link, 'notes', v.notes, 'print', v.print, 'at', v.at,
      'newer', coalesce(app_newest.build < v.build, false), 'too_old', coalesce(app_newest.build < v.oldest, false))
    from public.app_versions v
    where v.platform = app_newest.platform and (select is_on from public.features where key = 'phone_app')), '{}'::jsonb);
$$;

create or replace function public.app_versions_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  return jsonb_build_object('ok', true, 'site', (select site from public.app_info where id), 'versions',
    (select coalesce(jsonb_agg(to_jsonb(v) order by v.platform), '[]'::jsonb) from public.app_versions v));
end;
$$;

-- version null: this kind of phone has no app to offer any more.
create or replace function public.app_version_set(platform text, version text, build integer, link text, notes text, print text, oldest integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare was public.app_versions;
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  if coalesce(app_version_set.platform, '') not in ('android', 'iphone') then return public._pt_err('not_valid', 'Choose Android or iPhone.'); end if;
  if app_version_set.version is null then
    delete from public.app_versions v where v.platform = app_version_set.platform;
    return jsonb_build_object('ok', true);
  end if;
  select * into was from public.app_versions v where v.platform = app_version_set.platform for update;
  if app_version_set.version !~ '^\d{1,3}\.\d{1,3}\.\d{1,3}$' or build is null or build not between 1 and 1000000 then return public._pt_err('not_valid', 'Write the version like 0.13.0, and its number like 14.'); end if;
  if build < was.build then return public._pt_err('not_valid', 'The number must not go down: phones have ' || was.build || ' already.'); end if;
  if coalesce(link, '') !~ '^https://[^\s<>"'']{4,}$' or char_length(link) > 500 then return public._pt_err('not_valid', 'The link must start with https://'); end if;
  if nullif(trim(print), '') is not null and lower(trim(print)) !~ '^[0-9a-f]{64}$' then return public._pt_err('not_valid', 'The SHA-256 has 64 letters and digits. Leave it empty if you don''t have it.'); end if;
  if char_length(notes) > 500 then return public._pt_err('not_valid', 'What is new: 500 characters at most.'); end if;
  if coalesce(oldest, 0) < 0 or coalesce(oldest, 0) > build then return public._pt_err('not_valid', 'The oldest number that is still fine can''t be higher than the newest.'); end if;
  insert into public.app_versions as v (platform, version, build, link, notes, print, oldest, by_email)
  values (app_version_set.platform, app_version_set.version, app_version_set.build, app_version_set.link, nullif(trim(app_version_set.notes), ''), nullif(lower(trim(app_version_set.print)), ''), coalesce(app_version_set.oldest, 0),
    (select email from public.profiles where id = (select auth.uid())))
  on conflict on constraint app_versions_pkey do update set version = excluded.version, build = excluded.build, link = excluded.link, notes = excluded.notes, print = excluded.print, oldest = excluded.oldest, at = now(), by_email = excluded.by_email;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.app_site_set(site text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t text := nullif(trim(app_site_set.site), '');
begin
  if not public.has_perm('features.manage') then return public._pt_err('not_admin', 'You can''t change this.'); end if;
  if t is not null and right(t, 1) <> '/' then t := t || '/'; end if;
  if t is not null and t !~ '^https://[^\s<>"''#?]{4,200}/$' then return public._pt_err('not_valid', 'The address must start with https://'); end if;
  update public.app_info i set site = t where i.id;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.app_newest(text, integer), public.app_versions_list(), public.app_version_set(text, text, integer, text, text, text, integer), public.app_site_set(text) from public, anon, authenticated, service_role;
grant execute on function public.app_newest(text, integer) to anon, authenticated;
grant execute on function public.app_versions_list(), public.app_version_set(text, text, integer, text, text, text, integer), public.app_site_set(text) to authenticated;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- A trial group for chat (same as migrations/027_chat_trial.sql).
-- ---------------------------------------------------------------------------
-- AnchorClub step 027: chat opens to a trial group first, and staff see whether any message waits too long or was lost.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 024. Running it again changes nothing. The way back: supabase/undo/027_chat_trial.sql
--
-- * The trial starts OFF: chat stays open to everybody who had it. Staff turn it on (website: Chat > Settings) before members get the app.
-- * While it is on, only staff and the members on the list have chat. For everybody else it looks as if chat were turned off, and what is
--   on their phone stays there.
-- * The numbers for staff are counts only: never who, and never words.
--
-- RUN THIS FILE AGAIN after re-running 017 or 023. The check at the end says so.

alter table public.chat_settings add column if not exists trial boolean not null default false;
create table if not exists public.chat_trial (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  added_at  timestamptz not null default now(),
  added_by  text
);
alter table public.chat_trial enable row level security;
revoke all on public.chat_trial from anon, authenticated;

create or replace function public._chat_in_trial(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not (select s.trial from public.chat_settings s where s.id) or public._is_staff_account(person) or exists (select 1 from public.chat_trial t where t.person_id = person);
$$;
revoke all on function public._chat_in_trial(uuid) from public, anon, authenticated, service_role;

-- As in 017, plus one line for the trial.
create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  switched_on boolean;
  lk boolean;
begin
  if r is null then
    return false;
  end if;
  select coalesce(f.is_on, true) into switched_on
  from public.permission_keys p left join public.features f on f.key = p.feature
  where p.key = k;
  if not found or not switched_on then
    return false;
  end if;
  if k = 'chat.use' and not public._chat_in_trial(member) then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- As in 023, plus the trial: no alerts for somebody who can't open chat, and staff find only people who have it.
create or replace function public._chat_may(person uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (k <> 'chat.use' or public._chat_in_trial(person)) and coalesce((select coalesce(public._perm_lock(r.role, k), (select granted from public.role_permissions x where x.role = r.role and x.perm = k), false)
    from (select case when p.is_developer then 'developer' when p.is_super_admin then 'super_admin' when p.is_admin then 'admin' else 'member' end as role
          from public.profiles p where p.id = person and p.status = 'approved') r), false);
$$;
create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.open_groups')) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me and public._chat_in_trial(p.id)
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

create or replace function public.chat_trial_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'on', (select s.trial from public.chat_settings s where s.id), 'people', (
    select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'card', p.member_no, 'since', public._chat_ms(t.added_at), 'by', t.added_by,
      'app', exists (select 1 from public.chat_phones f where f.person_id = p.id and f.out_at is null)) order by p.name, p.id), '[]'::jsonb)
    from public.chat_trial t join public.profiles p on p.id = t.person_id));
end;
$$;

create or replace function public.chat_trial_set(turn_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  if turn_on is null then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  update public.chat_settings s set trial = turn_on where s.id and s.trial <> turn_on;
  if found then
    perform public._chat_note(case when turn_on then 'chat only for the trial group' else 'chat open to everybody' end, null, null);
    perform public._chat_ring_all();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- By the number on their Earth Card.
create or replace function public.chat_trial_add(card bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  select * into p from public.profiles x where x.member_no = card and x.status = 'approved';
  if not found then return public._pt_err('not_found', 'No approved member has this Earth Card ID No.'); end if;
  if public._is_staff_account(p.id) then return public._pt_err('not_valid', 'Staff have chat already.'); end if;
  if (select count(*) from public.chat_trial) >= 200 then return public._pt_err('full', 'The trial group is full (200). Open chat to everybody instead.'); end if;
  insert into public.chat_trial (person_id, added_by) values (p.id, (select x.name from public.profiles x where x.id = (select auth.uid()))) on conflict (person_id) do nothing;
  if found then perform public._chat_note('added to the trial group', p.name, null); end if;
  return jsonb_build_object('ok', true, 'name', p.name);
end;
$$;

create or replace function public.chat_trial_remove(person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  delete from public.chat_trial t where t.person_id = person;
  if found then perform public._chat_note('taken off the trial group', (select p.name from public.profiles p where p.id = person), null); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- Does chat lose anything? waiting: messages that a phone still has to fetch. late: older than a day. soon: dropped within a week, because
-- they wait up to 30 days. missed: phones that were away so long that some messages were dropped before they came back.
create or replace function public.chat_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'phones', (select count(*) from public.chat_phones f where f.out_at is null and f.seen_at > now() - interval '7 days'),
      'away', (select count(*) from public.chat_phones f where f.out_at is null and f.seen_at between now() - interval '90 days' and now() - interval '7 days'),
      'sent', (select count(*) from public.chat_facts x where x.kind <> 'system' and x.at > now() - interval '7 days'),
      'waiting', count(*), 'late', count(*) filter (where w.at < now() - interval '1 day'), 'soon', count(*) filter (where w.at < now() - interval '23 days'), 'oldest', public._chat_ms(min(w.at)),
      'missed', (select count(distinct g.phone_id) from public.chat_got g join public.chats k on k.id = g.chat_id and k.closed_at is null join public.chat_phones f on f.id = g.phone_id and f.out_at is null
        join public.chat_people m on m.chat_id = g.chat_id and m.person_id = f.person_id and m.left_at is null where g.got_no < k.dropped_no))
    from public.chat_waiting w);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['chat_trial_get()', 'chat_trial_set(boolean)', 'chat_trial_add(bigint)', 'chat_trial_remove(uuid)', 'chat_health()'] loop
    execute format('revoke all on function public.%s from public, anon, service_role', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Photos and documents in chat (same as migrations/028_chat_files.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub step 028: photos and documents in chat, group pictures, and the club's right to remove a file from every phone.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 027. Running it again changes nothing. The way back: supabase/undo/028_chat_files.sql
--
-- docs/chat.md is the plan (sections 5 to 9, F5 to F7), docs/chat-files.md says what is built and why.
--
-- * No file stays here. A phone locks a file with a new key, puts it into the private storage "chat-files", and the other phones fetch it
--   from there. When the last one has it, or after 14 days, the key and the row go, and the object is rubbish that nobody can open.
-- * chat_files_waiting  which object belongs to which message, and its key. chat_file_needs: which phones still have to fetch it.
-- * chat_file_trash     objects that nobody needs. Phones delete them through Supabase's storage in passing, because deleting with SQL
--                       would leave the file itself behind. So nothing has to be set up, and no secret key is needed.
-- * chat_removed_files  what the club removed, numbered. Every message carries the number it was sent after ("rn"), so a phone knows
--                       which messages a removal is about, in whatever order it learns of them.
--
-- RUN THIS FILE AGAIN after re-running 024. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch and the tables
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_files', 'Photos and documents in chat', 'Nobody can send a photo or a document, or change a group''s picture. What was sent before still arrives and stays on the phones.', 102)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.chat_facts add column if not exists file text check (file ~ '^[0-9a-f]{64}$');      -- the file's SHA-256
create index if not exists chat_facts_file on public.chat_facts (file) where file is not null;
create index if not exists chat_facts_files_of on public.chat_facts (sender, at) where file is not null;

create table if not exists public.chat_files_waiting (
  id         uuid primary key default gen_random_uuid(),       -- the object's name in the storage
  why        text not null check (why in ('send', 'again', 'report')),
  message_id uuid not null,
  report_id  uuid references public.chat_reports (id) on delete cascade,
  chat_id    uuid,
  sender     uuid not null references public.profiles (id) on delete cascade,   -- who uploads it
  print      text not null,
  size       integer not null,                                 -- of the object: 28 more than the file
  key        text,
  at         timestamptz not null default now(),
  ready_at   timestamptz                                       -- null: on its way up
);
create unique index if not exists chat_files_waiting_send on public.chat_files_waiting (message_id) where why = 'send';
create unique index if not exists chat_files_waiting_again on public.chat_files_waiting (message_id) where why = 'again' and ready_at is null;
create unique index if not exists chat_files_waiting_report on public.chat_files_waiting (report_id) where why = 'report';
create index if not exists chat_files_waiting_message on public.chat_files_waiting (message_id);
create index if not exists chat_files_waiting_print on public.chat_files_waiting (print);
create index if not exists chat_files_waiting_sender on public.chat_files_waiting (sender);

create table if not exists public.chat_file_needs (
  file_id  uuid not null references public.chat_files_waiting (id) on delete cascade,
  phone_id uuid not null references public.chat_phones (id) on delete cascade,
  primary key (file_id, phone_id)
);
create index if not exists chat_file_needs_phone on public.chat_file_needs (phone_id);

create table if not exists public.chat_file_asks (              -- "Ask again": this phone hasn't got the file any more
  message_id uuid not null references public.chat_facts (id) on delete cascade,
  phone_id   uuid not null references public.chat_phones (id) on delete cascade,
  at         timestamptz not null default now(),
  cant       uuid[] not null default '{}',                      -- the sender's phones that haven't got it either
  primary key (message_id, phone_id)
);
create index if not exists chat_file_asks_phone on public.chat_file_asks (phone_id);

create table if not exists public.chat_removed_files (
  no      bigint generated always as identity primary key,
  print   text not null,
  never   boolean not null,                                     -- true: nobody can send it again
  reason  text not null,
  by_id   uuid, by_name text,
  at      timestamptz not null default now()
);
create index if not exists chat_removed_files_print on public.chat_removed_files (print);

create table if not exists public.chat_file_trash (
  id       uuid primary key,
  at       timestamptz not null default now(),
  taken_at timestamptz,
  taken_by uuid                                                 -- whose phone was told to delete it
);

do $$
declare t text;
begin
  foreach t in array array['chat_files_waiting', 'chat_file_needs', 'chat_file_asks', 'chat_removed_files', 'chat_file_trash'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Rubbish comes by itself
-- ---------------------------------------------------------------------------
create or replace function public._chat_file_binned() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.chat_file_trash (id) values (old.id) on conflict do nothing;
  return null;
end;
$$;
drop trigger if exists chat_file_binned on public.chat_files_waiting;
create trigger chat_file_binned after delete on public.chat_files_waiting for each row execute function public._chat_file_binned();

-- A message deleted for everyone: its waiting file goes at once (R5). What phones have already stays with them (D5).
create or replace function public._chat_file_message_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.message_id = new.id and f.why <> 'report';
  delete from public.chat_file_asks a where a.message_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_file_message_gone on public.chat_facts;
create trigger chat_file_message_gone after update of gone_no on public.chat_facts for each row
  when (new.file is not null and old.gone_no is null and new.gone_no is not null) execute function public._chat_file_message_gone();

-- A phone logged out: nothing waits for it.
create or replace function public._chat_file_drop_done() returns void
language sql security definer set search_path = '' as $$
  delete from public.chat_files_waiting f where f.ready_at is not null and f.why <> 'report' and not exists (select 1 from public.chat_file_needs n where n.file_id = f.id);
$$;
create or replace function public._chat_file_phone_out() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_file_needs n where n.phone_id = new.id;
  delete from public.chat_file_asks a where a.phone_id = new.id;
  perform public._chat_file_drop_done();
  return null;
end;
$$;
drop trigger if exists chat_file_phone_out on public.chat_phones;
create trigger chat_file_phone_out after update of out_at on public.chat_phones for each row
  when (old.out_at is null and new.out_at is not null) execute function public._chat_file_phone_out();

-- The report is closed: the copy of its file goes.
create or replace function public._chat_file_report_closed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.report_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_file_report_closed on public.chat_reports;
create trigger chat_file_report_closed after update of closed_at on public.chat_reports for each row
  when (old.closed_at is null and new.closed_at is not null) execute function public._chat_file_report_closed();

-- Is the object there, whole? Kept apart, because Supabase's storage has its own tables.
create or replace function public._chat_file_there(id uuid, size integer) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return exists (select 1 from storage.objects o where o.bucket_id = 'chat-files' and o.name = _chat_file_there.id::text and (o.metadata ->> 'size')::bigint = _chat_file_there.size);
end;
$$;

-- Once an hour, with everything else that time takes away.
create or replace function public._chat_file_sweep() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.why <> 'report' and f.ready_at < now() - interval '14 days' or f.ready_at is null and f.at < now() - interval '1 day';   -- D11
  delete from public.chat_file_needs n using public.chat_files_waiting f, public.chat_phones p where f.id = n.file_id and p.id = n.phone_id and (p.seen_at < now() - interval '90 days'
    or not exists (select 1 from public.chat_people m where m.chat_id = f.chat_id and m.person_id = p.person_id and (m.left_at is null or m.left_at > now() - interval '24 hours')));
  delete from public.chat_file_asks where at < now() - interval '14 days';
  perform public._chat_file_drop_done();
  -- Anything in the storage that no row knows, and rubbish that is gone. A day later, so that nothing on its way up is touched.
  insert into public.chat_file_trash (id) select o.name::uuid from storage.objects o where o.bucket_id = 'chat-files' and o.created_at < now() - interval '1 day'
    and o.name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' and not exists (select 1 from public.chat_files_waiting f where f.id::text = o.name) on conflict do nothing;
  delete from public.chat_file_trash t where t.at < now() - interval '1 day' and not exists (select 1 from storage.objects o where o.bucket_id = 'chat-files' and o.name = t.id::text);
exception when undefined_table or invalid_schema_name then return;      -- a database without Supabase's storage
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. What may be sent
-- ---------------------------------------------------------------------------
create or replace function public._chat_files_on(kind text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select f.is_on from public.features f where f.key = case _chat_files_on.kind when 'file' then 'chat_files' else 'chat_' || _chat_files_on.kind end), false);
$$;

-- Null, or why not. size: of the file itself. No old Word, Excel and PowerPoint files, because they can carry programs. The phones look
-- into each file too: the server can't, it is locked.
create or replace function public._chat_file_rule(me uuid, kind text, type text, size integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if kind is distinct from 'file' then return public._pt_err('not_valid', 'This can''t be sent.'); end if;
  if not public._chat_files_on(kind) then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if type in ('image/jpeg', 'image/png', 'image/webp') then
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This photo is too large (1 MB at most).'); end if;
  elsif type in ('application/pdf', 'text/plain', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.presentationml.presentation') then
    if coalesce(size, 0) not between 1 and 10485760 then return public._pt_err('not_valid', 'This document is too large (10 MB at most).'); end if;
  else return public._pt_err('not_valid', 'This kind of file can''t be sent.');
  end if;
  if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'file' and f.file is not null and f.at > now() - interval '24 hours') >= 30 then
    return public._pt_err('too_many', 'You can send 30 photos and documents a day.');
  end if;
  return null;
end;
$$;

create or replace function public._chat_file_last_removal() returns bigint
language sql stable security definer set search_path = '' as $$ select coalesce(max(no), 0) from public.chat_removed_files; $$;

-- What every pull says about files. wait: for each of my phones how many files it can fetch. asks: somebody misses a file of mine.
create or replace function public._chat_file_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_files_on('file'), 'rn', public._chat_file_last_removal(),
    'wait', (select coalesce(jsonb_object_agg(q.phone_id, q.n), '{}'::jsonb) from (select n.phone_id, count(*) as n from public.chat_phones p join public.chat_file_needs n on n.phone_id = p.id
        join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
        join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where p.person_id = me and p.out_at is null group by n.phone_id) q),
    'asks', (select count(distinct a.message_id) from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me
      and exists (select 1 from public.chat_phones p where p.person_id = me and p.out_at is null and not (p.id = any (a.cant)))),
    'trash', (select count(*) from public.chat_file_trash t where t.taken_at is null or t.taken_at < now() - interval '1 hour'));
$$;

-- As in 024, plus the files.
create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'files', public._chat_file_care(me),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;
create or replace function public._chat_care_sweep() returns void
language sql security definer set search_path = '' as $$
  update public.chat_reports set items = null, note = null where items is not null and closed_at < now() - interval '90 days';
  delete from public.chat_reports where closed_at < now() - interval '12 months';
  delete from public.chat_stops where until < now();
  select public._chat_file_sweep();
$$;

-- ---------------------------------------------------------------------------
-- 4. Sending a file: start, put it into the storage, push
-- ---------------------------------------------------------------------------
-- Gives the object its name. Asked again with the same message, the answer is the same one.
create or replace function public.chat_file_start(chat uuid, id uuid, kind text, type text, size integer, print text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  w public.chat_files_waiting;
  no jsonb;
begin
  if me is null then return public._chat_no(); end if;
  select * into old from public.chat_facts f where f.id = chat_file_start.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'sent', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := coalesce(public._chat_why_not(chat, me), public._chat_file_rule(me, kind, type, size));
  if no is not null then return no; end if;
  if chat_file_start.id is null or coalesce(chat_file_start.print, '') !~ '^[0-9a-f]{64}$' then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = chat_file_start.print and r.never) then return public._pt_err('removed', 'The club removed this file. It can''t be shared.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  select * into w from public.chat_files_waiting f where f.message_id = chat_file_start.id and f.why = 'send' for update;
  if found and (w.sender <> me or w.print <> chat_file_start.print or w.chat_id <> chat) then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if not found then
    if (select count(*) from public.chat_files_waiting f where f.sender = me and f.ready_at is null) >= 40 then return public._pt_err('too_many', 'Too many files at once. Please wait until some have gone.'); end if;
    insert into public.chat_files_waiting (why, message_id, chat_id, sender, print, size) values ('send', chat_file_start.id, chat, me, chat_file_start.print, chat_file_start.size + 28)
      on conflict (message_id) where why = 'send' do nothing returning * into w;
    if w.id is null then return public._pt_err('too_fast', 'Please try again.'); end if;
  end if;
  return jsonb_build_object('ok', true, 'path', w.id);
end;
$$;

-- The message itself, once its file is there. more: what the phones show before they have the file.
create or replace function public.chat_push_file(phone uuid, chat uuid, id uuid, kind text, body text, salt text, reply_to uuid, key text, more jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  w public.chat_files_waiting;
  no jsonb;
  n bigint;
  rn bigint;
  size integer;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  select * into old from public.chat_facts f where f.id = chat_push_file.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  select * into w from public.chat_files_waiting f where f.message_id = chat_push_file.id and f.why = 'send' and f.sender = me and f.chat_id = chat and f.ready_at is null for update;
  if not found or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  size := w.size - 28;
  no := public._chat_file_rule(me, kind, more ->> 'type', size);
  if no is not null then return no; end if;
  if exists (select 1 from public.chat_removed_files r where r.print = w.print and r.never) then
    delete from public.chat_files_waiting f where f.id = w.id;
    return public._pt_err('removed', 'The club removed this file. It can''t be shared.');
  end if;
  if coalesce(salt, '') !~ '^[0-9a-f]{32}$' or coalesce(chat_push_file.key, '') !~ '^[0-9a-f]{64}$' or body is null or char_length(body) > 2000
    or char_length(coalesce(more ->> 'preview', '')) > 14000 or coalesce(more ->> 'preview', '') !~ '^[A-Za-z0-9+/]*={0,2}$' then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  rn := public._chat_file_last_removal();
  n := public._chat_put(chat, chat_push_file.id, me, kind, body, salt, reply_to, jsonb_strip_nulls(jsonb_build_object('print', w.print, 'size', size, 'type', more ->> 'type', 'rn', rn,
    'name', left(public._chat_clean_name(more ->> 'name'), 120), 'preview', nullif(more ->> 'preview', ''), 'seconds', case when more ? 'seconds' then least(greatest((more ->> 'seconds')::numeric, 0), 3600)::integer end,
    'w', case when more ? 'w' then least(greatest((more ->> 'w')::numeric, 1), 20000)::integer end, 'h', case when more ? 'h' then least(greatest((more ->> 'h')::numeric, 1), 20000)::integer end)));
  update public.chat_facts f set file = w.print where f.id = chat_push_file.id;
  insert into public.chat_file_needs (file_id, phone_id)
  select w.id, f.id from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null and f.seen_at > now() - interval '90 days'
  where m.chat_id = chat and m.left_at is null and m.shut_at is null and f.id <> phone;
  if found then update public.chat_files_waiting f set ready_at = now(), key = chat_push_file.key where f.id = w.id;
  else delete from public.chat_files_waiting f where f.id = w.id; end if;             -- nobody else has a phone with chat
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()), 'rn', rn);
exception when unique_violation or invalid_text_representation or numeric_value_out_of_range then
  return public._pt_err('not_valid', 'This message can''t be sent.');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Fetching, asking again
-- ---------------------------------------------------------------------------
-- Everything about files for this phone: what it can fetch, whose question it can answer, and a little rubbish to take out.
create or replace function public.chat_files(phone uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  bin jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  with t as (select x.id from public.chat_file_trash x where x.taken_at is null or x.taken_at < now() - interval '1 hour' order by x.at limit 20 for update skip locked),
    u as (update public.chat_file_trash x set taken_at = now(), taken_by = me from t where x.id = t.id returning x.id)
  select coalesce(jsonb_agg(u.id), '[]'::jsonb) into bin from u;
  return jsonb_build_object('ok', true, 'trash', bin,
    'files', (select coalesce(jsonb_agg(q.j order by q.at desc), '[]'::jsonb) from (
      select f.at, jsonb_build_object('message', f.message_id, 'path', f.id, 'key', f.key, 'print', f.print, 'size', f.size - 28) as j
      from public.chat_file_needs n join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
      join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where n.phone_id = phone order by f.at desc limit 200) q),
    'asks', (select coalesce(jsonb_agg(distinct jsonb_build_object('message', x.id, 'print', x.file)), '[]'::jsonb)
      from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me and not (phone = any (a.cant))));
end;
$$;

-- "On my phone", or "not needed", for these messages (P3).
create or replace function public.chat_file_ack(phone uuid, messages uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  if coalesce(cardinality(messages), 0) not between 1 and 500 then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  delete from public.chat_file_needs n using public.chat_files_waiting f where f.id = n.file_id and n.phone_id = phone and f.message_id = any (messages);
  delete from public.chat_file_asks a where a.phone_id = phone and a.message_id = any (messages);
  delete from public.chat_files_waiting f where f.message_id = any (messages) and f.ready_at is not null and f.why <> 'report' and not exists (select 1 from public.chat_file_needs n where n.file_id = f.id);
  return jsonb_build_object('ok', true);
end;
$$;

-- This phone has the message and not its file. When the file still waits for somebody, it is there at once; otherwise the sender's phone is asked.
create or replace function public.chat_file_ask(phone uuid, message uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  w uuid;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  select f.* into x from public.chat_facts f join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null and f.no > m.from_no
  where f.id = message and f.file is not null and f.gone_no is null;
  if not found then return public._pt_err('not_found', 'This file can''t be asked for any more.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = x.file and (r.never or r.at >= x.at)) then return public._pt_err('removed', 'The club removed this file.'); end if;
  select f.id into w from public.chat_files_waiting f where f.message_id = message and f.why <> 'report' and f.ready_at is not null order by f.ready_at desc limit 1 for update;
  if found then
    insert into public.chat_file_needs (file_id, phone_id) values (w, phone) on conflict do nothing;
    return jsonb_build_object('ok', true, 'there', true);
  end if;
  if not exists (select 1 from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null and f.id <> phone
      where m.chat_id = x.chat_id and m.person_id = x.sender and m.left_at is null and m.shut_at is null) then
    return public._pt_err('gone', 'The sender isn''t in this group any more, or has no phone with chat.');
  end if;
  insert into public.chat_file_asks (message_id, phone_id) values (message, phone) on conflict (message_id, phone_id) do update set at = now(), cant = '{}';
  perform public._chat_signal(x.chat_id, 0);
  return jsonb_build_object('ok', true, 'there', false);
end;
$$;

-- The sender's phone answers: here it comes (a name for the object), or it hasn't got it either.
create or replace function public.chat_file_give(phone uuid, message uuid, size integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into x from public.chat_facts f where f.id = message and f.sender = me and f.file is not null and f.gone_no is null;
  if not found or not exists (select 1 from public.chat_file_asks a where a.message_id = message) then return public._pt_err('not_found', 'Nobody asks for this any more.'); end if;
  if size is null then
    update public.chat_file_asks a set cant = array_append(a.cant, phone) where a.message_id = message and not (phone = any (a.cant))
      and exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me);
    return jsonb_build_object('ok', true);
  end if;
  if size not between 1 and 10485760 then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  -- Up already with a key the phone has lost: a new object.
  delete from public.chat_files_waiting f where f.message_id = message and f.why = 'again' and f.ready_at is null and public._chat_file_there(f.id, f.size);
  insert into public.chat_files_waiting as f (why, message_id, chat_id, sender, print, size) values ('again', message, x.chat_id, me, x.file, size + 28)
    on conflict (message_id) where why = 'again' and ready_at is null do update set size = excluded.size returning * into w;
  return jsonb_build_object('ok', true, 'path', w.id);
end;
$$;
create or replace function public.chat_file_given(message uuid, key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into w from public.chat_files_waiting f where f.message_id = message and f.why = 'again' and f.sender = me and f.ready_at is null for update;
  if not found then return public._pt_err('not_found', 'Nobody asks for this any more.'); end if;
  if coalesce(chat_file_given.key, '') !~ '^[0-9a-f]{64}$' or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  insert into public.chat_file_needs (file_id, phone_id) select w.id, a.phone_id from public.chat_file_asks a where a.message_id = message on conflict do nothing;
  if found then update public.chat_files_waiting f set ready_at = now(), key = chat_file_given.key where f.id = w.id;
  else delete from public.chat_files_waiting f where f.id = w.id; end if;
  delete from public.chat_file_asks a where a.message_id = message;
  perform public._chat_signal(w.chat_id, 0);
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Full removal by the club (D6, F7)
-- ---------------------------------------------------------------------------
-- By a message that carries the file: one in a group the staff member is in, or one that was reported to them.
create or replace function public.chat_file_remove(message uuid, reason text, never boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  words text := left(public._chat_clean_name(reason), 200);
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t remove files.'); end if;
  select * into x from public.chat_facts f where f.id = message and f.file is not null;
  if not found or not (exists (select 1 from public.chat_people m where m.chat_id = x.chat_id and m.person_id = me and m.left_at is null)
      or exists (select 1 from public.chat_reports r where r.message_id = x.id and public._chat_sees(r, me))) then
    return public._pt_err('not_found', 'This file can''t be removed any more.');
  end if;
  if x.sender is distinct from me and not public._chat_judges(me, x.sender, coalesce(public._chat_rank(x.sender), 0)) then return public._pt_err('not_allowed', 'You can''t remove a file of this person. Ask a Super Admin.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = x.file and r.at >= (select max(f.at) from public.chat_facts f where f.file = x.file) and (r.never or not coalesce(chat_file_remove.never, false))) then
    return jsonb_build_object('ok', true);                                                                    -- pressed twice
  end if;
  insert into public.chat_removed_files (print, never, reason, by_id, by_name) values (x.file, coalesce(chat_file_remove.never, false), words, me, (select p.name from public.profiles p where p.id = me));
  delete from public.chat_files_waiting f where f.print = x.file and f.why <> 'report';
  delete from public.chat_file_asks a using public.chat_facts f where f.id = a.message_id and f.file = x.file;
  update public.chat_waiting w set data = w.data - 'preview' where w.id in (select f.id from public.chat_facts f where f.file = x.file);
  perform public._chat_note(case when never then 'file removed, never again' else 'file removed' end, (select p.name from public.profiles p where p.id = x.sender), words, public._chat_rank(x.sender), x.chat_id);
  perform public._chat_ring_all();
  return jsonb_build_object('ok', true);
end;
$$;

-- For every phone, also one whose person has left or can't use chat right now (F8, F10). Prints say nothing to somebody without the file.
create or replace function public.chat_removals(phone uuid, after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  return jsonb_build_object('ok', true, 'removals', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'print', q.print) order by q.no), '[]'::jsonb)
    from (select r.no, r.print from public.chat_removed_files r where r.no > coalesce(chat_removals.after, 0) order by r.no limit 500) q));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Reports with a file (F6)
-- ---------------------------------------------------------------------------
-- As in 024, plus: a message may be a file, without words.
create or replace function public.chat_report(id uuid, chat uuid, message uuid, reason text, note text, items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  mine public.chat_people;
  f public.chat_facts;
  p public.profiles;
  kept jsonb;
  words text := left(public._chat_clean_name(note), 300);
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if exists (select 1 from public.chat_reports r where r.id = chat_report.id) then
    if exists (select 1 from public.chat_reports r where r.id = chat_report.id and r.by_id = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This report can''t be sent.');
  end if;
  select * into mine from public.chat_people m where m.chat_id = chat and m.person_id = me;
  if not found then return public._chat_unknown(); end if;
  if coalesce(reason, '') not in ('rude', 'spam', 'unsuitable', 'other') then return public._pt_err('not_valid', 'Pick a reason.'); end if;
  if chat_report.id is null or jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 11 then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;
  select * into f from public.chat_facts x where x.id = message and x.chat_id = chat and x.kind <> 'system';
  if not found then return public._pt_err('not_found', 'This message is too old to report.'); end if;
  if f.sender is not distinct from me then return public._pt_err('not_valid', 'This is your own message.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if (select count(*) from public.chat_reports r where r.by_id = me and r.at > now() - interval '24 hours') >= 10 then
    return public._pt_err('too_fast', 'You can send 10 reports a day. Please contact the club.');
  end if;
  if exists (select 1 from public.chat_reports r where r.by_id = me and r.message_id = message and r.closed_at is null) then return jsonb_build_object('ok', true); end if;

  -- Only messages this person could see: from their time in the group, or proven by its secret part (they were in it before, and joined again).
  with given as (
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, x.file, x.kind, i.type, i.name, case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body) end as match
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt, e ->> 'type' as type, e ->> 'name' as name from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between case when x.file is null then 1 else 0 end and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at))
    || case when s.file is null then '{}'::jsonb else jsonb_build_object('kind', s.kind, 'type', left(s.type, 100), 'name', left(public._chat_clean_name(s.name), 120)) end order by s.no) into kept
  from seen s where s.n <= 5;
  if not coalesce(kept @> jsonb_build_array(jsonb_build_object('id', message)), false) then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;

  select * into p from public.profiles x where x.id = f.sender;
  insert into public.chat_reports (id, by_id, chat_id, chat, message_id, sender, rank, shown, registered, card, reason, note, items)
  values (chat_report.id, me, f.chat_id, (select k.name from public.chats k where k.id = f.chat_id), message, f.sender, coalesce(public._chat_rank(f.sender), 0),
    coalesce(public._chat_name(p), 'Former member'), p.name, p.member_no, chat_report.reason, nullif(words, ''), kept);
  return jsonb_build_object('ok', true);
end;
$$;

-- The reporter's phone brings the file of the reported message, right after the report.
create or replace function public.chat_report_file_start(report uuid, size integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  x text;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into r from public.chat_reports q where q.id = report and q.by_id = me and q.closed_at is null;
  x := (select f.file from public.chat_facts f where f.id = r.message_id);
  if x is null then return public._pt_err('not_found', 'This report needs no file.'); end if;
  if size is null or size not between 1 and 10485760 then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  delete from public.chat_files_waiting f where f.report_id = r.id and f.ready_at is null and public._chat_file_there(f.id, f.size);
  insert into public.chat_files_waiting as f (why, message_id, report_id, chat_id, sender, print, size) values ('report', r.message_id, r.id, r.chat_id, me, x, size + 28)
    on conflict (report_id) where why = 'report' do update set size = case when f.ready_at is null then excluded.size else f.size end returning * into w;
  return jsonb_build_object('ok', true, 'path', w.id, 'done', w.ready_at is not null);
end;
$$;
create or replace function public.chat_report_file_done(report uuid, key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w public.chat_files_waiting;
begin
  select * into w from public.chat_files_waiting f where f.report_id = report and f.sender = me for update;
  if me is null or not found then return public._pt_err('not_found', 'This report needs no file.'); end if;
  if w.ready_at is not null then return jsonb_build_object('ok', true); end if;
  if coalesce(chat_report_file_done.key, '') !~ '^[0-9a-f]{64}$' or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  update public.chat_files_waiting f set ready_at = now(), key = chat_report_file_done.key where f.id = w.id;
  return jsonb_build_object('ok', true);
end;
$$;
-- For the staff who may read the report. The print proves on their side that it is the file that was sent.
create or replace function public.chat_report_file(report uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  select * into r from public.chat_reports q where q.id = report;
  if not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  select * into w from public.chat_files_waiting f where f.report_id = r.id and f.ready_at is not null;
  if not found then return public._pt_err('no_file', case when r.closed_at is null then 'The reporter''s phone hasn''t sent the file, or didn''t have it.' else 'The file was deleted when the report was closed.' end); end if;
  perform public._chat_note('reported file opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true, 'path', w.id, 'key', w.key, 'print', w.print, 'size', w.size - 28);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. A group's picture
-- ---------------------------------------------------------------------------
-- It travels like a message and isn't kept here (D3): each phone keeps it. quiet: the same one once more, for people who were just added.
create or replace function public.chat_picture(chat uuid, id uuid, picture text, quiet boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  no jsonb;
begin
  if not public._chat_runs(chat, me) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if exists (select 1 from public.chat_facts f where f.id = chat_picture.id) then return jsonb_build_object('ok', true); end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if not public._chat_files_on('file') then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if chat_picture.id is null or char_length(coalesce(picture, '')) > 40000 or coalesce(picture, '') !~ '^[A-Za-z0-9+/]*={0,2}$' then return public._pt_err('not_valid', 'This picture can''t be used.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  perform public._chat_put(chat, chat_picture.id, me, 'system', case when not coalesce(quiet, false) then (select public._chat_name(p) from public.profiles p where p.id = me)
    || case when coalesce(picture, '') = '' then ' took the group''s picture away' else ' changed the group''s picture' end end, null, null,
    jsonb_build_object('what', 'picture', 'quiet', coalesce(quiet, false), 'picture', nullif(picture, '')));
  if not coalesce(quiet, false) then perform public._chat_note('picture changed', null, null, null, chat); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. The storage: who may put, fetch and delete which object
-- ---------------------------------------------------------------------------
create or replace function public.chat_file_can_put(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.has_perm('chat.use') and exists (select 1 from public.chat_files_waiting f where f.id::text = chat_file_can_put.name and f.sender = public._chat_me() and f.ready_at is null and f.at > now() - interval '1 day');
$$;
create or replace function public.chat_file_can_get(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_me() is not null and (exists (select 1 from public.chat_file_trash t where t.id::text = chat_file_can_get.name and t.taken_by = public._chat_me())     -- needed to delete it
    or public.has_perm('chat.use') and exists (select 1 from public.chat_files_waiting f join public.chat_file_needs n on n.file_id = f.id
      join public.chat_phones p on p.id = n.phone_id and p.person_id = public._chat_me() and p.out_at is null
      join public.chat_people m on m.chat_id = f.chat_id and m.person_id = p.person_id and m.left_at is null and m.shut_at is null
      where f.id::text = chat_file_can_get.name and f.ready_at is not null)
    or exists (select 1 from public.chat_files_waiting f join public.chat_reports r on r.id = f.report_id where f.id::text = chat_file_can_get.name and f.ready_at is not null and public._chat_sees(r, public._chat_me())));
$$;
create or replace function public.chat_file_can_bin(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_me() is not null and exists (select 1 from public.chat_file_trash t where t.id::text = chat_file_can_bin.name and t.taken_by = public._chat_me());
$$;

do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'storage' and table_name = 'buckets' and column_name = 'file_size_limit') then
    raise notice 'No Supabase storage here: chat works without files.';
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('chat-files', 'chat-files', false, 10485788, array['application/octet-stream'])
    on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  drop policy if exists "chat files: put" on storage.objects;
  create policy "chat files: put" on storage.objects for insert to authenticated with check (bucket_id = 'chat-files' and public.chat_file_can_put(name));
  drop policy if exists "chat files: get" on storage.objects;
  create policy "chat files: get" on storage.objects for select to authenticated using (bucket_id = 'chat-files' and public.chat_file_can_get(name));
  drop policy if exists "chat files: bin" on storage.objects;
  create policy "chat files: bin" on storage.objects for delete to authenticated using (bucket_id = 'chat-files' and public.chat_file_can_bin(name));
end $$;

-- ---------------------------------------------------------------------------
-- 10. Who may call what
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Voice messages in chat (same as migrations/029_chat_voice.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub step 029: voice messages in chat, 2 minutes at most.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 028. Running it again changes nothing. The way back: supabase/undo/029_chat_voice.sql
--
-- docs/chat.md section 8 is the plan, docs/chat-voice.md says what is built and why.
--
-- * A voice message is a file, so all of 028 holds for it: locked by the phone that sends it, fetched, checked, and then gone from here.
-- * Here are only its own switch and its own limits: AAC sound, 1 MB, 60 a day. The server can't listen, because the sound is locked. The
--   phone that receives it counts the sound's frames, so its length is never believed.
--
-- RUN THIS FILE AGAIN after re-running 028. The check at the end says so.
-- =====================================================================

insert into public.features (key, label, about, sort) values
  ('chat_voice', 'Voice messages in chat', 'Nobody can send a voice message. What was sent before still arrives and can be played.', 103)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- As in 028, plus voice.
create or replace function public._chat_file_rule(me uuid, kind text, type text, size integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if kind = 'voice' then
    if not public._chat_files_on(kind) then return public._pt_err('off', 'Voice messages are turned off right now.'); end if;
    if type is distinct from 'audio/aac' then return public._pt_err('not_valid', 'This kind of file can''t be sent.'); end if;
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This voice message is too long (2 minutes at most).'); end if;
    if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'voice' and f.file is not null and f.at > now() - interval '24 hours') >= 60 then
      return public._pt_err('too_many', 'You can send 60 voice messages a day.');
    end if;
    return null;
  end if;
  if kind is distinct from 'file' then return public._pt_err('not_valid', 'This can''t be sent.'); end if;
  if not public._chat_files_on(kind) then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if type in ('image/jpeg', 'image/png', 'image/webp') then
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This photo is too large (1 MB at most).'); end if;
  elsif type in ('application/pdf', 'text/plain', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.presentationml.presentation') then
    if coalesce(size, 0) not between 1 and 10485760 then return public._pt_err('not_valid', 'This document is too large (10 MB at most).'); end if;
  else return public._pt_err('not_valid', 'This kind of file can''t be sent.');
  end if;
  if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'file' and f.file is not null and f.at > now() - interval '24 hours') >= 30 then
    return public._pt_err('too_many', 'You can send 30 photos and documents a day.');
  end if;
  return null;
end;
$$;

-- As in 028, plus the switch, so that the phones show the microphone only while it works.
create or replace function public._chat_file_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_files_on('file'), 'voice', public._chat_files_on('voice'), 'rn', public._chat_file_last_removal(),
    'wait', (select coalesce(jsonb_object_agg(q.phone_id, q.n), '{}'::jsonb) from (select n.phone_id, count(*) as n from public.chat_phones p join public.chat_file_needs n on n.phone_id = p.id
        join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
        join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where p.person_id = me and p.out_at is null group by n.phone_id) q),
    'asks', (select count(distinct a.message_id) from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me
      and exists (select 1 from public.chat_phones p where p.person_id = me and p.out_at is null and not (p.id = any (a.cant)))),
    'trash', (select count(*) from public.chat_file_trash t where t.taken_at is null or t.taken_at < now() - interval '1 hour'));
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Club chat and one to one (same as migrations/030_chat_direct.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub step 030: the club chat (one member and the club's staff) and one to one (staff and one person).
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 029. Running it again changes nothing. The way back: supabase/undo/030_chat_direct.sql
--
-- docs/chat-direct.md says what is built and why.
--
-- * Both are ordinary chats with one more word, "sort". So passing on, files, voice, reports, stops and alerts work as in a group.
-- * Members can't write to each other one to one (D1): one of the two is always staff.
-- * A club chat has every staff member who may answer. Whoever joins the staff comes in, whoever leaves it goes out, and the chat goes
--   from their phone the next time it connects.
--
-- RUN THIS FILE AGAIN after re-running 023, 024 or 028. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch, the permission and the tables
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_direct', 'Club chat and one to one', 'Members can''t write to the club, and staff can''t write to one person. Group chats go on.', 101)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.direct', 'chat', 'Read and answer the club chat, and write to one person', 476, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat_direct' where key = 'chat.direct';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'chat.direct'
on conflict (role, perm) do nothing;

-- sort: 'club' is one member and the club's staff, 'direct' is two people. Neither has an owner. with_id: the member, or the person who was
-- written to. When that account is deleted the chat goes with it here; what phones have stays there.
alter table public.chats add column if not exists sort text not null default 'group' check (sort in ('group', 'club', 'direct'));
alter table public.chats add column if not exists with_id uuid references public.profiles (id) on delete cascade;
alter table public.chats add column if not exists opened_by uuid references public.profiles (id) on delete cascade;
create unique index if not exists chats_one_club on public.chats (with_id) where sort = 'club';
create unique index if not exists chats_one_pair on public.chats (least(with_id, opened_by), greatest(with_id, opened_by)) where sort = 'direct';

-- Somebody isn't staff any more: these chats go from their phones. staff_keep true: they stay there instead.
alter table public.chat_settings add column if not exists staff_keep boolean not null default false;
create table if not exists public.chat_wipes (
  person_id uuid not null references public.profiles (id) on delete cascade,
  chat_id   uuid not null,
  at        timestamptz not null default now(),
  primary key (person_id, chat_id)
);
alter table public.chat_wipes enable row level security;
revoke all on public.chat_wipes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Who is in these chats
-- ---------------------------------------------------------------------------
create or replace function public._chat_talk_on() returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = 'chat_direct'), false); $$;

create or replace function public._chat_answers(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select public._is_staff_account(person) and public._chat_may(person, 'chat.direct'); $$;

-- What every pull says: is it on, may I write to one person, and which chats this phone has to drop.
create or replace function public._chat_talk_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_talk_on(), 'may', public._chat_talk_on() and public._chat_answers(me),
    'wipe', (select coalesce(jsonb_agg(w.chat_id order by w.at), '[]'::jsonb) from public.chat_wipes w where w.person_id = me));
$$;

-- Out, without a line in the chat: it isn't the member's business who leaves the staff. Call it with the chat's row locked.
create or replace function public._chat_staff_out(p_chat uuid, person uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select s.staff_keep from public.chat_settings s where s.id) then
    update public.chat_people m set left_at = now(), left_how = 'removed', left_no = k.last_no from public.chats k
    where k.id = m.chat_id and m.chat_id = p_chat and m.person_id = person and m.left_at is null;
  else
    delete from public.chat_got g using public.chat_phones f where f.id = g.phone_id and f.person_id = person and g.chat_id = p_chat;
    delete from public.chat_people m where m.chat_id = p_chat and m.person_id = person;
    insert into public.chat_wipes (person_id, chat_id) values (person, p_chat) on conflict do nothing;
  end if;
  update public.chats set rev = rev + 1 where id = p_chat;
  perform public._chat_trim(p_chat);
  perform public._chat_signal(p_chat, 0, person);
end;
$$;

-- Puts one person where they belong: every club chat has all staff who may answer, and nobody else. New ones see from now on.
create or replace function public._chat_staff_sync(person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  yes boolean := public._chat_answers(person);
  staff boolean := public._is_staff_account(person);
  c record;
begin
  for c in select k.id, k.sort, case when k.opened_by = person then k.with_id else k.opened_by end as other from public.chats k
           left join public.chat_people m on m.chat_id = k.id and m.person_id = person and m.left_at is null
           where (k.sort = 'club' and k.with_id <> person and yes <> (m.person_id is not null))
              or (k.sort = 'direct' and not staff and k.opened_by = person and m.person_id is not null)
           order by k.id for update of k loop
    if c.sort = 'direct' then
      if public._is_staff_account(c.other) then                                       -- two staff: the other one is still there
        update public.chats set opened_by = c.other, with_id = person, rev = rev + 1 where id = c.id;
      else
        perform public._chat_staff_out(c.id, person);
        update public.chats set closed_at = coalesce(closed_at, now()) where id = c.id;
      end if;
    elsif yes then
      perform public._chat_join(c.id, person);
      delete from public.chat_wipes w where w.person_id = person and w.chat_id = c.id;
      update public.chats set rev = rev + 1 where id = c.id;
      perform public._chat_signal(c.id, 0, person);
    else
      perform public._chat_staff_out(c.id, person);
    end if;
  end loop;
  delete from public.chat_wipes where at < now() - interval '12 months';
end;
$$;

create or replace function public._chat_staff_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public._chat_staff_sync(new.id);
  return null;
end;
$$;
drop trigger if exists chat_staff_changed on public.profiles;
create trigger chat_staff_changed after update on public.profiles for each row
  when ((old.status, old.is_admin, old.is_super_admin, old.is_developer) is distinct from (new.status, new.is_admin, new.is_super_admin, new.is_developer))
  execute function public._chat_staff_changed();

-- The box "Read and answer the club chat" was ticked or unticked for a role.
create or replace function public._chat_direct_ticked() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p record;
begin
  for p in select x.id from public.profiles x where x.is_admin union select m.person_id from public.chat_people m join public.chats k on k.id = m.chat_id and k.sort = 'club' and k.with_id <> m.person_id where m.left_at is null loop
    perform public._chat_staff_sync(p.id);
  end loop;
  return null;
end;
$$;
drop trigger if exists chat_direct_ticked on public.role_permissions;
create trigger chat_direct_ticked after update on public.role_permissions for each row
  when (new.perm = 'chat.direct' and old.granted is distinct from new.granted) execute function public._chat_direct_ticked();

-- ---------------------------------------------------------------------------
-- 3. Opening them
-- ---------------------------------------------------------------------------
-- A member's chat with the club: one, for good. chat: the id for a new one, made by the app, so a second try opens no second chat.
create or replace function public.chat_club(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  k public.chats;
  p record;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not public._chat_talk_on() then return public._pt_err('off', 'Writing to the club is turned off right now.'); end if;
  if public._is_staff_account(me) then return public._pt_err('staff', 'You are staff. Write to a person or open a group.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select * into k from public.chats x where x.sort = 'club' and x.with_id = me for update;
  if not found then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if not exists (select 1 from public.profiles x where x.is_admin and x.status = 'approved' and public._chat_answers(x.id)) then
      return public._pt_err('nobody', 'Nobody at the club can answer here yet.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id) values (chat, 'Club chat', 0, 'all', null, 'club', me) returning * into k;
    perform public._chat_join(k.id, me);
    for p in select x.id from public.profiles x where x.is_admin and x.id <> me and public._chat_answers(x.id) order by x.registered_at loop perform public._chat_join(k.id, p.id); end loop;
    perform public._chat_line(k.id, 'Everybody on the club''s staff can read this chat and answer in it', jsonb_build_object('what', 'club'), 'club chat opened', (select x.name from public.profiles x where x.id = me));
  elsif k.closed_at is not null then
    update public.chats x set closed_at = null, rev = rev + 1 where x.id = k.id;
  end if;
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then                                                   -- from both phones at the same moment
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'club' and x.with_id = me));
end;
$$;

-- Staff write to one person. A pair has one chat, whoever starts it.
create or replace function public.chat_direct(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  theirs text;
  k public.chats;
  m record;
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.direct') and public._is_staff_account(me)) then return public._chat_no('You can''t write to one person right now.'); end if;
  if person = me then return public._pt_err('self', 'Choose somebody else.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into theirs from public.profiles p where p.id = person and p.status = 'approved' and public._chat_in_trial(p.id);
  if theirs is null then return public._pt_err('not_found', 'This person doesn''t have chat right now.'); end if;
  select * into k from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person) for update;
  if not found then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if (select count(*) from public.chats x where x.sort = 'direct' and x.opened_by = me and x.opened_at > now() - interval '24 hours') >= 30 then
      return public._pt_err('too_many', 'You can start 30 one-to-one chats a day.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id, opened_by) values (chat, 'One to one', 1, 'all', null, 'direct', person, me) returning * into k;
    perform public._chat_join(k.id, me);
    perform public._chat_join(k.id, person);
    perform public._chat_line(k.id, shown || ' started this chat', jsonb_build_object('what', 'opened'), 'one to one opened', theirs);
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  -- Whoever left doesn't want it. Only they can come back.
  if exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = person and x.left_how = 'left' and x.left_at is not null) then
    return public._pt_err('they_left', theirs || ' left this chat.');
  end if;
  if k.closed_at is not null or exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = me and x.left_at is not null) then
    for m in select v.id from (values (me), (person)) v(id) where not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = v.id and x.left_at is null) loop
      perform public._chat_join(k.id, m.id);
      delete from public.chat_wipes w where w.person_id = m.id and w.chat_id = k.id;
    end loop;
    update public.chats x set closed_at = null, opened_by = me, with_id = person, rev = rev + 1 where x.id = k.id;
    perform public._chat_line(k.id, shown || ' opened this chat again', jsonb_build_object('what', 'reopened'), 'one to one opened again', theirs);
  end if;
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person)));
end;
$$;

-- What happens to these chats on the phones of somebody who isn't staff any more. Without a value it only says how it is set.
create or replace function public.chat_staff_keep(keep boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  if keep is not null then
    update public.chat_settings s set staff_keep = keep where s.id and s.staff_keep <> keep;
    if found then perform public._chat_note('settings changed', null, case when keep then 'former staff keep club chats' else 'former staff lose club chats' end); end if;
  end if;
  return (select jsonb_build_object('ok', true, 'keep', s.staff_keep) from public.chat_settings s where s.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. As before, plus the word "sort"
-- ---------------------------------------------------------------------------
-- 023: what a phone shows. The name is the other side's.
create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('sort', c.sort, 'with', c.with_id, 'name', case
      when c.sort = 'club' and c.with_id = me then 'The club'
      when c.sort <> 'group' then coalesce((select public._chat_name(p) from public.profiles p where p.id = case when c.with_id = me then c.opened_by else c.with_id end), c.name)
      else c.name end, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

create or replace function public._chat_runs(p_chat uuid, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and public.has_perm('chat.use') and public.has_perm('chat.open_groups')
    and exists (select 1 from public.chats where id = p_chat and sort = 'group')      -- a club chat and one to one have no one who runs them
    and exists (select 1 from public.chat_people where chat_id = p_chat and person_id = me and left_at is null);
$$;

create or replace function public._chat_why_not(p_chat uuid, me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.chats;
  halt jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into c from public.chats k where k.id = p_chat
    and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me and m.left_at is null);
  if not found then
    if exists (select 1 from public.chat_people m where m.chat_id = p_chat and m.person_id = me) then return public._pt_err('not_in', 'You are not in this group any more.'); end if;
    return public._chat_unknown();
  end if;
  if c.closed_at is not null then return public._pt_err('closed', case c.sort when 'group' then 'This group is closed.' else 'This chat is closed.' end); end if;
  if c.sort <> 'group' and not public._chat_talk_on() then return public._pt_err('off', 'Writing to one person or to the club is turned off right now.'); end if;
  -- One of the two must be staff who may write to one person. Unticking the box stops it, and ticking it again brings it back.
  if c.sort = 'direct' and not exists (select 1 from public.chat_people m where m.chat_id = c.id and m.left_at is null and public._is_staff_account(m.person_id) and public._chat_may(m.person_id, 'chat.direct')) then
    return public._pt_err('not_allowed', 'Writing to one person is turned off right now.');
  end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

create or replace function public.chat_leave(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  if not found then return public._chat_unknown(); end if;
  if (select k.sort from public.chats k where k.id = chat) = 'club' then return public._pt_err('club', 'This is the chat with the club. It stays, and nobody has to write in it.'); end if;
  perform public._chat_out(chat, me, 'left');
  update public.chats k set closed_at = now(), rev = rev + 1 where k.id = chat and k.sort = 'direct' and k.closed_at is null;   -- nobody writes to an empty chair
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
begin
  if me is null or not (public.has_perm('chat.use') and (public.has_perm('chat.open_groups') or public.has_perm('chat.direct'))) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me and public._chat_in_trial(p.id)
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

-- 024: the website's list has groups only. Who writes to whom isn't everybody's business (D2).
create or replace function public.chat_groups_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not (public.has_perm('chat.moderate') or public.has_perm('chat.open_groups')) then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'may_close', public.has_perm('chat.settings'), 'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'who', k.who,
      'opened', public._chat_ms(k.opened_at), 'closed', public._chat_ms(k.closed_at), 'last', (select public._chat_ms(max(f.at)) from public.chat_facts f where f.chat_id = k.id and f.kind <> 'system'),
      'owner', (select p.name from public.profiles p where p.id = k.owner_id),
      'people', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = k.id and m.left_at is null)) order by k.closed_at nulls first, k.name), '[]'::jsonb)
    from public.chats k where k.sort = 'group'));
end;
$$;

-- 028
create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'files', public._chat_file_care(me), 'talk', public._chat_talk_care(me),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;

create or replace function public.chat_removals(phone uuid, after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  return jsonb_build_object('wipe', public._chat_talk_care(me) -> 'wipe', 'ok', true, 'removals', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'print', q.print) order by q.no), '[]'::jsonb)
    from (select r.no, r.print from public.chat_removed_files r where r.no > coalesce(chat_removals.after, 0) order by r.no limit 500) q));
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Editing, names and the pinned message (same as migrations/031_chat_more.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub step 031: editing a chat message, names with @, and a pinned message.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 030. Running it again changes nothing. The way back: supabase/undo/031_chat_more.sql
--
-- docs/chat-more.md says what is built and why.
--
-- * An edit and a pin are events with a number, like a line "Gallen added Mei". So they wait for a phone that is away, and are dropped when
--   every phone has them. The server keeps no words.
--
-- RUN THIS FILE AGAIN after re-running 023, 024, 028 or 030. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switches and the columns
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_edit', 'Editing chat messages', 'Nobody can edit a message they sent. What was edited before stays edited.', 105),
  ('chat_mentions', 'Names in chat messages', 'Nobody can mention somebody with @. Messages with names in them go on as plain text.', 106),
  ('chat_pin', 'Pinned message in groups', 'Staff can''t pin a message on top of a group. One that is pinned stays until staff take it away.', 107)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- of_id: the message that an edit or a pin is about. An edit's print is made with that message's id, so a report can prove the new words too.
alter table public.chat_facts add column if not exists of_id uuid;
create index if not exists chat_facts_of on public.chat_facts (of_id) where of_id is not null;
-- Which message is pinned. Its words are on the phones only.
alter table public.chats add column if not exists pin_id uuid;

create or replace function public._chat_more_on(k text) returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = k), false); $$;

-- ---------------------------------------------------------------------------
-- 2. Names
-- ---------------------------------------------------------------------------
-- Who is mentioned: people who are in this chat now and whose name stands in the words after an @. Everybody else is left out without a word.
create or replace function public._chat_mentioned(p_chat uuid, me uuid, words text, who uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when count(*) > 0 and public._chat_more_on('chat_mentions') then jsonb_build_object('mentions', jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name))) end
  from (select p.id, public._chat_name(p) as name from public.chat_people m join public.profiles p on p.id = m.person_id
        where m.chat_id = p_chat and m.left_at is null and m.person_id <> me and m.person_id = any (coalesce(who, '{}')) and position('@' || public._chat_name(p) in words) > 0
        order by p.id limit 10) q;
$$;

-- 023, with the names. A new parameter makes a new function, so the old one goes first.
drop function if exists public.chat_push(uuid, uuid, text, text, uuid);
create or replace function public.chat_push(chat uuid, id uuid, body text, salt text, reply_to uuid default null, mentions uuid[] default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  no jsonb;
  n bigint;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  select * into old from public.chat_facts f where f.id = chat_push.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if chat_push.id is null or salt is null or salt !~ '^[0-9a-f]{32}$' then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if body is null or trim(body) = '' then return public._pt_err('not_valid', 'Write something first.'); end if;
  if char_length(body) > 2000 then return public._pt_err('not_valid', 'This message is too long (2,000 characters at most).'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  n := public._chat_put(chat, chat_push.id, me, 'text', body, salt, reply_to, public._chat_mentioned(chat, me, body, mentions));
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()));
exception when unique_violation then
  return public._pt_err('not_valid', 'This message can''t be sent.');   -- the same id at the same moment in another group
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Editing
-- ---------------------------------------------------------------------------
-- New words for a message of mine, for 15 minutes. It is an event with its own number, so a phone that was away gets it like a message.
-- The phone makes the id; the same id again gets the first answer.
create or replace function public.chat_change(id uuid, message uuid, body text, salt text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  no jsonb;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = message) for update;
  select * into x from public.chat_facts f where f.id = message;
  if not found or x.sender is distinct from me or x.kind <> 'text' then return public._pt_err('not_found', 'This message can''t be edited.'); end if;
  if exists (select 1 from public.chat_facts f where f.id = chat_change.id) then
    if exists (select 1 from public.chat_facts f where f.id = chat_change.id and f.of_id = message and f.sender = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This message can''t be edited.');
  end if;
  no := public._chat_why_not(x.chat_id, me);
  if no is not null then return no; end if;
  if not public._chat_more_on('chat_edit') then return public._pt_err('off', 'Editing messages is turned off right now.'); end if;
  if x.gone_no is not null then return public._pt_err('gone', 'This message was deleted.'); end if;
  if x.at < now() - interval '15 minutes' then return public._pt_err('too_late', 'A message can be edited for 15 minutes after it was sent.'); end if;
  if chat_change.id is null or salt is null or salt !~ '^[0-9a-f]{32}$' then return public._pt_err('not_valid', 'This message can''t be edited.'); end if;
  if body is null or trim(body) = '' then return public._pt_err('not_valid', 'Write something first.'); end if;
  if char_length(body) > 2000 then return public._pt_err('not_valid', 'This message is too long (2,000 characters at most).'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  perform public._chat_put(x.chat_id, chat_change.id, me, 'system', null, null, null, jsonb_build_object('what', 'edit', 'of', message, 'body', body, 'salt', salt));
  update public.chat_facts f set of_id = message, print = public._chat_print(message, salt, body) where f.id = chat_change.id;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. The pinned message
-- ---------------------------------------------------------------------------
-- One for each group, by staff who run it. The words come from the pinning phone and travel like a message, and the server only lets them
-- through when they are the words of that message, as it stands now. message null: take it away. quiet: the same once more, for people who were just added.
create or replace function public.chat_pin(chat uuid, id uuid, message uuid default null, body text default null, salt text default null, quiet boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  my_name text;
  c public.chats;
  x public.chat_facts;
  last text;
  no jsonb;
  again boolean := coalesce(quiet, false);
begin
  if not public._chat_runs(chat, me) then return public._chat_unknown(); end if;
  select * into c from public.chats k where k.id = chat for update;
  if exists (select 1 from public.chat_facts f where f.id = chat_pin.id and f.chat_id = chat and f.sender = me) then return jsonb_build_object('ok', true); end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if chat_pin.id is null then return public._pt_err('not_valid', 'This message can''t be pinned.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into my_name from public.profiles p where p.id = me;
  if message is null then
    if c.pin_id is null then return jsonb_build_object('ok', true); end if;
    update public.chats k set pin_id = null, rev = k.rev + 1 where k.id = chat;
    perform public._chat_put(chat, chat_pin.id, me, 'system', my_name || ' took the pinned message away', null, null, jsonb_build_object('what', 'pin'));
    perform public._chat_note('pinned message taken away', null, null, null, chat);
    return jsonb_build_object('ok', true);
  end if;
  if not public._chat_more_on('chat_pin') then return public._pt_err('off', 'Pinning messages is turned off right now.'); end if;
  if again and c.pin_id is distinct from message then return jsonb_build_object('ok', true); end if;      -- another one was pinned meanwhile
  select * into x from public.chat_facts f where f.id = message and f.chat_id = chat and f.kind = 'text' and f.gone_no is null;
  if not found then return public._pt_err('not_found', 'This message can''t be pinned.'); end if;
  select e.print into last from public.chat_facts e where e.of_id = message and e.print is not null order by e.no desc limit 1;
  if coalesce(last, x.print) is distinct from public._chat_print(message, coalesce(salt, ''), coalesce(body, '')) then
    return public._pt_err('not_valid', 'This phone doesn''t have the newest words of this message. Please try again.');
  end if;
  if not again then update public.chats k set pin_id = message, rev = k.rev + 1 where k.id = chat; end if;
  perform public._chat_put(chat, chat_pin.id, me, 'system', case when not again then my_name || ' pinned a message' end, null, null,
    jsonb_build_object('what', 'pin', 'of', message, 'by', x.sender, 'at', public._chat_ms(x.at), 'body', body, 'salt', salt));
  update public.chat_facts f set of_id = message where f.id = chat_pin.id;
  if not again then perform public._chat_note('message pinned', null, null, null, chat); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. As before, plus the pin and the edits
-- ---------------------------------------------------------------------------
-- 030
create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('sort', c.sort, 'with', c.with_id, 'name', case
      when c.sort = 'club' and c.with_id = me then 'The club'
      when c.sort <> 'group' then coalesce((select public._chat_name(p) from public.profiles p where p.id = case when c.with_id = me then c.opened_by else c.with_id end), c.name)
      else c.name end, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev, 'pin', c.pin_id,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'files', public._chat_file_care(me), 'talk', public._chat_talk_care(me),
    'more', jsonb_build_object('edit', public._chat_more_on('chat_edit'), 'mention', public._chat_more_on('chat_mentions'), 'pin', public._chat_more_on('chat_pin')),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;

-- 023
create or replace function public._chat_gone(p_id uuid, p_by text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c uuid := (select chat_id from public.chat_facts where id = p_id);
  n bigint;
begin
  update public.chats set gone_no = gone_no + 1 where id = c returning gone_no into n;
  update public.chat_facts set gone_no = n, gone_by = p_by where id = p_id;
  -- The words in an edit or a pin that still wait go too (R5), and nothing stays pinned that is deleted.
  update public.chat_waiting w set data = w.data - 'body' - 'salt' from public.chat_facts f where f.of_id = p_id and w.id = f.id and w.chat_id = c;
  update public.chats set pin_id = null, rev = rev + 1 where id = c and pin_id = p_id;
  update public.chat_waiting set body = null, salt = null, reply_to = null, data = null where id = p_id and chat_id = c;
  perform public._chat_signal(c, 0);
end;
$$;

-- 028: the words after an edit are proven too, and staff see what it said before.
create or replace function public.chat_report(id uuid, chat uuid, message uuid, reason text, note text, items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  mine public.chat_people;
  f public.chat_facts;
  p public.profiles;
  kept jsonb;
  words text := left(public._chat_clean_name(note), 300);
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if exists (select 1 from public.chat_reports r where r.id = chat_report.id) then
    if exists (select 1 from public.chat_reports r where r.id = chat_report.id and r.by_id = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This report can''t be sent.');
  end if;
  select * into mine from public.chat_people m where m.chat_id = chat and m.person_id = me;
  if not found then return public._chat_unknown(); end if;
  if coalesce(reason, '') not in ('rude', 'spam', 'unsuitable', 'other') then return public._pt_err('not_valid', 'Pick a reason.'); end if;
  if chat_report.id is null or jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 11 then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;
  select * into f from public.chat_facts x where x.id = message and x.chat_id = chat and x.kind <> 'system';
  if not found then return public._pt_err('not_found', 'This message is too old to report.'); end if;
  if f.sender is not distinct from me then return public._pt_err('not_valid', 'This is your own message.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if (select count(*) from public.chat_reports r where r.by_id = me and r.at > now() - interval '24 hours') >= 10 then
    return public._pt_err('too_fast', 'You can send 10 reports a day. Please contact the club.');
  end if;
  if exists (select 1 from public.chat_reports r where r.by_id = me and r.message_id = message and r.closed_at is null) then return jsonb_build_object('ok', true); end if;

  -- Only messages this person could see: from their time in the group, or proven by its secret part (they were in it before, and joined again).
  with given as (
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, x.file, x.kind, i.type, i.name,
      case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body)
        or exists (select 1 from public.chat_facts e where e.of_id = x.id and e.print = public._chat_print(x.id, i.salt, i.body)) end as match,
      -- What it said before it was edited, only when that is proven.
      case when char_length(i.first) between 1 and 2000 and i.first_salt ~ '^[0-9a-f]{32}$' and x.print = public._chat_print(x.id, i.first_salt, i.first) then i.first end as first
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt, e ->> 'type' as type, e ->> 'name' as name, e -> 'first' ->> 'body' as first, e -> 'first' ->> 'salt' as first_salt from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between case when x.file is null then 1 else 0 end and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at))
    || case when s.first is null then '{}'::jsonb else jsonb_build_object('first', s.first) end
    || case when s.file is null then '{}'::jsonb else jsonb_build_object('kind', s.kind, 'type', left(s.type, 100), 'name', left(public._chat_clean_name(s.name), 120)) end order by s.no) into kept
  from seen s where s.n <= 5;
  if not coalesce(kept @> jsonb_build_array(jsonb_build_object('id', message)), false) then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;

  select * into p from public.profiles x where x.id = f.sender;
  insert into public.chat_reports (id, by_id, chat_id, chat, message_id, sender, rank, shown, registered, card, reason, note, items)
  values (chat_report.id, me, f.chat_id, (select k.name from public.chats k where k.id = f.chat_id), message, f.sender, coalesce(public._chat_rank(f.sender), 0),
    coalesce(public._chat_name(p), 'Former member'), p.name, p.member_no, chat_report.reason, nullif(words, ''), kept);
  return jsonb_build_object('ok', true);
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Asking for an account to be deleted (same as migrations/032_close_account.sql).
-- ---------------------------------------------------------------------------
-- AnchorClub step 032: a member asks for their account to be deleted, in the app or on the website. Staff check it and do it.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 031. Running it again changes nothing. The way back: supabase/undo/032_close_account.sql
--
-- * Google Play asks for a way inside the app, and for a web page (docs/google-play/1-check-before-you-start.md).
-- * Nothing is deleted by asking. The member can take it back until staff do it, and staff can only do it 7 days later. So somebody who picks
--   up a phone that isn't locked can't delete an account.
-- * An account with points, or with an open Send code, can't be deleted. An account of staff neither: take the role away first.
-- * What stays: movements of points and deals, because other members' history and the club's books need them. The list of points can't be
--   changed by anybody, on purpose, so an email stays in the lines this member made themselves.

create table if not exists public.account_closings (
  member_id uuid primary key references public.profiles (id) on delete cascade,
  asked_at  timestamptz not null default now(),
  note      text check (char_length(note) <= 300)
);
-- What is left of a deleted account: its card number and when. No name, no email.
create table if not exists public.accounts_closed (
  id       bigint generated always as identity primary key,
  card     bigint not null,
  asked_at timestamptz not null,
  at       timestamptz not null default now(),
  by_id    uuid,
  by_email text
);
alter table public.account_closings enable row level security;
alter table public.accounts_closed enable row level security;
revoke all on public.account_closings, public.accounts_closed from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('close_account', 'Asking for an account to be deleted', 'The app and the website tell members to ask the club instead. Requests that are there already can still be handled.', 120)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('members.delete', 'members', 'Delete the account of a member who asked for it', 75, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'members.delete'
on conflict (role, perm) do nothing;

-- For the member: is it on, have I asked, and what would be gone.
create or replace function public.account_close_me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select jsonb_build_object('ok', true, 'on', (select f.is_on from public.features f where f.key = 'close_account'), 'asked', c.asked_at, 'from', c.asked_at + interval '7 days',
      'points', coalesce(a.balance, 0), 'staff', p.is_admin or p.is_super_admin or p.is_developer)
    from public.profiles p left join public.account_closings c on c.member_id = p.id left join public.point_accounts a on a.member_id = p.id
    where p.id = (select auth.uid())), public._pt_err('not_allowed', 'Please log in again.'));
$$;

-- Also for somebody who waits for approval or was rejected: it is their own account.
create or replace function public.account_close_ask(note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
  words text := nullif(trim(regexp_replace(coalesce(note, ''), '[[:cntrl:][:space:]]+', ' ', 'g')), '');
begin
  select * into p from public.profiles x where x.id = (select auth.uid());
  if not found then return public._pt_err('not_allowed', 'Please log in again.'); end if;
  if not (select f.is_on from public.features f where f.key = 'close_account') then return public._pt_err('off', 'Please ask the club. Message us on WhatsApp.'); end if;
  if p.is_admin or p.is_super_admin or p.is_developer then return public._pt_err('staff', 'You are on the club''s staff. Ask a Super Admin to take your role away first.'); end if;
  if char_length(words) > 300 then return public._pt_err('not_valid', 'Use 300 characters at most.'); end if;
  insert into public.account_closings (member_id, note) values (p.id, words) on conflict (member_id) do nothing;      -- asking again doesn't start the 7 days again
  return public.account_close_me();
end;
$$;

create or replace function public.account_close_stop() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then return public._pt_err('not_allowed', 'Please log in again.'); end if;
  delete from public.account_closings where member_id = (select auth.uid());
  return public.account_close_me();
end;
$$;

-- For staff: who asked, oldest first, and what stands in the way.
create or replace function public.account_closings_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_perm('members.delete') then return public._pt_err('not_admin', 'You can''t delete accounts.'); end if;
  return jsonb_build_object('ok', true, 'asked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'card', p.member_no, 'phone', p.phone, 'note', c.note, 'asked', c.asked_at,
      'from', c.asked_at + interval '7 days', 'ready', c.asked_at <= now() - interval '7 days', 'points', coalesce(a.balance, 0), 'staff', p.is_admin or p.is_super_admin or p.is_developer,
      'code', exists (select 1 from public.point_codes o where o.creator_id = p.id and o.kind = 'gift' and o.status = 'open')) order by c.asked_at), '[]'::jsonb)
    from public.account_closings c join public.profiles p on p.id = c.member_id left join public.point_accounts a on a.member_id = p.id),
    'closed', (select coalesce(jsonb_agg(q.j order by q.id desc), '[]'::jsonb) from (select d.id, jsonb_build_object('card', d.card, 'at', d.at, 'by', d.by_email) as j from public.accounts_closed d order by d.id desc limit 50) q));
end;
$$;

-- Deletes it for good. card: typed by staff, so that a tap on the wrong line deletes nobody.
create or replace function public.account_close_do(member uuid, card bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.account_closings;
  p public.profiles;
begin
  if not public.has_perm('members.delete') then return public._pt_err('not_admin', 'You can''t delete accounts.'); end if;
  select * into p from public.profiles x where x.id = member for update;
  select * into c from public.account_closings x where x.member_id = member for update;
  if p.id is null or c.member_id is null then return public._pt_err('not_found', 'This member didn''t ask, or took it back.'); end if;
  if p.is_admin or p.is_super_admin or p.is_developer then return public._pt_err('staff', 'This account is on the club''s staff. Take the role away first.'); end if;
  if card is distinct from p.member_no then return public._pt_err('not_valid', 'This isn''t the Earth Card ID No. of this member.'); end if;
  if c.asked_at > now() - interval '7 days' then return public._pt_err('too_early', 'Wait 7 days after they asked. They may change their mind.'); end if;
  if exists (select 1 from public.point_codes o where o.creator_id = member and o.kind = 'gift' and o.status = 'open') then
    return public._pt_err('code', 'This member has an open Send code that holds points. Cancel it first.');
  end if;
  if coalesce((select a.balance from public.point_accounts a where a.member_id = member), 0) <> 0 then
    return public._pt_err('points', 'This member still has points. Ask what should happen with them. The account can be deleted when it has none.');
  end if;
  insert into public.accounts_closed (card, asked_at, by_id, by_email) values (p.member_no, c.asked_at, (select auth.uid()), (select x.email from public.profiles x where x.id = (select auth.uid())));
  update public.member_changes m set member_email = 'Deleted account' where m.member_id = member;
  delete from auth.users u where u.id = member;      -- the login, and with it the profile and all that hangs on it
  return jsonb_build_object('ok', true);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['account_close_me()', 'account_close_ask(text)', 'account_close_stop()', 'account_closings_list()', 'account_close_do(uuid, bigint)'] loop
    execute format('revoke all on function public.%s from public, anon, service_role', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Members write to each other (same as migrations/033_chat_members.sql).
-- ---------------------------------------------------------------------------
-- =====================================================================
-- AnchorClub step 033: members see each other in chat, and write to each other one to one.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 030. Running it again changes nothing. The way back: supabase/undo/033_chat_members.sql
--
-- docs/chat-menu.md says what is built and why. The owner, 27 December 2026: "Yes, all members". It replaces D1.
--
-- * Its own switch, "Members write to each other". With it off everything is as after step 030.
-- * A chat between two members is an ordinary "direct" chat. A chat with somebody of the staff stays under the switch "Club chat and one to one".
-- * Words for somebody whose phone has no chat were dropped without a word to anybody, because the server keeps them only until every phone has them.
--   Now such a chat isn't opened, and a message there comes back as "Not sent".
--
-- RUN THIS FILE AGAIN after re-running 023, 027 or 030. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch, the permission and the column
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_members', 'Members write to each other', 'Members don''t see each other in chat, and can''t write to each other. Groups, the club chat and staff go on.', 102)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.members', 'chat', 'See the members in chat, and write to one of them', 477, true, true, true)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat_members' where key = 'chat.members';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'chat.members'
on conflict (role, perm) do nothing;

-- Who is in a one to one chat as staff, or nobody. When they leave the staff, the chat goes from their phone (030). Until now that was whoever opened it.
do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'chats' and column_name = 'staff_id') then
    alter table public.chats add column staff_id uuid references public.profiles (id) on delete set null;
    update public.chats set staff_id = opened_by where sort = 'direct' and public._is_staff_account(opened_by);
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. The rules
-- ---------------------------------------------------------------------------
create or replace function public._chat_members_on() returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = 'chat_members'), false); $$;

-- A phone that still fetches messages: the same phones that _chat_trim waits for.
create or replace function public._chat_reach(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.chat_phones f where f.person_id = person and f.out_at is null and f.seen_at > now() - interval '90 days');
$$;

-- May these two write to each other? With staff in it, one of the staff must be allowed to write to one person.
create or replace function public._chat_pair(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case when public._is_staff_account(a) or public._is_staff_account(b) then public._chat_talk_on() and (public._chat_answers(a) or public._chat_answers(b))
    else public._chat_members_on() and public._chat_may(a, 'chat.members') and public._chat_may(b, 'chat.members') end;
$$;

-- 030, and: members may, and whether members write to each other.
create or replace function public._chat_talk_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_talk_on(), 'members', public._chat_members_on(),
    'may', public._chat_talk_on() and public._chat_answers(me)
      or public._chat_members_on() and public._chat_may(me, 'chat.members') and (public._chat_talk_on() or not public._is_staff_account(me)),
    'wipe', (select coalesce(jsonb_agg(w.chat_id order by w.at), '[]'::jsonb) from public.chat_wipes w where w.person_id = me));
$$;

-- 030, but a one to one chat goes only from somebody who was in it as staff. A member's own chats stay when their account is stopped and approved again.
create or replace function public._chat_staff_sync(person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  yes boolean := public._chat_answers(person);
  staff boolean := public._is_staff_account(person);
  c record;
begin
  for c in select k.id, k.sort, case when k.opened_by = person then k.with_id else k.opened_by end as other from public.chats k
           left join public.chat_people m on m.chat_id = k.id and m.person_id = person and m.left_at is null
           where (k.sort = 'club' and k.with_id <> person and yes <> (m.person_id is not null))
              or (k.sort = 'direct' and not staff and k.staff_id = person and m.person_id is not null)
           order by k.id for update of k loop
    if c.sort = 'direct' then
      if public._is_staff_account(c.other) then                                       -- two staff: the other one is still there
        update public.chats set staff_id = c.other, rev = rev + 1 where id = c.id;
      else
        perform public._chat_staff_out(c.id, person);
        update public.chats set closed_at = coalesce(closed_at, now()) where id = c.id;
      end if;
    elsif yes then
      perform public._chat_join(c.id, person);
      delete from public.chat_wipes w where w.person_id = person and w.chat_id = c.id;
      update public.chats set rev = rev + 1 where id = c.id;
      perform public._chat_signal(c.id, 0, person);
    else
      perform public._chat_staff_out(c.id, person);
    end if;
  end loop;
  delete from public.chat_wipes where at < now() - interval '12 months';
end;
$$;

-- 030, and members may start one too. A pair has one chat, whoever starts it.
create or replace function public.chat_direct(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  staff boolean := public._is_staff_account(me);
  theirs text;
  there boolean;
  k public.chats;
  m record;
begin
  if me is null or not public.has_perm('chat.use') or not (staff and public.has_perm('chat.direct') or public.has_perm('chat.members')) then
    return public._chat_no('You can''t write to one person right now.');
  end if;
  if person = me then return public._pt_err('self', 'Choose somebody else.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into theirs from public.profiles p where p.id = person and p.status = 'approved' and public._chat_in_trial(p.id);
  if theirs is null then return public._pt_err('not_found', 'This person doesn''t have chat right now.'); end if;
  if not public._chat_pair(me, person) then return public._pt_err('not_allowed', 'You can''t write to this person right now.'); end if;
  select * into k from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person) for update;
  there := found;
  -- It is open for both: nothing to do.
  if there and k.closed_at is null and not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = me and x.left_at is not null) then
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  -- Whoever left doesn't want it. Only they can come back.
  if there and exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = person and x.left_how = 'left' and x.left_at is not null) then
    return public._pt_err('they_left', theirs || ' left this chat.');
  end if;
  if exists (select 1 from public.chat_blocks b where b.person_id = me and b.blocked = person) then
    return public._pt_err('blocked', 'You blocked ' || theirs || '. Unblock them first.');
  end if;
  -- The same words when they blocked me: they aren't told, and neither am I.
  if not public._chat_reach(person) or exists (select 1 from public.chat_blocks b where b.person_id = chat_direct.person and b.blocked = me) then
    return public._pt_err('not_on_chat', theirs || ' isn''t on chat right now, so a message can''t reach them.');
  end if;
  if not there then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if (select count(*) from public.chats x where x.sort = 'direct' and x.opened_by = me and x.opened_at > now() - interval '24 hours') >= (case when staff then 30 else 10 end) then
      return public._pt_err('too_many', 'You can start ' || case when staff then 30 else 10 end || ' one-to-one chats a day.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id, opened_by, staff_id)
    values (chat, 'One to one', 1, 'all', null, 'direct', person, me, case when staff then me when public._is_staff_account(person) then person end) returning * into k;
    perform public._chat_join(k.id, me);
    perform public._chat_join(k.id, person);
    perform public._chat_line(k.id, shown || ' started this chat', jsonb_build_object('what', 'opened'), 'one to one opened', theirs);
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  for m in select v.id from (values (me), (person)) v(id) where not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = v.id and x.left_at is null) loop
    perform public._chat_join(k.id, m.id);
    delete from public.chat_wipes w where w.person_id = m.id and w.chat_id = k.id;
  end loop;
  update public.chats x set closed_at = null, opened_by = me, with_id = person, rev = rev + 1,
    staff_id = case when staff then me when public._is_staff_account(person) then person end where x.id = k.id;
  perform public._chat_line(k.id, shown || ' opened this chat again', jsonb_build_object('what', 'reopened'), 'one to one opened again', theirs);
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person)));
end;
$$;

-- 030, and: two members, and somebody nothing can reach.
create or replace function public._chat_why_not(p_chat uuid, me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.chats;
  halt jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into c from public.chats k where k.id = p_chat
    and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me and m.left_at is null);
  if not found then
    if exists (select 1 from public.chat_people m where m.chat_id = p_chat and m.person_id = me) then return public._pt_err('not_in', 'You are not in this group any more.'); end if;
    return public._chat_unknown();
  end if;
  if c.closed_at is not null then return public._pt_err('closed', case c.sort when 'group' then 'This group is closed.' else 'This chat is closed.' end); end if;
  if c.sort = 'club' and not public._chat_talk_on() then return public._pt_err('off', 'Writing to one person or to the club is turned off right now.'); end if;
  -- Unticking a box or turning a switch off stops it, and the other way round brings it back.
  if c.sort = 'direct' and not public._chat_pair(c.opened_by, c.with_id) then return public._pt_err('not_allowed', 'You can''t write in this chat right now.'); end if;
  if c.sort <> 'group' and not exists (select 1 from public.chat_people m where m.chat_id = c.id and m.left_at is null and m.person_id <> me and public._chat_reach(m.person_id)) then
    return public._pt_err('not_on_chat', case c.sort when 'club' then 'Nobody at the club is on chat right now. Please ask in another way.' else 'They aren''t on chat right now, so a message can''t reach them.' end);
  end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

-- 030, and: members see who they may write to, and "chat" says whether a message can reach somebody. The registered name goes along for everybody:
-- the app shows it before the first message, so that nobody can pose as another member (D15).
create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
  every boolean := public.has_perm('chat.open_groups') or public.has_perm('chat.direct');
  talk boolean := public._chat_talk_on();
begin
  if me is null or not (public.has_perm('chat.use') and (every or public.has_perm('chat.members'))) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' || jsonb_build_object('chat', public._chat_reach(q.id)
      and not exists (select 1 from public.chat_blocks b where b.person_id = q.id and b.blocked = me)) order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me and public._chat_in_trial(p.id)
      and case when every or not p.is_admin then true else talk and public._chat_answers(p.id) end
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

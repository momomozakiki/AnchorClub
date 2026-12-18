-- =====================================================================
-- AnchorClub — Earth Card ID No. and membership types
-- (run once in Supabase -> SQL Editor). Already included in
-- supabase/schema.sql for new installs. Safe to re-run.
--
-- 1. Earth Card ID No.: every member gets a number, shown as
--    "[ Earth Card ID No. 00000001 ]". The database gives it out from a
--    sequence when the member signs up. Nobody can choose or change it
--    (not members, not admins, not the website), and a number is never
--    given out again, even if that member is deleted. Numbers can skip
--    (for example after a sign-up that failed), which is normal.
--    Members who joined before this step get numbers in the order they
--    joined.
-- 2. Membership type: Fire, Wind, Wood, Water or Earth. All types are
--    equal (no ranking, no members under other members). New members
--    start as Fire; admins change it on the Clients page, and each change
--    goes into the change log. It is separate from the Basic / Silver /
--    Gold tier, which still decides which promos a member sees.
-- 3. Membership points: each type has a points amount, set by admins on
--    the Settings page. Starts at Fire 1,000,000, Wind 3,000,000,
--    Wood 7,000,000, Water 10,000,000, Earth 12,000,000.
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

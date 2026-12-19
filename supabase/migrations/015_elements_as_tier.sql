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

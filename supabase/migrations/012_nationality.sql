-- =====================================================================
-- AnchorClub — members' nationality (for membership statistics)
--
-- * profiles.nationality: a two-letter country code (ISO 3166, e.g. SG, MY),
--   or empty. Existing members start empty; admins fill it in on the Clients page.
-- * New members choose it on the sign-up form. The database keeps the code only
--   if it is two letters; anything else is saved as empty (never refuses a sign-up).
-- * Admins change it with set_member_nationality(); each change is in Recent changes.
-- * Members can't change it from the website: they still may only change their own
--   name and phone (column rights + the guard trigger from 011).
-- * The phone number needs no change: the sign-up form now joins the chosen country
--   code and the number (e.g. "+65 8316 6156"), which the existing phone rule accepts.
--
-- Safe to run more than once. Run after 011_security_hardening.sql (if 011 is ever run again, run this again after it).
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

-- =====================================================================
-- AnchorClub — security hardening after the December 2026 security check
-- (run once in Supabase -> SQL Editor, AFTER 001-010). Safe to re-run.
-- Report: docs/reviews/security-check-2026-12.md
--
-- None of these close a hole that lets a member read or move someone
-- else's data today (the row rules already stop that). They take away
-- extra doors, so one future mistake can't open them:
--
--  1. Trigger functions can no longer be called from the website API.
--  2. Visitors who are not logged in lose the table rights they never use.
--  3. Members can't TRUNCATE, add profile rows or change promo history,
--     even if a row rule is ever lost.
--  4. Two helper functions get a fixed search_path (Supabase advisor).
--  5. A member's name can't hide invisible text or pretend to carry an
--     Earth Card ID No. (it is shown beside point transfers).
--  6. A second lock on profiles: from the website a member can only ever
--     change their own name and phone, even if a table right is granted
--     by mistake later.
--  7. After an admin password reset, the member must really choose a new
--     password before "must change password" turns off.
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

-- =====================================================================
-- AnchorClub — admin password reset (run once in Supabase -> SQL Editor).
-- Already included in supabase/schema.sql for new installs. Safe to re-run.
--
-- Goes with the admin-reset-password Edge Function
-- (supabase/functions/admin-reset-password/index.ts):
-- * The Reset password button on the admin Clients page calls that function.
--   It gives the member a random temporary password, sets
--   must_change_password, and writes "password reset" to the change log.
--   The temporary password is never stored in the database or the log.
-- * While must_change_password is on, the site shows the member only a
--   "Set a new password" screen. Changing it calls finish_password_change(),
--   which turns the flag off and logs "changed their temporary password".
-- * Members can't change the flag themselves (they may only update name and
--   phone), and only the function's secret key can set it.
-- =====================================================================

alter table public.profiles
  add column if not exists must_change_password boolean not null default false;

-- Allow 'password' entries in the change log.
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password'));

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

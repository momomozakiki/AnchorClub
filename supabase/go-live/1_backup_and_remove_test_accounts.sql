-- Go-live step 1 of 2 (optional, and it can't be undone): keep only the Developer and the first
-- Super Admin, and remove every other account. AnchorClub is still in testing, so the test accounts go.
--
-- Run in the Supabase SQL Editor AFTER migrations 013 and 014, and BEFORE step 2.
-- Kept: Earth Card ID No. 00000001 and 00000004 (they become 00000000 and 00000001 in step 2).
-- If step 2 has already run, the kept accounts are the Super Admins instead.
-- Everything is in one block: if any check fails, nothing is removed.
--
-- First, a copy of every removed account goes into the private schema backup_2026_12_19, which the
-- website and the API can't read. Logins (auth.users and auth.identities) are copied whole, so an
-- account can be put back from the SQL Editor. Drop the schema when you no longer need it:
--   drop schema backup_2026_12_19 cascade;
-- What goes with each removed account: its login, its profile, its points account and PIN, its QR
-- codes, its promo uses, its password-reset records (all by "on delete cascade"), and the member
-- change log lines about it. News it posted would stay, with no poster (there is none today).
do $$
declare
  keep uuid[];
  gone uuid[];
  n_backup integer;
begin
  if exists (select 1 from public.profiles where is_developer) then
    select array_agg(id) into keep from public.profiles where is_super_admin;
  else
    select array_agg(id) into keep from public.profiles
    where member_no in (1, 4) and is_admin and status = 'approved';
  end if;
  if coalesce(array_length(keep, 1), 0) <> 2 then
    raise exception 'Expected to keep exactly 2 approved admins, found %. Nothing was removed.',
      coalesce(array_length(keep, 1), 0);
  end if;
  select coalesce(array_agg(id), '{}') into gone from auth.users where not id = any (keep);
  if coalesce(array_length(gone, 1), 0) = 0 then
    raise notice 'No other accounts. Nothing to remove.';
    return;
  end if;

  -- 1. The backup (made once; a second run adds nothing).
  create schema if not exists backup_2026_12_19;
  revoke all on schema backup_2026_12_19 from public, anon, authenticated;
  if to_regclass('backup_2026_12_19.auth_users') is null then
    create table backup_2026_12_19.auth_users as select * from auth.users where id = any (gone);
    create table backup_2026_12_19.auth_identities as select * from auth.identities where user_id = any (gone);
    create table backup_2026_12_19.profiles as select * from public.profiles where id = any (gone);
    create table backup_2026_12_19.point_accounts as select * from public.point_accounts where member_id = any (gone);
    create table backup_2026_12_19.member_changes as select * from public.member_changes where member_id = any (gone);
  end if;
  select count(*) into n_backup from backup_2026_12_19.profiles where id = any (gone);
  if n_backup <> array_length(gone, 1) then
    raise exception 'The backup holds % of the % accounts to remove. Nothing was removed.', n_backup, array_length(gone, 1);
  end if;

  -- 2. The removal.
  delete from public.member_changes where member_id = any (gone);
  delete from auth.users where id = any (gone);
  raise notice 'Removed % accounts; a copy is in backup_2026_12_19.', array_length(gone, 1);
end $$;

-- Check: who is left.
select lpad(member_no::text, 8, '0') as card_id, name, is_admin, status::text
from public.profiles order by member_no;

-- =====================================================================
-- AnchorClub — admin approval + change log (run once in Supabase -> SQL Editor).
-- Already included in supabase/schema.sql for new installs. Safe to re-run.
--
-- * Every new member starts as 'pending' and only an admin can approve them.
--   Members who already exist when you run this are marked 'approved'.
-- * The database enforces it: a member who isn't approved sees no promo codes,
--   can't redeem, has no admin rights even if the Admin switch is on, and can't
--   change their own status.
-- * Approving a member also confirms their email in Supabase, so they can log
--   in whether or not "Confirm email" is switched on.
-- * Every change to a member's status, Admin access or tier, and every
--   sign-up, is written to public.member_changes with who made it and when.
--   Changes made in the Supabase dashboard or SQL Editor are recorded too
--   (with no "changed by"). Only admins can read the log; nobody can edit it
--   through the website.
-- =====================================================================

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

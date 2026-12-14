-- =====================================================================
-- AnchorClub — admin switch (run once in Supabase -> SQL Editor).
-- Already included in supabase/schema.sql for new installs. Safe to re-run.
--
-- Lets an admin make another member admin, or remove admin, from the
-- website. Rules enforced here in the database (not just in the UI):
--   * only admins can call it
--   * you cannot remove your own admin access
--   * the last remaining admin can never be removed
-- =====================================================================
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

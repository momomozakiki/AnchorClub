-- =====================================================================
-- AnchorClub — admins confirm member emails (run once in Supabase -> SQL Editor).
-- Already included in supabase/schema.sql for new installs. Safe to re-run.
--
-- Supabase keeps "email confirmed" in auth.users, which the website cannot
-- read or change with the public key. These two functions run with the
-- database owner's rights, but only after checking that the caller is an
-- admin, so no secret key ever goes near the website:
--   * admin_email_status()       which members have confirmed their email
--   * admin_confirm_email(id)    mark one member's email as confirmed
-- =====================================================================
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

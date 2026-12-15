-- =====================================================================
-- AnchorClub — Reset password also logs the member out everywhere
-- (run once in Supabase -> SQL Editor). Already included in
-- supabase/schema.sql for new installs. Safe to re-run.
--
-- The admin-reset-password Edge Function calls end_member_sessions() right
-- after it sets the temporary password. It ends every login of that member
-- on every phone and computer, so nobody stays logged in with the old
-- password. A page that is already open can keep working until its login
-- token runs out (1 hour by default), then it is logged out too.
--
-- Only the Edge Function's secret key may call it: not visitors, not
-- members, not admins from the website.
-- =====================================================================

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

-- RESCUE: one person lost the phone with the authenticator app AND their recovery codes, and nobody else can help.
-- Supabase -> project -> SQL Editor -> paste -> type the person's email between the quotes in the first line -> Run.
-- Their authenticator is removed and all their logins end. They log in with their password and set it up again on a new phone.
select set_config('anchorclub.rescue', 'TYPE THE EMAIL HERE', false);

insert into public.staff_two_step (member_id, must_set_up)
select p.id, coalesce((select required from public.two_step_settings), false) from public.profiles p where lower(p.email) = lower(trim(current_setting('anchorclub.rescue'))) and p.is_admin
on conflict (member_id) do update set must_set_up = excluded.must_set_up, tries = 0;
delete from public.staff_recovery_codes where member_id in (select id from public.profiles where lower(email) = lower(trim(current_setting('anchorclub.rescue'))));
delete from auth.sessions where user_id in (select id from auth.users where lower(email) = lower(trim(current_setting('anchorclub.rescue'))));
delete from auth.mfa_factors where user_id in (select id from auth.users where lower(email) = lower(trim(current_setting('anchorclub.rescue'))));
insert into public.member_changes (changed_by_email, member_id, member_email, field, old_value, new_value)
select 'Supabase', id, email, 'two_step', 'Rescue in the SQL Editor', 'helped' from public.profiles where lower(email) = lower(trim(current_setting('anchorclub.rescue'))) and is_admin;

select coalesce((select p.name || case when exists (select 1 from auth.mfa_factors f where f.user_id = p.id) then ': STILL THERE, look for an error above' else ': OK, they can log in with their password and set it up again' end
  from public.profiles p where lower(p.email) = lower(trim(current_setting('anchorclub.rescue'))) and p.is_admin), 'NOBODY on the staff has this email. Check the first line.') as result;

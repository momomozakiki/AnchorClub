-- RESCUE: nobody can reach the staff pages any more because of two-step login.
-- Supabase -> project -> SQL Editor -> paste -> Run. It needs no login on the AnchorClub website.
-- Everybody logs in with their password alone, at once. Nothing is deleted: turn it on again under Settings > Features.
-- For one person who lost their phone, use two_step_one_person.sql instead.
update public.features set is_on = false, updated_at = now(), updated_by_email = 'Supabase' where key = 'two_step';
insert into public.permission_changes (changed_by_email, role, perm, old_value, new_value, reason) values ('Supabase', 'feature', 'two_step', true, false, 'Rescue in the SQL Editor');
select 'two-step login' as what, case when is_on then 'STILL ON: look for an error above' else 'OK, off for everybody' end as result from public.features where key = 'two_step';

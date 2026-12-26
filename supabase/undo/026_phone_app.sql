-- The way back from migrations/026_phone_app.sql: Supabase -> SQL Editor, paste, Run.
-- The website doesn't offer the phone app any more, and the app doesn't say that there is a newer one. What was typed there is deleted.
-- To only stop it, turn off Phone app page under Settings > Features instead.

drop function if exists public.app_newest(text, integer), public.app_versions_list(), public.app_version_set(text, text, integer, text, text, text, integer), public.app_site_set(text);
drop table if exists public.app_versions, public.app_info;
delete from public.features where key = 'phone_app';

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'the phone app page is gone' as what, case when to_regclass('public.app_versions') is null and to_regprocedure('public.app_newest(text, integer)') is null
  and not exists (select 1 from public.features where key = 'phone_app') then 'OK' else 'LOOK AGAIN' end as result;

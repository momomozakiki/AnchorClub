-- The way back from migrations/024_chat_care.sql: Supabase -> SQL Editor, paste, Run.
-- Reports, stopping, blocking, the pause, the chat rules and their two permissions are gone. Chat itself goes on as step 023 left it:
-- SO A PERSON WHO WAS STOPPED CAN WRITE AGAIN, AND A PAUSE ENDS. To only stop chat, turn off Chat under Settings > Features instead.
-- KEPT, in closed tables that nobody can read: reports, stops, blocks, who agreed, the rules and the contact, so running 024 again goes on
-- where it stopped. The words in closed reports are deleted: nothing would clean them up after 90 days.
-- The phone app needs nothing: it hides what isn't there.
-- Run this BEFORE the undo of 023.

create or replace function public._chat_halt(me uuid) returns jsonb language sql stable security definer set search_path = '' as 'select null::jsonb';
create or replace function public._chat_care(me uuid) returns jsonb language sql stable security definer set search_path = '' as 'select null::jsonb';
create or replace function public._chat_care_sweep() returns void language sql security definer set search_path = '' as 'select';
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('chat_report', 'chat_block', 'chat_agree', 'chat_care_me', 'chat_reports_list',
    'chat_report_open', 'chat_report_name', 'chat_report_close', 'chat_message_remove', 'chat_stop', 'chat_unstop', 'chat_stops_list', 'chat_wipe', 'chat_groups_list', 'chat_shut', 'chat_settings_get',
    'chat_settings_set', 'chat_pause', 'chat_log_list', '_chat_sees', '_chat_judges', '_chat_rank', '_chat_note', '_chat_ring_all', '_chat_day') loop
    execute format('drop function if exists %s cascade', f);
  end loop;
end $$;
update public.chat_reports set items = null, note = null where closed_at is not null;
delete from public.permission_keys where key in ('chat.moderate', 'chat.settings');

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'the functions are gone' as what, case when to_regprocedure('public.chat_report(uuid, uuid, uuid, text, text, jsonb)') is null and to_regprocedure('public._chat_judges(uuid, uuid, integer)') is null then 'OK' else 'LOOK AGAIN' end as result
union all select 'the permissions are gone', case when not exists (select 1 from public.permission_keys where key in ('chat.moderate', 'chat.settings')) then 'OK' else 'LOOK AGAIN' end
union all select 'chat goes on without it', case when public._chat_halt(gen_random_uuid()) is null then 'OK' else 'LOOK AGAIN' end;

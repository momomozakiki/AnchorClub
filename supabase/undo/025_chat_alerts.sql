-- The way back from migrations/025_chat_alerts.sql: Supabase -> SQL Editor, paste, Run.
-- Closed phones show nothing any more, and the phones' addresses at Google are deleted. Chat itself goes on. After running 025 again, a phone
-- comes back when its app is opened. To only stop alerts, turn off Chat alerts under Settings > Features instead.
-- The function chat-alert and its key may stay: without this step it finds nothing to send. Supabase's tool pg_net stays too.
-- Run this BEFORE the undo of 024.

drop trigger if exists chat_alert_queue on public.chat_waiting;
drop trigger if exists chat_alert_phone_out on public.chat_phones;
drop function if exists public._chat_alert_queue(), public._chat_alert_phone_out(), public._chat_alert_ring(), public._chat_alerts_on(), public.chat_alert_set(uuid, text), public.chat_alerts_state(),
  public.alerts_take(integer), public.alerts_done(jsonb, text), public.alerts_ready(text, boolean, text);
drop table if exists public.chat_alerts, public.chat_alert_phones, public.chat_alert_setup;
delete from public.features where key = 'chat_alerts';

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'messages don''t ring' as what, case when not exists (select 1 from pg_trigger where tgname = 'chat_alert_queue') then 'OK' else 'LOOK AGAIN' end as result
union all select 'the addresses are gone', case when to_regclass('public.chat_alert_phones') is null then 'OK' else 'LOOK AGAIN' end
union all select 'chat goes on', case when to_regprocedure('public.chat_push(uuid, uuid, text, text, uuid)') is not null then 'OK' else 'LOOK AGAIN' end;

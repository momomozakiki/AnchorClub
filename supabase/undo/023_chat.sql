-- The way back from migrations/023_chat.sql: Supabase -> SQL Editor, paste, Run.
-- Chat, its switch and its two permissions are gone for everybody. The phones keep the chats they have.
-- KEPT, in closed tables that nobody can read from the website or the app: groups, who is in them, phones and the facts without words,
-- so running 023 again goes on where it stopped. The WORDS that still wait are deleted: nothing would clean them up after 30 days.
-- Phones then say that messages are missing. What somebody set for the permissions and the switch is not kept.
-- The phone app needs nothing: it hides what isn't there.
-- To only stop chat, don't run this: turn off Chat under Settings > Features.
-- With step 024 (reports, stops) run its undo first.
-- Run this BEFORE the undo of 022 or an earlier step, if those are to go too.

drop trigger if exists chat_person_changed on public.profiles;
drop trigger if exists chat_person_gone on public.profiles;
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('drop function if exists %s cascade', f);
  end loop;
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "chat: only my own inbox" on realtime.messages';
  end if;
  if to_regclass('public.chats') is not null then
    delete from public.chat_waiting where true;
    update public.chats set dropped_no = last_no where dropped_no <> last_no;
  end if;
end $$;
delete from public.permission_keys where key like 'chat.%';
delete from public.features where key = 'chat';
alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'companies', 'promos', 'settings'));

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'the functions are gone' as what, case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_') then 'OK' else 'LOOK AGAIN' end as result
union all select 'the permissions and the switch are gone', case when not exists (select 1 from public.permission_keys where key like 'chat.%')
  and not exists (select 1 from public.features where key = 'chat') then 'OK' else 'LOOK AGAIN' end
union all select 'no words are kept, and the rest is closed', case when not exists (select 1 from public.chat_waiting) and not has_table_privilege('authenticated', 'public.chats', 'select') then 'OK' else 'LOOK AGAIN' end;

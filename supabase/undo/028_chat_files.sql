-- The way back from migrations/028_chat_files.sql: Supabase -> SQL Editor, paste, Run.
-- Chat has only words again. Photos and documents that phones have stay on them; those that still wait are lost. The list of what the club
-- removed is deleted too. To only stop sending, turn off Photos and documents in chat under Settings > Features instead.
-- Afterwards delete the storage "chat-files" by hand: Supabase -> Storage -> chat-files -> Delete bucket. SQL can't delete the files in it.
-- Run this BEFORE the undo of 027 or 024.

create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;
create or replace function public._chat_care_sweep() returns void
language sql security definer set search_path = '' as $$
  update public.chat_reports set items = null, note = null where items is not null and closed_at < now() - interval '90 days';
  delete from public.chat_reports where closed_at < now() - interval '12 months';
  delete from public.chat_stops where until < now();
$$;
create or replace function public.chat_report(id uuid, chat uuid, message uuid, reason text, note text, items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  mine public.chat_people;
  f public.chat_facts;
  p public.profiles;
  kept jsonb;
  words text := left(public._chat_clean_name(note), 300);
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if exists (select 1 from public.chat_reports r where r.id = chat_report.id) then
    if exists (select 1 from public.chat_reports r where r.id = chat_report.id and r.by_id = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This report can''t be sent.');
  end if;
  select * into mine from public.chat_people m where m.chat_id = chat and m.person_id = me;
  if not found then return public._chat_unknown(); end if;
  if coalesce(reason, '') not in ('rude', 'spam', 'unsuitable', 'other') then return public._pt_err('not_valid', 'Pick a reason.'); end if;
  if chat_report.id is null or jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 11 then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;
  select * into f from public.chat_facts x where x.id = message and x.chat_id = chat and x.kind <> 'system';
  if not found then return public._pt_err('not_found', 'This message is too old to report.'); end if;
  if f.sender is not distinct from me then return public._pt_err('not_valid', 'This is your own message.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if (select count(*) from public.chat_reports r where r.by_id = me and r.at > now() - interval '24 hours') >= 10 then
    return public._pt_err('too_fast', 'You can send 10 reports a day. Please contact the club.');
  end if;
  if exists (select 1 from public.chat_reports r where r.by_id = me and r.message_id = message and r.closed_at is null) then return jsonb_build_object('ok', true); end if;

  -- Only messages this person could see: from their time in the group, or proven by its secret part (they were in it before, and joined again).
  with given as (
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body) end as match
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between 1 and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at)) order by s.no) into kept
  from seen s where s.n <= 5;
  if not coalesce(kept @> jsonb_build_array(jsonb_build_object('id', message)), false) then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;

  select * into p from public.profiles x where x.id = f.sender;
  insert into public.chat_reports (id, by_id, chat_id, chat, message_id, sender, rank, shown, registered, card, reason, note, items)
  values (chat_report.id, me, f.chat_id, (select k.name from public.chats k where k.id = f.chat_id), message, f.sender, coalesce(public._chat_rank(f.sender), 0),
    coalesce(public._chat_name(p), 'Former member'), p.name, p.member_no, chat_report.reason, nullif(words, ''), kept);
  return jsonb_build_object('ok', true);
end;
$$;
drop trigger if exists chat_file_message_gone on public.chat_facts;
drop trigger if exists chat_file_phone_out on public.chat_phones;
drop trigger if exists chat_file_report_closed on public.chat_reports;
drop policy if exists "chat files: put" on storage.objects;
drop policy if exists "chat files: get" on storage.objects;
drop policy if exists "chat files: bin" on storage.objects;
drop table if exists public.chat_file_needs, public.chat_file_asks, public.chat_files_waiting, public.chat_removed_files, public.chat_file_trash;
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname ~ '^_?chat_files?(_|$)' or p.proname ~ '^chat_report_file' or p.proname in ('chat_push_file', 'chat_removals', 'chat_picture')) loop
    execute 'drop function ' || f;
  end loop;
end $$;
drop index if exists public.chat_facts_file, public.chat_facts_files_of;
alter table public.chat_facts drop column if exists file;
delete from public.features where key = 'chat_files';

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'chat has only words' as what, case when to_regclass('public.chat_files_waiting') is null and to_regprocedure('public.chat_files(uuid)') is null
  and not exists (select 1 from pg_policies where schemaname = 'storage' and policyname like 'chat files: %') then 'OK' else 'LOOK AGAIN' end as result
union all select 'chat goes on', case when to_regprocedure('public.chat_push(uuid, uuid, text, text, uuid)') is not null then 'OK' else 'LOOK AGAIN' end;

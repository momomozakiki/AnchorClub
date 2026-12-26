-- =====================================================================
-- AnchorClub step 031: editing a chat message, names with @, and a pinned message.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 030. Running it again changes nothing. The way back: supabase/undo/031_chat_more.sql
--
-- docs/chat-more.md says what is built and why.
--
-- * An edit and a pin are events with a number, like a line "Gallen added Mei". So they wait for a phone that is away, and are dropped when
--   every phone has them. The server keeps no words.
--
-- RUN THIS FILE AGAIN after re-running 023, 024, 028 or 030. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switches and the columns
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_edit', 'Editing chat messages', 'Nobody can edit a message they sent. What was edited before stays edited.', 105),
  ('chat_mentions', 'Names in chat messages', 'Nobody can mention somebody with @. Messages with names in them go on as plain text.', 106),
  ('chat_pin', 'Pinned message in groups', 'Staff can''t pin a message on top of a group. One that is pinned stays until staff take it away.', 107)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- of_id: the message that an edit or a pin is about. An edit's print is made with that message's id, so a report can prove the new words too.
alter table public.chat_facts add column if not exists of_id uuid;
create index if not exists chat_facts_of on public.chat_facts (of_id) where of_id is not null;
-- Which message is pinned. Its words are on the phones only.
alter table public.chats add column if not exists pin_id uuid;

create or replace function public._chat_more_on(k text) returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = k), false); $$;

-- ---------------------------------------------------------------------------
-- 2. Names
-- ---------------------------------------------------------------------------
-- Who is mentioned: people who are in this chat now and whose name stands in the words after an @. Everybody else is left out without a word.
create or replace function public._chat_mentioned(p_chat uuid, me uuid, words text, who uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when count(*) > 0 and public._chat_more_on('chat_mentions') then jsonb_build_object('mentions', jsonb_agg(jsonb_build_object('id', q.id, 'name', q.name))) end
  from (select p.id, public._chat_name(p) as name from public.chat_people m join public.profiles p on p.id = m.person_id
        where m.chat_id = p_chat and m.left_at is null and m.person_id <> me and m.person_id = any (coalesce(who, '{}')) and position('@' || public._chat_name(p) in words) > 0
        order by p.id limit 10) q;
$$;

-- 023, with the names. A new parameter makes a new function, so the old one goes first.
drop function if exists public.chat_push(uuid, uuid, text, text, uuid);
create or replace function public.chat_push(chat uuid, id uuid, body text, salt text, reply_to uuid default null, mentions uuid[] default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  no jsonb;
  n bigint;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  select * into old from public.chat_facts f where f.id = chat_push.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if chat_push.id is null or salt is null or salt !~ '^[0-9a-f]{32}$' then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if body is null or trim(body) = '' then return public._pt_err('not_valid', 'Write something first.'); end if;
  if char_length(body) > 2000 then return public._pt_err('not_valid', 'This message is too long (2,000 characters at most).'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  n := public._chat_put(chat, chat_push.id, me, 'text', body, salt, reply_to, public._chat_mentioned(chat, me, body, mentions));
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()));
exception when unique_violation then
  return public._pt_err('not_valid', 'This message can''t be sent.');   -- the same id at the same moment in another group
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Editing
-- ---------------------------------------------------------------------------
-- New words for a message of mine, for 15 minutes. It is an event with its own number, so a phone that was away gets it like a message.
-- The phone makes the id; the same id again gets the first answer.
create or replace function public.chat_change(id uuid, message uuid, body text, salt text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  no jsonb;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = message) for update;
  select * into x from public.chat_facts f where f.id = message;
  if not found or x.sender is distinct from me or x.kind <> 'text' then return public._pt_err('not_found', 'This message can''t be edited.'); end if;
  if exists (select 1 from public.chat_facts f where f.id = chat_change.id) then
    if exists (select 1 from public.chat_facts f where f.id = chat_change.id and f.of_id = message and f.sender = me) then return jsonb_build_object('ok', true); end if;
    return public._pt_err('not_valid', 'This message can''t be edited.');
  end if;
  no := public._chat_why_not(x.chat_id, me);
  if no is not null then return no; end if;
  if not public._chat_more_on('chat_edit') then return public._pt_err('off', 'Editing messages is turned off right now.'); end if;
  if x.gone_no is not null then return public._pt_err('gone', 'This message was deleted.'); end if;
  if x.at < now() - interval '15 minutes' then return public._pt_err('too_late', 'A message can be edited for 15 minutes after it was sent.'); end if;
  if chat_change.id is null or salt is null or salt !~ '^[0-9a-f]{32}$' then return public._pt_err('not_valid', 'This message can''t be edited.'); end if;
  if body is null or trim(body) = '' then return public._pt_err('not_valid', 'Write something first.'); end if;
  if char_length(body) > 2000 then return public._pt_err('not_valid', 'This message is too long (2,000 characters at most).'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  perform public._chat_put(x.chat_id, chat_change.id, me, 'system', null, null, null, jsonb_build_object('what', 'edit', 'of', message, 'body', body, 'salt', salt));
  update public.chat_facts f set of_id = message, print = public._chat_print(message, salt, body) where f.id = chat_change.id;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. The pinned message
-- ---------------------------------------------------------------------------
-- One for each group, by staff who run it. The words come from the pinning phone and travel like a message, and the server only lets them
-- through when they are the words of that message, as it stands now. message null: take it away. quiet: the same once more, for people who were just added.
create or replace function public.chat_pin(chat uuid, id uuid, message uuid default null, body text default null, salt text default null, quiet boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  my_name text;
  c public.chats;
  x public.chat_facts;
  last text;
  no jsonb;
  again boolean := coalesce(quiet, false);
begin
  if not public._chat_runs(chat, me) then return public._chat_unknown(); end if;
  select * into c from public.chats k where k.id = chat for update;
  if exists (select 1 from public.chat_facts f where f.id = chat_pin.id and f.chat_id = chat and f.sender = me) then return jsonb_build_object('ok', true); end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if chat_pin.id is null then return public._pt_err('not_valid', 'This message can''t be pinned.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into my_name from public.profiles p where p.id = me;
  if message is null then
    if c.pin_id is null then return jsonb_build_object('ok', true); end if;
    update public.chats k set pin_id = null, rev = k.rev + 1 where k.id = chat;
    perform public._chat_put(chat, chat_pin.id, me, 'system', my_name || ' took the pinned message away', null, null, jsonb_build_object('what', 'pin'));
    perform public._chat_note('pinned message taken away', null, null, null, chat);
    return jsonb_build_object('ok', true);
  end if;
  if not public._chat_more_on('chat_pin') then return public._pt_err('off', 'Pinning messages is turned off right now.'); end if;
  if again and c.pin_id is distinct from message then return jsonb_build_object('ok', true); end if;      -- another one was pinned meanwhile
  select * into x from public.chat_facts f where f.id = message and f.chat_id = chat and f.kind = 'text' and f.gone_no is null;
  if not found then return public._pt_err('not_found', 'This message can''t be pinned.'); end if;
  select e.print into last from public.chat_facts e where e.of_id = message and e.print is not null order by e.no desc limit 1;
  if coalesce(last, x.print) is distinct from public._chat_print(message, coalesce(salt, ''), coalesce(body, '')) then
    return public._pt_err('not_valid', 'This phone doesn''t have the newest words of this message. Please try again.');
  end if;
  if not again then update public.chats k set pin_id = message, rev = k.rev + 1 where k.id = chat; end if;
  perform public._chat_put(chat, chat_pin.id, me, 'system', case when not again then my_name || ' pinned a message' end, null, null,
    jsonb_build_object('what', 'pin', 'of', message, 'by', x.sender, 'at', public._chat_ms(x.at), 'body', body, 'salt', salt));
  update public.chat_facts f set of_id = message where f.id = chat_pin.id;
  if not again then perform public._chat_note('message pinned', null, null, null, chat); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. As before, plus the pin and the edits
-- ---------------------------------------------------------------------------
-- 030
create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('sort', c.sort, 'with', c.with_id, 'name', case
      when c.sort = 'club' and c.with_id = me then 'The club'
      when c.sort <> 'group' then coalesce((select public._chat_name(p) from public.profiles p where p.id = case when c.with_id = me then c.opened_by else c.with_id end), c.name)
      else c.name end, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev, 'pin', c.pin_id,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'files', public._chat_file_care(me), 'talk', public._chat_talk_care(me),
    'more', jsonb_build_object('edit', public._chat_more_on('chat_edit'), 'mention', public._chat_more_on('chat_mentions'), 'pin', public._chat_more_on('chat_pin')),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;

-- 023
create or replace function public._chat_gone(p_id uuid, p_by text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c uuid := (select chat_id from public.chat_facts where id = p_id);
  n bigint;
begin
  update public.chats set gone_no = gone_no + 1 where id = c returning gone_no into n;
  update public.chat_facts set gone_no = n, gone_by = p_by where id = p_id;
  -- The words in an edit or a pin that still wait go too (R5), and nothing stays pinned that is deleted.
  update public.chat_waiting w set data = w.data - 'body' - 'salt' from public.chat_facts f where f.of_id = p_id and w.id = f.id and w.chat_id = c;
  update public.chats set pin_id = null, rev = rev + 1 where id = c and pin_id = p_id;
  update public.chat_waiting set body = null, salt = null, reply_to = null, data = null where id = p_id and chat_id = c;
  perform public._chat_signal(c, 0);
end;
$$;

-- 028: the words after an edit are proven too, and staff see what it said before.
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
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, x.file, x.kind, i.type, i.name,
      case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body)
        or exists (select 1 from public.chat_facts e where e.of_id = x.id and e.print = public._chat_print(x.id, i.salt, i.body)) end as match,
      -- What it said before it was edited, only when that is proven.
      case when char_length(i.first) between 1 and 2000 and i.first_salt ~ '^[0-9a-f]{32}$' and x.print = public._chat_print(x.id, i.first_salt, i.first) then i.first end as first
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt, e ->> 'type' as type, e ->> 'name' as name, e -> 'first' ->> 'body' as first, e -> 'first' ->> 'salt' as first_salt from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between case when x.file is null then 1 else 0 end and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at))
    || case when s.first is null then '{}'::jsonb else jsonb_build_object('first', s.first) end
    || case when s.file is null then '{}'::jsonb else jsonb_build_object('kind', s.kind, 'type', left(s.type, 100), 'name', left(public._chat_clean_name(s.name), 120)) end order by s.no) into kept
  from seen s where s.n <= 5;
  if not coalesce(kept @> jsonb_build_array(jsonb_build_object('id', message)), false) then return public._pt_err('not_valid', 'This report can''t be sent.'); end if;

  select * into p from public.profiles x where x.id = f.sender;
  insert into public.chat_reports (id, by_id, chat_id, chat, message_id, sender, rank, shown, registered, card, reason, note, items)
  values (chat_report.id, me, f.chat_id, (select k.name from public.chats k where k.id = f.chat_id), message, f.sender, coalesce(public._chat_rank(f.sender), 0),
    coalesce(public._chat_name(p), 'Former member'), p.name, p.member_no, chat_report.reason, nullif(words, ''), kept);
  return jsonb_build_object('ok', true);
end;
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); else execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'chat knows edits, names and pins' as what, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname = '_chat_info' and prosrc like '%pin_id%' or proname = '_chat_care' and prosrc like '%chat_mentions%'
    or proname = '_chat_gone' and prosrc like '%of_id%' or proname = 'chat_report' and prosrc like '%of_id%' or proname = 'chat_push' and prosrc like '%_chat_mentioned%')) = 5 then 'OK' else 'RUN 031 AGAIN' end as result
union all select 'one way to send', case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'chat_push') = 1 then 'OK' else 'RUN 031 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 031 AGAIN' end
union all (select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key in ('chat_edit', 'chat_mentions', 'chat_pin') order by sort);

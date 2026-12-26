-- The way back from migrations/031_chat_more.sql: Supabase -> SQL Editor, paste, Run.
-- Edited messages stay edited on the phones. Nothing is pinned any more. To only stop one of the three, turn it off under Settings > Features instead.
-- Run this BEFORE the undo of 030.

drop function if exists public.chat_change(uuid, uuid, text, text);
drop function if exists public.chat_pin(uuid, uuid, uuid, text, text, boolean);
drop function if exists public.chat_push(uuid, uuid, text, text, uuid, uuid[]);
create or replace function public.chat_push(chat uuid, id uuid, body text, salt text, reply_to uuid default null) returns jsonb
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
  n := public._chat_put(chat, chat_push.id, me, 'text', body, salt, reply_to, null);
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()));
exception when unique_violation then
  return public._pt_err('not_valid', 'This message can''t be sent.');   -- the same id at the same moment in another group
end;
$$;

create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('sort', c.sort, 'with', c.with_id, 'name', case
      when c.sort = 'club' and c.with_id = me then 'The club'
      when c.sort <> 'group' then coalesce((select public._chat_name(p) from public.profiles p where p.id = case when c.with_id = me then c.opened_by else c.with_id end), c.name)
      else c.name end, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev,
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
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;

create or replace function public._chat_gone(p_id uuid, p_by text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c uuid := (select chat_id from public.chat_facts where id = p_id);
  n bigint;
begin
  update public.chats set gone_no = gone_no + 1 where id = c returning gone_no into n;
  update public.chat_facts set gone_no = n, gone_by = p_by where id = p_id;
  update public.chat_waiting set body = null, salt = null, reply_to = null, data = null where id = p_id and chat_id = c;
  perform public._chat_signal(c, 0);
end;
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
    select distinct on (x.id) x.id, x.no, x.sender, x.at, x.gone_by, i.body, x.file, x.kind, i.type, i.name, case when x.print is not null and i.salt ~ '^[0-9a-f]{32}$' then x.print = public._chat_print(x.id, i.salt, i.body) end as match
    from (select e ->> 'id' as id, e ->> 'body' as body, e ->> 'salt' as salt, e ->> 'type' as type, e ->> 'name' as name from jsonb_array_elements(items) e) i
    join public.chat_facts x on x.id::text = lower(i.id) and x.chat_id = f.chat_id and x.kind <> 'system'
    where i.body is not null and char_length(i.body) between case when x.file is null then 1 else 0 end and 2000
  ), seen as (
    select g.*, row_number() over (partition by sign(g.no - f.no) order by abs(g.no - f.no)) as n from given g
    where g.match or (g.no > mine.from_no and g.no <= coalesce(mine.left_no, g.no))
  )
  select jsonb_agg(jsonb_build_object('id', s.id, 'by', s.sender, 'body', s.body, 'match', s.match, 'at', public._chat_ms(s.at))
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

drop function if exists public._chat_mentioned(uuid, uuid, text, uuid[]);
drop function if exists public._chat_more_on(text);
update public.chats set rev = rev + 1 where pin_id is not null;
alter table public.chats drop column if exists pin_id;
drop index if exists public.chat_facts_of;
alter table public.chat_facts drop column if exists of_id;
delete from public.features where key in ('chat_edit', 'chat_mentions', 'chat_pin');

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


-- =====================================================================
-- AnchorClub step 028: photos and documents in chat, group pictures, and the club's right to remove a file from every phone.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 027. Running it again changes nothing. The way back: supabase/undo/028_chat_files.sql
--
-- docs/chat.md is the plan (sections 5 to 9, F5 to F7), docs/chat-files.md says what is built and why.
--
-- * No file stays here. A phone locks a file with a new key, puts it into the private storage "chat-files", and the other phones fetch it
--   from there. When the last one has it, or after 14 days, the key and the row go, and the object is rubbish that nobody can open.
-- * chat_files_waiting  which object belongs to which message, and its key. chat_file_needs: which phones still have to fetch it.
-- * chat_file_trash     objects that nobody needs. Phones delete them through Supabase's storage in passing, because deleting with SQL
--                       would leave the file itself behind. So nothing has to be set up, and no secret key is needed.
-- * chat_removed_files  what the club removed, numbered. Every message carries the number it was sent after ("rn"), so a phone knows
--                       which messages a removal is about, in whatever order it learns of them.
--
-- RUN THIS FILE AGAIN after re-running 024. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch and the tables
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_files', 'Photos and documents in chat', 'Nobody can send a photo or a document, or change a group''s picture. What was sent before still arrives and stays on the phones.', 102)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.chat_facts add column if not exists file text check (file ~ '^[0-9a-f]{64}$');      -- the file's SHA-256
create index if not exists chat_facts_file on public.chat_facts (file) where file is not null;
create index if not exists chat_facts_files_of on public.chat_facts (sender, at) where file is not null;

create table if not exists public.chat_files_waiting (
  id         uuid primary key default gen_random_uuid(),       -- the object's name in the storage
  why        text not null check (why in ('send', 'again', 'report')),
  message_id uuid not null,
  report_id  uuid references public.chat_reports (id) on delete cascade,
  chat_id    uuid,
  sender     uuid not null references public.profiles (id) on delete cascade,   -- who uploads it
  print      text not null,
  size       integer not null,                                 -- of the object: 28 more than the file
  key        text,
  at         timestamptz not null default now(),
  ready_at   timestamptz                                       -- null: on its way up
);
create unique index if not exists chat_files_waiting_send on public.chat_files_waiting (message_id) where why = 'send';
create unique index if not exists chat_files_waiting_again on public.chat_files_waiting (message_id) where why = 'again' and ready_at is null;
create unique index if not exists chat_files_waiting_report on public.chat_files_waiting (report_id) where why = 'report';
create index if not exists chat_files_waiting_message on public.chat_files_waiting (message_id);
create index if not exists chat_files_waiting_print on public.chat_files_waiting (print);
create index if not exists chat_files_waiting_sender on public.chat_files_waiting (sender);

create table if not exists public.chat_file_needs (
  file_id  uuid not null references public.chat_files_waiting (id) on delete cascade,
  phone_id uuid not null references public.chat_phones (id) on delete cascade,
  primary key (file_id, phone_id)
);
create index if not exists chat_file_needs_phone on public.chat_file_needs (phone_id);

create table if not exists public.chat_file_asks (              -- "Ask again": this phone hasn't got the file any more
  message_id uuid not null references public.chat_facts (id) on delete cascade,
  phone_id   uuid not null references public.chat_phones (id) on delete cascade,
  at         timestamptz not null default now(),
  cant       uuid[] not null default '{}',                      -- the sender's phones that haven't got it either
  primary key (message_id, phone_id)
);
create index if not exists chat_file_asks_phone on public.chat_file_asks (phone_id);

create table if not exists public.chat_removed_files (
  no      bigint generated always as identity primary key,
  print   text not null,
  never   boolean not null,                                     -- true: nobody can send it again
  reason  text not null,
  by_id   uuid, by_name text,
  at      timestamptz not null default now()
);
create index if not exists chat_removed_files_print on public.chat_removed_files (print);

create table if not exists public.chat_file_trash (
  id       uuid primary key,
  at       timestamptz not null default now(),
  taken_at timestamptz,
  taken_by uuid                                                 -- whose phone was told to delete it
);

do $$
declare t text;
begin
  foreach t in array array['chat_files_waiting', 'chat_file_needs', 'chat_file_asks', 'chat_removed_files', 'chat_file_trash'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Rubbish comes by itself
-- ---------------------------------------------------------------------------
create or replace function public._chat_file_binned() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.chat_file_trash (id) values (old.id) on conflict do nothing;
  return null;
end;
$$;
drop trigger if exists chat_file_binned on public.chat_files_waiting;
create trigger chat_file_binned after delete on public.chat_files_waiting for each row execute function public._chat_file_binned();

-- A message deleted for everyone: its waiting file goes at once (R5). What phones have already stays with them (D5).
create or replace function public._chat_file_message_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.message_id = new.id and f.why <> 'report';
  delete from public.chat_file_asks a where a.message_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_file_message_gone on public.chat_facts;
create trigger chat_file_message_gone after update of gone_no on public.chat_facts for each row
  when (new.file is not null and old.gone_no is null and new.gone_no is not null) execute function public._chat_file_message_gone();

-- A phone logged out: nothing waits for it.
create or replace function public._chat_file_drop_done() returns void
language sql security definer set search_path = '' as $$
  delete from public.chat_files_waiting f where f.ready_at is not null and f.why <> 'report' and not exists (select 1 from public.chat_file_needs n where n.file_id = f.id);
$$;
create or replace function public._chat_file_phone_out() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_file_needs n where n.phone_id = new.id;
  delete from public.chat_file_asks a where a.phone_id = new.id;
  perform public._chat_file_drop_done();
  return null;
end;
$$;
drop trigger if exists chat_file_phone_out on public.chat_phones;
create trigger chat_file_phone_out after update of out_at on public.chat_phones for each row
  when (old.out_at is null and new.out_at is not null) execute function public._chat_file_phone_out();

-- The report is closed: the copy of its file goes.
create or replace function public._chat_file_report_closed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.report_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_file_report_closed on public.chat_reports;
create trigger chat_file_report_closed after update of closed_at on public.chat_reports for each row
  when (old.closed_at is null and new.closed_at is not null) execute function public._chat_file_report_closed();

-- Is the object there, whole? Kept apart, because Supabase's storage has its own tables.
create or replace function public._chat_file_there(id uuid, size integer) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return exists (select 1 from storage.objects o where o.bucket_id = 'chat-files' and o.name = _chat_file_there.id::text and (o.metadata ->> 'size')::bigint = _chat_file_there.size);
end;
$$;

-- Once an hour, with everything else that time takes away.
create or replace function public._chat_file_sweep() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_files_waiting f where f.why <> 'report' and f.ready_at < now() - interval '14 days' or f.ready_at is null and f.at < now() - interval '1 day';   -- D11
  delete from public.chat_file_needs n using public.chat_files_waiting f, public.chat_phones p where f.id = n.file_id and p.id = n.phone_id and (p.seen_at < now() - interval '90 days'
    or not exists (select 1 from public.chat_people m where m.chat_id = f.chat_id and m.person_id = p.person_id and (m.left_at is null or m.left_at > now() - interval '24 hours')));
  delete from public.chat_file_asks where at < now() - interval '14 days';
  perform public._chat_file_drop_done();
  -- Anything in the storage that no row knows, and rubbish that is gone. A day later, so that nothing on its way up is touched.
  insert into public.chat_file_trash (id) select o.name::uuid from storage.objects o where o.bucket_id = 'chat-files' and o.created_at < now() - interval '1 day'
    and o.name ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' and not exists (select 1 from public.chat_files_waiting f where f.id::text = o.name) on conflict do nothing;
  delete from public.chat_file_trash t where t.at < now() - interval '1 day' and not exists (select 1 from storage.objects o where o.bucket_id = 'chat-files' and o.name = t.id::text);
exception when undefined_table or invalid_schema_name then return;      -- a database without Supabase's storage
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. What may be sent
-- ---------------------------------------------------------------------------
create or replace function public._chat_files_on(kind text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select f.is_on from public.features f where f.key = case _chat_files_on.kind when 'file' then 'chat_files' else 'chat_' || _chat_files_on.kind end), false);
$$;

-- Null, or why not. size: of the file itself. No old Word, Excel and PowerPoint files, because they can carry programs. The phones look
-- into each file too: the server can't, it is locked.
create or replace function public._chat_file_rule(me uuid, kind text, type text, size integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if kind is distinct from 'file' then return public._pt_err('not_valid', 'This can''t be sent.'); end if;
  if not public._chat_files_on(kind) then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if type in ('image/jpeg', 'image/png', 'image/webp') then
    if coalesce(size, 0) not between 1 and 1048576 then return public._pt_err('not_valid', 'This photo is too large (1 MB at most).'); end if;
  elsif type in ('application/pdf', 'text/plain', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.presentationml.presentation') then
    if coalesce(size, 0) not between 1 and 10485760 then return public._pt_err('not_valid', 'This document is too large (10 MB at most).'); end if;
  else return public._pt_err('not_valid', 'This kind of file can''t be sent.');
  end if;
  if (select count(*) from public.chat_facts f where f.sender = me and f.kind = 'file' and f.file is not null and f.at > now() - interval '24 hours') >= 30 then
    return public._pt_err('too_many', 'You can send 30 photos and documents a day.');
  end if;
  return null;
end;
$$;

create or replace function public._chat_file_last_removal() returns bigint
language sql stable security definer set search_path = '' as $$ select coalesce(max(no), 0) from public.chat_removed_files; $$;

-- What every pull says about files. wait: for each of my phones how many files it can fetch. asks: somebody misses a file of mine.
create or replace function public._chat_file_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_files_on('file'), 'rn', public._chat_file_last_removal(),
    'wait', (select coalesce(jsonb_object_agg(q.phone_id, q.n), '{}'::jsonb) from (select n.phone_id, count(*) as n from public.chat_phones p join public.chat_file_needs n on n.phone_id = p.id
        join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
        join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where p.person_id = me and p.out_at is null group by n.phone_id) q),
    'asks', (select count(distinct a.message_id) from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me
      and exists (select 1 from public.chat_phones p where p.person_id = me and p.out_at is null and not (p.id = any (a.cant)))),
    'trash', (select count(*) from public.chat_file_trash t where t.taken_at is null or t.taken_at < now() - interval '1 hour'));
$$;

-- As in 024, plus the files.
create or replace function public._chat_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('paused', s.paused_at is not null, 'contact', s.contact,
    'halt', (select h ->> 'message' from public._chat_halt(me) h where h ->> 'error' in ('paused', 'stopped')),
    'rules', case when s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then jsonb_build_object('rev', s.rules_rev, 'text', s.rules) end,
    'blocked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p)) order by b.at), '[]'::jsonb)
                from public.chat_blocks b join public.profiles p on p.id = b.blocked where b.person_id = me),
    'files', public._chat_file_care(me),
    'reports', case when public.has_perm('chat.moderate') then (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, me)) end)
  from public.chat_settings s where s.id;
$$;
create or replace function public._chat_care_sweep() returns void
language sql security definer set search_path = '' as $$
  update public.chat_reports set items = null, note = null where items is not null and closed_at < now() - interval '90 days';
  delete from public.chat_reports where closed_at < now() - interval '12 months';
  delete from public.chat_stops where until < now();
  select public._chat_file_sweep();
$$;

-- ---------------------------------------------------------------------------
-- 4. Sending a file: start, put it into the storage, push
-- ---------------------------------------------------------------------------
-- Gives the object its name. Asked again with the same message, the answer is the same one.
create or replace function public.chat_file_start(chat uuid, id uuid, kind text, type text, size integer, print text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  w public.chat_files_waiting;
  no jsonb;
begin
  if me is null then return public._chat_no(); end if;
  select * into old from public.chat_facts f where f.id = chat_file_start.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'sent', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := coalesce(public._chat_why_not(chat, me), public._chat_file_rule(me, kind, type, size));
  if no is not null then return no; end if;
  if chat_file_start.id is null or coalesce(chat_file_start.print, '') !~ '^[0-9a-f]{64}$' then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = chat_file_start.print and r.never) then return public._pt_err('removed', 'The club removed this file. It can''t be shared.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  select * into w from public.chat_files_waiting f where f.message_id = chat_file_start.id and f.why = 'send' for update;
  if found and (w.sender <> me or w.print <> chat_file_start.print or w.chat_id <> chat) then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if not found then
    if (select count(*) from public.chat_files_waiting f where f.sender = me and f.ready_at is null) >= 40 then return public._pt_err('too_many', 'Too many files at once. Please wait until some have gone.'); end if;
    insert into public.chat_files_waiting (why, message_id, chat_id, sender, print, size) values ('send', chat_file_start.id, chat, me, chat_file_start.print, chat_file_start.size + 28)
      on conflict (message_id) where why = 'send' do nothing returning * into w;
    if w.id is null then return public._pt_err('too_fast', 'Please try again.'); end if;
  end if;
  return jsonb_build_object('ok', true, 'path', w.id);
end;
$$;

-- The message itself, once its file is there. more: what the phones show before they have the file.
create or replace function public.chat_push_file(phone uuid, chat uuid, id uuid, kind text, body text, salt text, reply_to uuid, key text, more jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  old public.chat_facts;
  w public.chat_files_waiting;
  no jsonb;
  n bigint;
  rn bigint;
  size integer;
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  select * into old from public.chat_facts f where f.id = chat_push_file.id;
  if found then
    if old.sender = me and old.chat_id = chat then return jsonb_build_object('ok', true, 'no', old.no, 'at', public._chat_ms(old.at)); end if;
    return public._pt_err('not_valid', 'This message can''t be sent.');
  end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  select * into w from public.chat_files_waiting f where f.message_id = chat_push_file.id and f.why = 'send' and f.sender = me and f.chat_id = chat and f.ready_at is null for update;
  if not found or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  size := w.size - 28;
  no := public._chat_file_rule(me, kind, more ->> 'type', size);
  if no is not null then return no; end if;
  if exists (select 1 from public.chat_removed_files r where r.print = w.print and r.never) then
    delete from public.chat_files_waiting f where f.id = w.id;
    return public._pt_err('removed', 'The club removed this file. It can''t be shared.');
  end if;
  if coalesce(salt, '') !~ '^[0-9a-f]{32}$' or coalesce(chat_push_file.key, '') !~ '^[0-9a-f]{64}$' or body is null or char_length(body) > 2000
    or char_length(coalesce(more ->> 'preview', '')) > 14000 or coalesce(more ->> 'preview', '') !~ '^[A-Za-z0-9+/]*={0,2}$' then return public._pt_err('not_valid', 'This message can''t be sent.'); end if;
  if public._chat_fast(me, true) then return public._pt_err('too_fast', 'You were sending too fast. Please wait a minute.'); end if;
  rn := public._chat_file_last_removal();
  n := public._chat_put(chat, chat_push_file.id, me, kind, body, salt, reply_to, jsonb_strip_nulls(jsonb_build_object('print', w.print, 'size', size, 'type', more ->> 'type', 'rn', rn,
    'name', left(public._chat_clean_name(more ->> 'name'), 120), 'preview', nullif(more ->> 'preview', ''), 'seconds', case when more ? 'seconds' then least(greatest((more ->> 'seconds')::numeric, 0), 3600)::integer end,
    'w', case when more ? 'w' then least(greatest((more ->> 'w')::numeric, 1), 20000)::integer end, 'h', case when more ? 'h' then least(greatest((more ->> 'h')::numeric, 1), 20000)::integer end)));
  update public.chat_facts f set file = w.print where f.id = chat_push_file.id;
  insert into public.chat_file_needs (file_id, phone_id)
  select w.id, f.id from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null and f.seen_at > now() - interval '90 days'
  where m.chat_id = chat and m.left_at is null and m.shut_at is null and f.id <> phone;
  if found then update public.chat_files_waiting f set ready_at = now(), key = chat_push_file.key where f.id = w.id;
  else delete from public.chat_files_waiting f where f.id = w.id; end if;             -- nobody else has a phone with chat
  return jsonb_build_object('ok', true, 'no', n, 'at', public._chat_ms(now()), 'rn', rn);
exception when unique_violation or invalid_text_representation or numeric_value_out_of_range then
  return public._pt_err('not_valid', 'This message can''t be sent.');
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Fetching, asking again
-- ---------------------------------------------------------------------------
-- Everything about files for this phone: what it can fetch, whose question it can answer, and a little rubbish to take out.
create or replace function public.chat_files(phone uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  bin jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  with t as (select x.id from public.chat_file_trash x where x.taken_at is null or x.taken_at < now() - interval '1 hour' order by x.at limit 20 for update skip locked),
    u as (update public.chat_file_trash x set taken_at = now(), taken_by = me from t where x.id = t.id returning x.id)
  select coalesce(jsonb_agg(u.id), '[]'::jsonb) into bin from u;
  return jsonb_build_object('ok', true, 'trash', bin,
    'files', (select coalesce(jsonb_agg(q.j order by q.at desc), '[]'::jsonb) from (
      select f.at, jsonb_build_object('message', f.message_id, 'path', f.id, 'key', f.key, 'print', f.print, 'size', f.size - 28) as j
      from public.chat_file_needs n join public.chat_files_waiting f on f.id = n.file_id and f.ready_at is not null
      join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null
      where n.phone_id = phone order by f.at desc limit 200) q),
    'asks', (select coalesce(jsonb_agg(distinct jsonb_build_object('message', x.id, 'print', x.file)), '[]'::jsonb)
      from public.chat_file_asks a join public.chat_facts x on x.id = a.message_id where x.sender = me and not (phone = any (a.cant))));
end;
$$;

-- "On my phone", or "not needed", for these messages (P3).
create or replace function public.chat_file_ack(phone uuid, messages uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  if coalesce(cardinality(messages), 0) not between 1 and 500 then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  delete from public.chat_file_needs n using public.chat_files_waiting f where f.id = n.file_id and n.phone_id = phone and f.message_id = any (messages);
  delete from public.chat_file_asks a where a.phone_id = phone and a.message_id = any (messages);
  delete from public.chat_files_waiting f where f.message_id = any (messages) and f.ready_at is not null and f.why <> 'report' and not exists (select 1 from public.chat_file_needs n where n.file_id = f.id);
  return jsonb_build_object('ok', true);
end;
$$;

-- This phone has the message and not its file. When the file still waits for somebody, it is there at once; otherwise the sender's phone is asked.
create or replace function public.chat_file_ask(phone uuid, message uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  w uuid;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  select f.* into x from public.chat_facts f join public.chat_people m on m.chat_id = f.chat_id and m.person_id = me and m.left_at is null and m.shut_at is null and f.no > m.from_no
  where f.id = message and f.file is not null and f.gone_no is null;
  if not found then return public._pt_err('not_found', 'This file can''t be asked for any more.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = x.file and (r.never or r.at >= x.at)) then return public._pt_err('removed', 'The club removed this file.'); end if;
  select f.id into w from public.chat_files_waiting f where f.message_id = message and f.why <> 'report' and f.ready_at is not null order by f.ready_at desc limit 1 for update;
  if found then
    insert into public.chat_file_needs (file_id, phone_id) values (w, phone) on conflict do nothing;
    return jsonb_build_object('ok', true, 'there', true);
  end if;
  if not exists (select 1 from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null and f.id <> phone
      where m.chat_id = x.chat_id and m.person_id = x.sender and m.left_at is null and m.shut_at is null) then
    return public._pt_err('gone', 'The sender isn''t in this group any more, or has no phone with chat.');
  end if;
  insert into public.chat_file_asks (message_id, phone_id) values (message, phone) on conflict (message_id, phone_id) do update set at = now(), cant = '{}';
  perform public._chat_signal(x.chat_id, 0);
  return jsonb_build_object('ok', true, 'there', false);
end;
$$;

-- The sender's phone answers: here it comes (a name for the object), or it hasn't got it either.
create or replace function public.chat_file_give(phone uuid, message uuid, size integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into x from public.chat_facts f where f.id = message and f.sender = me and f.file is not null and f.gone_no is null;
  if not found or not exists (select 1 from public.chat_file_asks a where a.message_id = message) then return public._pt_err('not_found', 'Nobody asks for this any more.'); end if;
  if size is null then
    update public.chat_file_asks a set cant = array_append(a.cant, phone) where a.message_id = message and not (phone = any (a.cant))
      and exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me);
    return jsonb_build_object('ok', true);
  end if;
  if size not between 1 and 10485760 then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  -- Up already with a key the phone has lost: a new object.
  delete from public.chat_files_waiting f where f.message_id = message and f.why = 'again' and f.ready_at is null and public._chat_file_there(f.id, f.size);
  insert into public.chat_files_waiting as f (why, message_id, chat_id, sender, print, size) values ('again', message, x.chat_id, me, x.file, size + 28)
    on conflict (message_id) where why = 'again' and ready_at is null do update set size = excluded.size returning * into w;
  return jsonb_build_object('ok', true, 'path', w.id);
end;
$$;
create or replace function public.chat_file_given(message uuid, key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into w from public.chat_files_waiting f where f.message_id = message and f.why = 'again' and f.sender = me and f.ready_at is null for update;
  if not found then return public._pt_err('not_found', 'Nobody asks for this any more.'); end if;
  if coalesce(chat_file_given.key, '') !~ '^[0-9a-f]{64}$' or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  insert into public.chat_file_needs (file_id, phone_id) select w.id, a.phone_id from public.chat_file_asks a where a.message_id = message on conflict do nothing;
  if found then update public.chat_files_waiting f set ready_at = now(), key = chat_file_given.key where f.id = w.id;
  else delete from public.chat_files_waiting f where f.id = w.id; end if;
  delete from public.chat_file_asks a where a.message_id = message;
  perform public._chat_signal(w.chat_id, 0);
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Full removal by the club (D6, F7)
-- ---------------------------------------------------------------------------
-- By a message that carries the file: one in a group the staff member is in, or one that was reported to them.
create or replace function public.chat_file_remove(message uuid, reason text, never boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
  words text := left(public._chat_clean_name(reason), 200);
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t remove files.'); end if;
  select * into x from public.chat_facts f where f.id = message and f.file is not null;
  if not found or not (exists (select 1 from public.chat_people m where m.chat_id = x.chat_id and m.person_id = me and m.left_at is null)
      or exists (select 1 from public.chat_reports r where r.message_id = x.id and public._chat_sees(r, me))) then
    return public._pt_err('not_found', 'This file can''t be removed any more.');
  end if;
  if x.sender is distinct from me and not public._chat_judges(me, x.sender, coalesce(public._chat_rank(x.sender), 0)) then return public._pt_err('not_allowed', 'You can''t remove a file of this person. Ask a Super Admin.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  if exists (select 1 from public.chat_removed_files r where r.print = x.file and r.at >= (select max(f.at) from public.chat_facts f where f.file = x.file) and (r.never or not coalesce(chat_file_remove.never, false))) then
    return jsonb_build_object('ok', true);                                                                    -- pressed twice
  end if;
  insert into public.chat_removed_files (print, never, reason, by_id, by_name) values (x.file, coalesce(chat_file_remove.never, false), words, me, (select p.name from public.profiles p where p.id = me));
  delete from public.chat_files_waiting f where f.print = x.file and f.why <> 'report';
  delete from public.chat_file_asks a using public.chat_facts f where f.id = a.message_id and f.file = x.file;
  update public.chat_waiting w set data = w.data - 'preview' where w.id in (select f.id from public.chat_facts f where f.file = x.file);
  perform public._chat_note(case when never then 'file removed, never again' else 'file removed' end, (select p.name from public.profiles p where p.id = x.sender), words, public._chat_rank(x.sender), x.chat_id);
  perform public._chat_ring_all();
  return jsonb_build_object('ok', true);
end;
$$;

-- For every phone, also one whose person has left or can't use chat right now (F8, F10). Prints say nothing to somebody without the file.
create or replace function public.chat_removals(phone uuid, after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  return jsonb_build_object('ok', true, 'removals', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'print', q.print) order by q.no), '[]'::jsonb)
    from (select r.no, r.print from public.chat_removed_files r where r.no > coalesce(chat_removals.after, 0) order by r.no limit 500) q));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Reports with a file (F6)
-- ---------------------------------------------------------------------------
-- As in 024, plus: a message may be a file, without words.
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

-- The reporter's phone brings the file of the reported message, right after the report.
create or replace function public.chat_report_file_start(report uuid, size integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  x text;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into r from public.chat_reports q where q.id = report and q.by_id = me and q.closed_at is null;
  x := (select f.file from public.chat_facts f where f.id = r.message_id);
  if x is null then return public._pt_err('not_found', 'This report needs no file.'); end if;
  if size is null or size not between 1 and 10485760 then return public._pt_err('not_valid', 'This file can''t be sent.'); end if;
  delete from public.chat_files_waiting f where f.report_id = r.id and f.ready_at is null and public._chat_file_there(f.id, f.size);
  insert into public.chat_files_waiting as f (why, message_id, report_id, chat_id, sender, print, size) values ('report', r.message_id, r.id, r.chat_id, me, x, size + 28)
    on conflict (report_id) where why = 'report' do update set size = case when f.ready_at is null then excluded.size else f.size end returning * into w;
  return jsonb_build_object('ok', true, 'path', w.id, 'done', w.ready_at is not null);
end;
$$;
create or replace function public.chat_report_file_done(report uuid, key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w public.chat_files_waiting;
begin
  select * into w from public.chat_files_waiting f where f.report_id = report and f.sender = me for update;
  if me is null or not found then return public._pt_err('not_found', 'This report needs no file.'); end if;
  if w.ready_at is not null then return jsonb_build_object('ok', true); end if;
  if coalesce(chat_report_file_done.key, '') !~ '^[0-9a-f]{64}$' or not public._chat_file_there(w.id, w.size) then return public._pt_err('no_file', 'The file didn''t arrive. Please try again.'); end if;
  update public.chat_files_waiting f set ready_at = now(), key = chat_report_file_done.key where f.id = w.id;
  return jsonb_build_object('ok', true);
end;
$$;
-- For the staff who may read the report. The print proves on their side that it is the file that was sent.
create or replace function public.chat_report_file(report uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  w public.chat_files_waiting;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  select * into r from public.chat_reports q where q.id = report;
  if not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  select * into w from public.chat_files_waiting f where f.report_id = r.id and f.ready_at is not null;
  if not found then return public._pt_err('no_file', case when r.closed_at is null then 'The reporter''s phone hasn''t sent the file, or didn''t have it.' else 'The file was deleted when the report was closed.' end); end if;
  perform public._chat_note('reported file opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true, 'path', w.id, 'key', w.key, 'print', w.print, 'size', w.size - 28);
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. A group's picture
-- ---------------------------------------------------------------------------
-- It travels like a message and isn't kept here (D3): each phone keeps it. quiet: the same one once more, for people who were just added.
create or replace function public.chat_picture(chat uuid, id uuid, picture text, quiet boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  no jsonb;
begin
  if not public._chat_runs(chat, me) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if exists (select 1 from public.chat_facts f where f.id = chat_picture.id) then return jsonb_build_object('ok', true); end if;
  no := public._chat_why_not(chat, me);
  if no is not null then return no; end if;
  if not public._chat_files_on('file') then return public._pt_err('off', 'Photos and documents are turned off right now.'); end if;
  if chat_picture.id is null or char_length(coalesce(picture, '')) > 40000 or coalesce(picture, '') !~ '^[A-Za-z0-9+/]*={0,2}$' then return public._pt_err('not_valid', 'This picture can''t be used.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  perform public._chat_put(chat, chat_picture.id, me, 'system', case when not coalesce(quiet, false) then (select public._chat_name(p) from public.profiles p where p.id = me)
    || case when coalesce(picture, '') = '' then ' took the group''s picture away' else ' changed the group''s picture' end end, null, null,
    jsonb_build_object('what', 'picture', 'quiet', coalesce(quiet, false), 'picture', nullif(picture, '')));
  if not coalesce(quiet, false) then perform public._chat_note('picture changed', null, null, null, chat); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. The storage: who may put, fetch and delete which object
-- ---------------------------------------------------------------------------
create or replace function public.chat_file_can_put(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.has_perm('chat.use') and exists (select 1 from public.chat_files_waiting f where f.id::text = chat_file_can_put.name and f.sender = public._chat_me() and f.ready_at is null and f.at > now() - interval '1 day');
$$;
create or replace function public.chat_file_can_get(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_me() is not null and (exists (select 1 from public.chat_file_trash t where t.id::text = chat_file_can_get.name and t.taken_by = public._chat_me())     -- needed to delete it
    or public.has_perm('chat.use') and exists (select 1 from public.chat_files_waiting f join public.chat_file_needs n on n.file_id = f.id
      join public.chat_phones p on p.id = n.phone_id and p.person_id = public._chat_me() and p.out_at is null
      join public.chat_people m on m.chat_id = f.chat_id and m.person_id = p.person_id and m.left_at is null and m.shut_at is null
      where f.id::text = chat_file_can_get.name and f.ready_at is not null)
    or exists (select 1 from public.chat_files_waiting f join public.chat_reports r on r.id = f.report_id where f.id::text = chat_file_can_get.name and f.ready_at is not null and public._chat_sees(r, public._chat_me())));
$$;
create or replace function public.chat_file_can_bin(name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_me() is not null and exists (select 1 from public.chat_file_trash t where t.id::text = chat_file_can_bin.name and t.taken_by = public._chat_me());
$$;

do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'storage' and table_name = 'buckets' and column_name = 'file_size_limit') then
    raise notice 'No Supabase storage here: chat works without files.';
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('chat-files', 'chat-files', false, 10485788, array['application/octet-stream'])
    on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  drop policy if exists "chat files: put" on storage.objects;
  create policy "chat files: put" on storage.objects for insert to authenticated with check (bucket_id = 'chat-files' and public.chat_file_can_put(name));
  drop policy if exists "chat files: get" on storage.objects;
  create policy "chat files: get" on storage.objects for select to authenticated using (bucket_id = 'chat-files' and public.chat_file_can_get(name));
  drop policy if exists "chat files: bin" on storage.objects;
  create policy "chat files: bin" on storage.objects for delete to authenticated using (bucket_id = 'chat-files' and public.chat_file_can_bin(name));
end $$;

-- ---------------------------------------------------------------------------
-- 10. Who may call what
-- ---------------------------------------------------------------------------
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
select 'chat knows files' as what, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname = '_chat_care' and prosrc like '%_chat_file_care%'
    or proname = '_chat_care_sweep' and prosrc like '%_chat_file_sweep%' or proname = 'chat_report' and prosrc like '%x.file%')) = 3 then 'OK' else 'RUN 028 AGAIN' end as result
union all select 'the storage is private', case when (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'chat files: %' and roles = '{authenticated}') = 3
    and exists (select 1 from storage.buckets where id = 'chat-files' and not coalesce((to_jsonb(buckets) ->> 'public')::boolean, true)) then 'OK' else 'NO STORAGE: chat works without files' end
union all select 'nobody reads the tables directly', case when not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname ~ '^chat(s$|_)'
    and (has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select') or not c.relrowsecurity)) then 'OK' else 'RUN 028 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 028 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat_files';

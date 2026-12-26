-- =====================================================================
-- AnchorClub — chat on the server (stage 12)
-- (run once in Supabase -> SQL Editor, AFTER 022). Safe to re-run: groups, phones, waiting
-- messages, the switch and the permissions somebody set are kept.
--
-- Each phone is the home of its own messages. The server only passes them on, and drops the
-- words when every phone has them, or after 30 days. docs/chat.md is the plan; the numbers
-- (R1, F3, D11) are the ones there. docs/chat-server.md says what is built and why.
--
-- * chats         one row a group. last_no: the newest number given. dropped_no: up to here some
--                 words are gone, so a phone that has less is missing something.
-- * chat_people   who is in, from which number (from_no), and stay: new at each joining.
-- * chat_phones   the app on one phone. At most two for a person.
-- * chat_got      for each phone and group: everything up to got_no is saved there.
-- * chat_waiting  THE WORDS, only until every phone has them.
-- * chat_facts    who, when, which number, a fingerprint. Never words. 12 months, delete marks as long as the group.
-- * chat_log      what was done to groups and by whom. 12 months.
-- * chat_rate     chat's own speed counter, so writing never stops paying with points.
-- * The tables are closed. Everything goes through the functions below.
-- * Order of locks everywhere: the group's row first, several groups by id, then the speed counter.
--
-- RUN THIS FILE AGAIN after re-running 014, 018 or 019: they put back a list of permission groups or
-- a lock that doesn't know chat. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.chat_settings (
  id       boolean primary key default true check (id),   -- one row
  swept_at timestamptz not null default now()
);
insert into public.chat_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.chats (
  id         uuid primary key,                            -- made by the phone that opens it, so a repeat opens it once
  name       text not null check (char_length(name) between 2 and 40),
  colour     smallint not null default 0 check (colour between 0 and 4),
  who        text not null default 'all' check (who in ('all', 'staff')),   -- who may write
  owner_id   uuid references public.profiles (id) on delete set null,
  last_no    bigint not null default 0,
  dropped_no bigint not null default 0,
  gone_no    bigint not null default 0,                   -- numbers the delete marks
  rev        bigint not null default 1,                   -- goes up when the name, the people or a person's name change
  opened_at  timestamptz not null default now(),
  closed_at  timestamptz
) with (fillfactor = 50);
create index if not exists chats_owner on public.chats (owner_id);

create table if not exists public.chat_people (
  chat_id   uuid not null references public.chats (id) on delete cascade,
  person_id uuid not null references public.profiles (id) on delete cascade,
  stay      uuid not null default gen_random_uuid(),
  from_no   bigint not null default 0,                    -- sees only what is newer
  read_no   bigint not null default 0,
  joined_at timestamptz not null default now(),
  left_at   timestamptz,                                  -- null: in it now
  left_no   bigint,
  left_how  text check (left_how in ('left', 'removed')),
  shut_at   timestamptz,                                  -- not approved any more since then
  primary key (chat_id, person_id)
) with (fillfactor = 70);
create index if not exists chat_people_person on public.chat_people (person_id);

create table if not exists public.chat_phones (
  id         uuid primary key,                            -- a random number the app made and keeps with its messages
  person_id  uuid not null references public.profiles (id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 40),
  session_id uuid,                                        -- the login it uses
  added_at   timestamptz not null default now(),
  seen_at    timestamptz not null default now(),
  out_at     timestamptz                                  -- logged out
) with (fillfactor = 70);
create index if not exists chat_phones_person on public.chat_phones (person_id);

create table if not exists public.chat_got (
  phone_id uuid not null references public.chat_phones (id) on delete cascade,
  chat_id  uuid not null references public.chats (id) on delete cascade,
  got_no   bigint not null default 0,
  primary key (phone_id, chat_id)
) with (fillfactor = 70);
create index if not exists chat_got_chat on public.chat_got (chat_id);

create table if not exists public.chat_waiting (
  chat_id  uuid not null references public.chats (id) on delete cascade,
  no       bigint not null,
  id       uuid not null,
  sender   uuid references public.profiles (id) on delete cascade,
  kind     text not null,                                 -- text, system; later steps add their own
  body     text,                                          -- null: deleted while it waited
  salt     text,                                          -- made by the sender's phone; with it the fingerprint can be checked
  reply_to uuid,                                          -- only the id: the phone shows its own copy (R10)
  data     jsonb,                                         -- for the app, in a system line
  at       timestamptz not null default now(),
  primary key (chat_id, no)
);
create index if not exists chat_waiting_at on public.chat_waiting (at);

create table if not exists public.chat_facts (
  id      uuid primary key,
  chat_id uuid not null references public.chats (id) on delete cascade,
  no      bigint not null,
  sender  uuid,                                           -- stays when the account is gone: a number without a name
  kind    text not null,
  print   text,                                           -- sha256 of id, salt and words
  at      timestamptz not null default now(),
  gone_no bigint,                                         -- the delete mark
  gone_by text check (gone_by in ('sender', 'staff')),
  unique (chat_id, no)
);
create index if not exists chat_facts_gone on public.chat_facts (chat_id, gone_no) where gone_no is not null;
create index if not exists chat_facts_at on public.chat_facts (at);

create table if not exists public.chat_log (
  id      bigint generated always as identity primary key,
  at      timestamptz not null default now(),
  by_id   uuid,
  by_name text,
  chat_id uuid,
  chat    text,                                           -- its name then
  what    text not null,
  person  text,
  note    text
);
create index if not exists chat_log_at on public.chat_log (at);

create table if not exists public.chat_rate (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  minute_at timestamptz not null default now(), minute_n integer not null default 0,
  hour_at   timestamptz not null default now(), hour_n   integer not null default 0,
  acts_at   timestamptz not null default now(), acts_n   integer not null default 0   -- everything but sending
);

do $$
declare t text;
begin
  foreach t in array array['chat_settings', 'chats', 'chat_people', 'chat_phones', 'chat_got', 'chat_waiting', 'chat_facts', 'chat_log', 'chat_rate'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. The switch and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat', 'Chat', 'Nobody can write or receive messages. Chats stay on the phones, and waiting messages wait up to 30 days.', 100)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

alter table public.permission_keys drop constraint if exists permission_keys_grp_check;
alter table public.permission_keys add constraint permission_keys_grp_check
  check (grp in ('members', 'points', 'news', 'companies', 'promos', 'chat', 'settings'));
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.use',         'chat', 'Use chat in the phone app',                                470, true, true, true),
  ('chat.open_groups', 'chat', 'Open chat groups and choose who is in them',               475, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat' where key = 'chat.use';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('chat.use', 'chat.open_groups')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Helpers
-- ---------------------------------------------------------------------------
-- The caller, while their login lives. A login token works up to an hour after its login is ended; chat doesn't.
create or replace function public._chat_me() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.profiles p
  where p.id = (select auth.uid())
    and exists (select 1 from auth.sessions s where s.user_id = p.id and s.id::text = (select auth.jwt()) ->> 'session_id');
$$;

create or replace function public._chat_no(what text default null) returns jsonb
language sql immutable set search_path = '' as $$
  select public._pt_err('not_allowed', coalesce(what, 'Chat isn''t open to you right now.'));
$$;
-- The same words for "doesn't exist" and "not yours".
create or replace function public._chat_unknown() returns jsonb
language sql immutable set search_path = '' as $$ select public._pt_err('not_found', 'This group isn''t there any more.'); $$;

create or replace function public._chat_name(p public.profiles) returns text
language sql immutable set search_path = '' as $$ select coalesce(nullif(p.display_name, ''), p.name); $$;

create or replace function public._chat_ms(t timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from t) * 1000)::bigint; $$;

create or replace function public._chat_print(id uuid, salt text, body text) returns text
language sql immutable set search_path = '' as $$
  select encode(extensions.digest(convert_to(id::text || ':' || salt || ':' || body, 'UTF8'), 'sha256'), 'hex');
$$;

-- 20 messages a minute and 300 an hour; 60 other things a minute.
create or replace function public._chat_fast(person uuid, sends boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare r public.chat_rate;
begin
  insert into public.chat_rate (person_id) values (person) on conflict (person_id) do nothing;
  select * into r from public.chat_rate where person_id = person for update;
  if sends then
    if r.minute_at < now() - interval '1 minute' then r.minute_at := now(); r.minute_n := 0; end if;
    if r.hour_at < now() - interval '1 hour' then r.hour_at := now(); r.hour_n := 0; end if;
    if r.minute_n >= 20 or r.hour_n >= 300 then return true; end if;
    r.minute_n := r.minute_n + 1; r.hour_n := r.hour_n + 1;
  else
    if r.acts_at < now() - interval '1 minute' then r.acts_at := now(); r.acts_n := 0; end if;
    if r.acts_n >= 60 then return true; end if;
    r.acts_n := r.acts_n + 1;
  end if;
  update public.chat_rate set minute_at = r.minute_at, minute_n = r.minute_n, hour_at = r.hour_at, hour_n = r.hour_n, acts_at = r.acts_at, acts_n = r.acts_n
  where person_id = person;
  return false;
end;
$$;

-- "Look now": only the group's id and a number, only to people in it now whose app was here in the last 3 minutes, each on a
-- channel of their own. Supabase keeps these for days, so never words. A lost one does no harm: the next pull catches up.
create or replace function public._chat_signal(p_chat uuid, p_no bigint, also uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then return; end if;
  execute $q$
    select realtime.send(jsonb_build_object('chat', $1, 'no', $2), 'chat', 'inbox:' || w.id, true)
    from (select person_id as id from public.chat_people where chat_id = $1 and left_at is null and shut_at is null union select $3 where $3 is not null) w
    where exists (select 1 from public.chat_phones f where f.person_id = w.id and f.out_at is null and f.seen_at > now() - interval '3 minutes')
  $q$ using p_chat, p_no, also;
end;
$$;

-- Drops what every phone has. Call it with the group's row locked. A phone counts while its person is in the group, for 24 hours
-- after they left (they can undo), and for 90 days after it was last seen.
create or replace function public._chat_trim(p_chat uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  low bigint;
begin
  select min(g.got_no) into low
  from public.chat_got g
  join public.chat_phones f on f.id = g.phone_id and f.out_at is null and f.seen_at > now() - interval '90 days'
  join public.chat_people p on p.chat_id = g.chat_id and p.person_id = f.person_id and (p.left_at is null or p.left_at > now() - interval '24 hours')
  where g.chat_id = p_chat;
  if low is null then select last_no into low from public.chats where id = p_chat; end if;
  delete from public.chat_waiting where chat_id = p_chat and no <= low;
  update public.chats set dropped_no = least(low, last_no) where id = p_chat and dropped_no < least(low, last_no);
end;
$$;

-- Gives the next number and puts an event in the box. The update locks the group's row, so numbers have no gaps and no doubles (R3).
create or replace function public._chat_put(p_chat uuid, p_id uuid, p_sender uuid, p_kind text, p_body text, p_salt text, p_reply uuid, p_data jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare n bigint;
begin
  update public.chats set last_no = last_no + 1 where id = p_chat returning last_no into n;
  insert into public.chat_facts (id, chat_id, no, sender, kind, print) values (p_id, p_chat, n, p_sender, p_kind,
    case when p_salt is not null then public._chat_print(p_id, p_salt, p_body) end);
  insert into public.chat_waiting (chat_id, no, id, sender, kind, body, salt, reply_to, data) values (p_chat, n, p_id, p_sender, p_kind, p_body, p_salt, p_reply, p_data);
  perform public._chat_signal(p_chat, n);
  return n;
end;
$$;

-- A line everybody in the group sees, like "Gallen added Mei", and the same for the club's log.
create or replace function public._chat_line(p_chat uuid, line text, p_data jsonb, what text, person text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if line is not null then
    perform public._chat_put(p_chat, gen_random_uuid(), (select id from public.profiles where id = (select auth.uid())), 'system', line, null, null, p_data);
  end if;
  insert into public.chat_log (by_id, by_name, chat_id, chat, what, person)
  select (select auth.uid()), (select name from public.profiles where id = (select auth.uid())), c.id, c.name, _chat_line.what, _chat_line.person
  from public.chats c where c.id = p_chat;
end;
$$;

-- Puts somebody in, seeing from now on (F2). Their phones start here too. Call it with the group's row locked.
create or replace function public._chat_join(p_chat uuid, person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n bigint := (select last_no from public.chats where id = p_chat);
begin
  insert into public.chat_people (chat_id, person_id, from_no, read_no) values (p_chat, person, n, n)
  on conflict (chat_id, person_id) do update set stay = gen_random_uuid(), from_no = n, read_no = n, joined_at = now(), left_at = null, left_no = null, left_how = null, shut_at = null;
  insert into public.chat_got (phone_id, chat_id, got_no) select f.id, p_chat, n from public.chat_phones f where f.person_id = person and f.out_at is null
  on conflict (phone_id, chat_id) do update set got_no = n;
end;
$$;

-- What somebody else's role may do in chat, by their account and not by how they are logged in (a colleague's code can't be asked here).
create or replace function public._chat_may(person uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(public._perm_lock(r.role, k), (select granted from public.role_permissions x where x.role = r.role and x.perm = k), false)
    from (select case when p.is_developer then 'developer' when p.is_super_admin then 'super_admin' when p.is_admin then 'admin' else 'member' end as role
          from public.profiles p where p.id = person and p.status = 'approved') r), false);
$$;

-- The owner left, lost the role or isn't approved any more: another staff member in the group runs it, the one who is in it longest.
-- With none there, a Super Admin is put in, from now on. A line says so (F9). Call it with the group's row locked.
create or replace function public._chat_next_owner(p_chat uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.chats;
  heir uuid; shown text;
begin
  select * into c from public.chats where id = p_chat;
  select p.id into heir
  from public.profiles p left join public.chat_people m on m.chat_id = p_chat and m.person_id = p.id and m.left_at is null
  where p.is_admin and public._chat_may(p.id, 'chat.open_groups') and p.id is distinct from c.owner_id and (m.person_id is not null or p.is_super_admin)
  order by (m.person_id is null), m.joined_at, p.is_developer, p.registered_at limit 1;
  update public.chats set owner_id = heir, rev = rev + 1 where id = p_chat;
  if heir is null then return; end if;
  if not exists (select 1 from public.chat_people where chat_id = p_chat and person_id = heir and left_at is null) then
    perform public._chat_join(p_chat, heir);
  end if;
  select public._chat_name(p) into shown from public.profiles p where p.id = heir;
  perform public._chat_line(p_chat, shown || ' runs this group now', jsonb_build_object('what', 'owner', 'who', heir), 'owner', shown);
end;
$$;

-- Everything about a group that a phone shows. Never a phone number or an email address.
create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', c.name, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

-- May the caller run this group? Only a group they are in themselves: nobody adds themselves to read along (D2).
create or replace function public._chat_runs(p_chat uuid, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and public.has_perm('chat.use') and public.has_perm('chat.open_groups')
    and exists (select 1 from public.chat_people where chat_id = p_chat and person_id = me and left_at is null);
$$;

-- Three places where step 024 (care and control) adds its own rules: why somebody can't write anywhere right now, what every pull also
-- brings, and what else time takes away. Made only when they are missing, so running this file again never switches those rules off.
do $$
begin
  if to_regprocedure('public._chat_halt(uuid)') is null then
    execute 'create function public._chat_halt(me uuid) returns jsonb language sql stable security definer set search_path = '''' as ''select null::jsonb''';
  end if;
  if to_regprocedure('public._chat_care(uuid)') is null then
    execute 'create function public._chat_care(me uuid) returns jsonb language sql stable security definer set search_path = '''' as ''select null::jsonb''';
  end if;
  if to_regprocedure('public._chat_care_sweep()') is null then
    execute 'create function public._chat_care_sweep() returns void language sql security definer set search_path = '''' as ''select''';
  end if;
end $$;

-- What time takes away. A pull starts it, at most once an hour, so nothing has to be set up in Supabase.
create or replace function public._chat_sweep() returns void
language plpgsql security definer set search_path = '' as $$
declare
  c record;
begin
  perform 1 from public.chat_settings where swept_at < now() - interval '1 hour' for update skip locked;
  if not found then return; end if;
  update public.chat_settings set swept_at = now() where id;
  delete from public.chats where closed_at < now() - interval '30 days';
  for c in select k.id, (select max(w.no) from public.chat_waiting w where w.chat_id = k.id and w.at < now() - interval '30 days') as old
           from public.chats k order by k.id for update of k loop
    if c.old is not null then                                                       -- D11: 30 days, then dropped
      delete from public.chat_waiting where chat_id = c.id and no <= c.old;
      update public.chats set dropped_no = greatest(dropped_no, c.old) where id = c.id;
    end if;
    -- F10: a wrong tap on Reject costs nothing for 7 days.
    delete from public.chat_people where chat_id = c.id and shut_at < now() - interval '7 days';
    if found then update public.chats set rev = rev + 1 where id = c.id; end if;
    perform public._chat_trim(c.id);
  end loop;
  delete from public.chat_phones where greatest(seen_at, out_at) < now() - interval '400 days';
  delete from public.chat_facts where at < now() - interval '12 months' and gone_no is null;   -- D12
  delete from public.chat_log where at < now() - interval '12 months';
  perform public._chat_care_sweep();
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Phones
-- ---------------------------------------------------------------------------
create or replace function public._chat_my_phones(me uuid, this uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'this', f.id = this, 'added', public._chat_ms(f.added_at), 'seen', public._chat_ms(f.seen_at)) order by f.added_at), '[]'::jsonb)
  from public.chat_phones f where f.person_id = me and f.out_at is null and f.seen_at > now() - interval '90 days';
$$;

-- The app calls this at each login and first start. A phone starts empty: from now on (F14).
create or replace function public.chat_phone_add(phone uuid, phone_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  sid uuid := ((select auth.jwt()) ->> 'session_id')::uuid;
  f public.chat_phones;
  shown text := left(coalesce(nullif(trim(regexp_replace(phone_name, '[[:cntrl:]]', '', 'g')), ''), 'Phone'), 40);
  c record;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if phone is null then return public._pt_err('not_valid', 'Missing phone.'); end if;
  -- Wait for the groups first, so that nothing is dropped between here and this phone's own numbers.
  for c in select k.id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.left_at is null order by k.id for update of k loop end loop;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;   -- also: one at a time for a person
  select * into f from public.chat_phones where id = phone;
  if found and f.person_id <> me then return public._pt_err('not_valid', 'This phone belongs to another account.'); end if;
  if f.id is not null and f.out_at is not null and f.session_id = sid then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  end if;
  if f.id is null or f.out_at is not null or f.seen_at < now() - interval '90 days' then
    if (select count(*) from public.chat_phones x where x.person_id = me and x.id <> phone and x.out_at is null and x.seen_at > now() - interval '90 days') >= 2 then
      return public._pt_err('two_phones', 'Chat works on two phones at most. Log one of them out first.') || jsonb_build_object('phones', public._chat_my_phones(me, null));
    end if;
  end if;
  insert into public.chat_phones (id, person_id, name, session_id) values (phone, me, shown, sid)
  on conflict (id) do update set name = shown, session_id = sid, seen_at = now(), out_at = null,
    added_at = case when chat_phones.out_at is null then chat_phones.added_at else now() end;
  insert into public.chat_got (phone_id, chat_id, got_no)
  select phone, k.id, k.last_no from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.left_at is null
  on conflict (phone_id, chat_id) do nothing;
  return jsonb_build_object('ok', true, 'phones', public._chat_my_phones(me, phone));
end;
$$;

-- Logs one of the caller's phones out: this one (its own login ends in the app), or a lost one, whose login ends here at once.
create or replace function public.chat_phone_out(phone uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  f public.chat_phones;
  c record;
begin
  if me is null then return public._chat_no(); end if;
  for c in select k.id from public.chats k join public.chat_got g on g.chat_id = k.id and g.phone_id = phone order by k.id for update of k loop end loop;
  update public.chat_phones set out_at = now() where id = phone and person_id = me and out_at is null returning * into f;
  if not found then return jsonb_build_object('ok', true); end if;
  for c in select chat_id from public.chat_got where phone_id = phone loop perform public._chat_trim(c.chat_id); end loop;
  delete from public.chat_got where phone_id = phone;
  if f.session_id::text is distinct from (select auth.jwt()) ->> 'session_id' then
    delete from auth.sessions where id = f.session_id and user_id = me;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Passing on
-- ---------------------------------------------------------------------------
-- Why this person can't write in this group now, or null.
create or replace function public._chat_why_not(p_chat uuid, me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.chats;
  halt jsonb;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  select * into c from public.chats k where k.id = p_chat
    and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me and m.left_at is null);
  if not found then
    if exists (select 1 from public.chat_people m where m.chat_id = p_chat and m.person_id = me) then return public._pt_err('not_in', 'You are not in this group any more.'); end if;
    return public._chat_unknown();
  end if;
  if c.closed_at is not null then return public._pt_err('closed', 'This group is closed.'); end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

-- One message. The phone makes the id and the salt. The same id again gets the first answer (R1, R2).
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

-- "Everything up to this number is saved on my phone": [{"chat", "stay", "no"}, ...]. Said only after the phone has saved it (P3).
create or replace function public._chat_ack(phone uuid, me uuid, got jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a record;
begin
  for a in
    select k.id, k.last_no, x.no from public.chats k
    join lateral (select max((e ->> 'no')::numeric)::bigint as no, min(e ->> 'stay') as stay
                  from jsonb_array_elements(got) e where e ->> 'chat' = k.id::text and e ->> 'no' ~ '^[0-9]{1,15}$') x on x.no is not null
    join public.chat_people m on m.chat_id = k.id and m.person_id = me and m.stay::text = x.stay
    join public.chat_got g on g.chat_id = k.id and g.phone_id = phone and g.got_no < least(x.no, k.last_no)
    order by k.id for update of k
  loop
    update public.chat_got set got_no = greatest(got_no, least(a.no, a.last_no)) where phone_id = phone and chat_id = a.id;
    perform public._chat_trim(a.id);
  end loop;
end;
$$;
create or replace function public.chat_ack(phone uuid, got jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  elsif jsonb_typeof(got) is distinct from 'array' or jsonb_array_length(got) > 500 then
    return public._pt_err('not_valid', 'Something went wrong. Please try again.');
  end if;
  perform public._chat_ack(phone, me, got);
  return jsonb_build_object('ok', true);
end;
$$;

-- Everything new for this phone, in all its groups, in one call. have: [{"chat", "stay", "no", "gone", "rev"}, ...], the phone's own
-- numbers: they count, not what the server believes, so an older copy of the phone's store catches up by itself.
-- open false: chat is shut for this person. Delete marks still come (R4, F10), so somebody who left or was rejected doesn't keep
-- on showing what was deleted.
create or replace function public.chat_pull(phone uuid, have jsonb default '[]') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  may boolean;
  f public.chat_phones;
  mine jsonb;
  events jsonb;
  marks jsonb;
begin
  select * into f from public.chat_phones x where x.id = phone and x.person_id = me and x.out_at is null;
  if me is null or not found then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  if jsonb_typeof(have) is distinct from 'array' or jsonb_array_length(have) > 500 then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  if f.seen_at < now() - interval '90 days' then
    -- Its place was given up. It goes on from its own numbers, and the gap is shown (R6).
    return public._pt_err('phone_new', 'This phone was away for a long time.');
  end if;
  if f.seen_at < now() - interval '30 seconds' then update public.chat_phones set seen_at = now() where id = phone; end if;
  may := public.has_perm('chat.use');
  if may then
    perform public._chat_sweep();
    perform public._chat_ack(phone, me, have);
  end if;

  -- The groups first: a message that comes in after this line is then never skipped.
  select coalesce(jsonb_agg(g.j order by g.id), '[]'::jsonb) into mine from (
    select k.id, jsonb_build_object('id', k.id, 'stay', m.stay, 'state', case when m.left_at is not null then m.left_how when k.closed_at is not null then 'closed' else 'open' end,
        'last', case when m.left_at is null then k.last_no else m.left_no end, 'read', m.read_no,
        'from', case when h.stay = m.stay::text then greatest(least(h.no, k.last_no), m.from_no) else coalesce(g.got_no, m.from_no) end,
        'missing', m.left_at is null and case when h.stay = m.stay::text then greatest(least(h.no, k.last_no), m.from_no) else coalesce(g.got_no, m.from_no) end < k.dropped_no,
        'gone', case when h.gone is null then k.gone_no else h.gone end,
        'undo', case when m.left_how = 'left' and m.left_at > now() - interval '24 hours' and k.closed_at is null then public._chat_ms(m.left_at + interval '24 hours') end)
      || case when m.left_at is null and may and h.rev is distinct from k.rev then jsonb_build_object('info', public._chat_info(k, me)) else '{}'::jsonb end as j
    from public.chat_people m
    join public.chats k on k.id = m.chat_id
    left join public.chat_got g on g.phone_id = phone and g.chat_id = k.id
    left join lateral (select e ->> 'stay' as stay, (e ->> 'no')::bigint as no, (e ->> 'gone')::bigint as gone, (e ->> 'rev')::bigint as rev
                       from jsonb_array_elements(have) e
                       where e ->> 'chat' = k.id::text and e ->> 'no' ~ '^[0-9]{1,15}$' and e ->> 'gone' ~ '^[0-9]{1,15}$' and coalesce(e ->> 'rev', '0') ~ '^[0-9]{1,15}$' limit 1) h on true
    where m.person_id = me
  ) g;

  if may then
    select coalesce(jsonb_agg(e.j order by e.chat_id, e.no), '[]'::jsonb) into events from (
      select w.chat_id, w.no, jsonb_strip_nulls(jsonb_build_object('chat', w.chat_id, 'no', w.no, 'id', w.id, 'by', w.sender, 'kind', w.kind, 'body', w.body, 'salt', w.salt,
        're', w.reply_to, 'data', w.data, 'at', public._chat_ms(w.at), 'gone', case when w.body is null and w.kind <> 'system' then coalesce(x.gone_by, 'sender') end)) as j
      from jsonb_array_elements(mine) c
      join public.chat_waiting w on w.chat_id = (c ->> 'id')::uuid and w.no > (c ->> 'from')::bigint
      left join public.chat_facts x on x.id = w.id and w.body is null
      where c ->> 'state' in ('open', 'closed')
      order by w.chat_id, w.no limit 101) e;
  else
    events := '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(d.j order by d.chat_id, d.gone_no), '[]'::jsonb) into marks from (
    select x.chat_id, x.gone_no, jsonb_build_object('chat', x.chat_id, 'id', x.id, 'gone', x.gone_no, 'by', x.gone_by) as j
    from jsonb_array_elements(mine) c
    join public.chat_facts x on x.chat_id = (c ->> 'id')::uuid and x.gone_no > (c ->> 'gone')::bigint and x.no <= (c ->> 'last')::bigint
    order by x.chat_id, x.gone_no limit 501) d;

  return jsonb_build_object('ok', true, 'open', may, 'chats', mine,
    'events', case when jsonb_array_length(events) > 100 then events - 100 else events end,
    'gone', case when jsonb_array_length(marks) > 500 then marks - 500 else marks end,
    'more', jsonb_array_length(events) > 100 or jsonb_array_length(marks) > 500,
    'phones', public._chat_my_phones(me, phone), 'at', public._chat_ms(now()), 'care', case when may then public._chat_care(me) end);
end;
$$;

-- Only goes up, and never past what there is (R11). Shared by the person's own phones.
create or replace function public.chat_read(chat uuid, no bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  update public.chat_people m set read_no = least(chat_read.no, k.last_no) from public.chats k
  where k.id = m.chat_id and m.chat_id = chat and m.person_id = me and m.left_at is null and m.read_no < least(chat_read.no, k.last_no);
  return jsonb_build_object('ok', true);
end;
$$;

-- How far everybody has received and read, asked for when a chat is open. got null: no phone with chat yet.
create or replace function public.chat_seen(chat uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not exists (select 1 from public.chat_people m where m.chat_id = chat and m.person_id = me and m.left_at is null) then return public._chat_unknown(); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(jsonb_build_object('id', m.person_id, 'from', m.from_no, 'read', m.read_no,
      'got', (select max(g.got_no) from public.chat_got g join public.chat_phones f on f.id = g.phone_id where f.person_id = m.person_id and g.chat_id = m.chat_id))), '[]'::jsonb)
    from public.chat_people m where m.chat_id = chat and m.left_at is null and m.shut_at is null and m.person_id <> me));
end;
$$;

-- "For everyone", by the person who wrote it, up to 12 months. The words go from the box at once, the mark tells every phone (F5, R4, R5).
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
create or replace function public.chat_delete(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = chat_delete.id) for update;
  select * into x from public.chat_facts f where f.id = chat_delete.id;
  if not found or x.sender is distinct from me or x.kind = 'system' then return public._pt_err('not_found', 'This message can''t be deleted for everyone any more.'); end if;
  if x.gone_no is not null then return jsonb_build_object('ok', true); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many at once. Please wait a minute.'); end if;
  perform public._chat_gone(x.id, 'sender');
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Groups, for staff
-- ---------------------------------------------------------------------------
create or replace function public._chat_clean_name(t text) returns text
language sql immutable set search_path = '' as $$
  select nullif(trim(regexp_replace(regexp_replace(t, '[[:cntrl:]]|[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]', '', 'g'), '\s+', ' ', 'g')), '');
$$;

-- People to choose from: approved members, 50 at a time. words: part of a name, or the Card ID. element: all of one element.
create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.open_groups')) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

-- Adds people to a group whose row is locked. skip_left: when a whole element is added, whoever left this group before stays out.
create or replace function public._chat_add(p_chat uuid, people uuid[], skip_left boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  names text[] := '{}';
  p record;
  room integer := 50 - (select count(*) from public.chat_people where chat_id = p_chat and left_at is null);
begin
  for p in
    select x.id, public._chat_name(x) as shown from public.profiles x
    left join public.chat_people m on m.chat_id = p_chat and m.person_id = x.id
    where x.id = any (people) and x.status = 'approved' and (m.person_id is null or (m.left_at is not null and not skip_left))
    order by x.registered_at limit 51
  loop
    if cardinality(names) >= room then return public._pt_err('full', 'A group has 50 people at most.'); end if;
    perform public._chat_join(p_chat, p.id);
    names := names || p.shown;
  end loop;
  return jsonb_build_object('ok', true, 'names', to_jsonb(names));
end;
$$;

create or replace function public._chat_names(names jsonb) returns text
language sql immutable set search_path = '' as $$
  select case jsonb_array_length(names) when 1 then names ->> 0 when 2 then (names ->> 0) || ' and ' || (names ->> 1)
    else (names ->> 0) || ', ' || (names ->> 1) || ' and ' || (jsonb_array_length(names) - 2) || ' more' end;
$$;

create or replace function public.chat_open(chat uuid, name text, colour integer, who text, people uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  title text := public._chat_clean_name(name);
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  r jsonb;
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.open_groups')) then return public._chat_no('You can''t open groups right now.'); end if;
  if exists (select 1 from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = me where k.id = chat) then
    return jsonb_build_object('ok', true, 'id', chat);                         -- the answer to the first try was lost
  end if;
  if chat is null or title is null or char_length(title) not between 2 and 40 then return public._pt_err('not_valid', 'Give the group a name (2 to 40 characters).'); end if;
  if coalesce(colour, -1) not between 0 and 4 or coalesce(who, '') not in ('all', 'staff') then return public._pt_err('not_valid', 'Choose a colour and who may write.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  begin
    insert into public.chats (id, name, colour, who, owner_id) values (chat, title, colour, who, me);
    perform public._chat_join(chat, me);
    perform public._chat_line(chat, shown || ' opened this group', jsonb_build_object('what', 'opened'), 'opened');
    r := public._chat_add(chat, array_remove(coalesce(people, '{}'), me), false);
    if not (r ->> 'ok')::boolean then raise exception using errcode = 'AC001'; end if;
    if jsonb_array_length(r -> 'names') > 0 then
      perform public._chat_line(chat, shown || ' added ' || public._chat_names(r -> 'names'), jsonb_build_object('what', 'added'), 'added', (select string_agg(v, ', ') from jsonb_array_elements_text(r -> 'names') v));
    end if;
  exception when sqlstate 'AC001' then return r;                                -- too many people: nothing of the group stays
    when unique_violation then return public._chat_unknown();
  end;
  return jsonb_build_object('ok', true, 'id', chat);
end;
$$;

create or replace function public.chat_edit(chat uuid, name text, colour integer, who text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  title text := public._chat_clean_name(name);
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  c public.chats;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  if title is null or char_length(title) not between 2 and 40 then return public._pt_err('not_valid', 'Give the group a name (2 to 40 characters).'); end if;
  if coalesce(colour, -1) not between 0 and 4 or coalesce(who, '') not in ('all', 'staff') then return public._pt_err('not_valid', 'Choose a colour and who may write.'); end if;
  select * into c from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if c.closed_at is not null then return public._pt_err('closed', 'This group is closed.'); end if;
  if c.name <> title and public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  update public.chats k set name = title, colour = chat_edit.colour, who = chat_edit.who, rev = rev + 1 where k.id = chat;
  if c.name <> title then perform public._chat_line(chat, shown || ' named this group "' || title || '"', jsonb_build_object('what', 'named'), 'named', title); end if;
  if c.who <> chat_edit.who then
    perform public._chat_line(chat, case chat_edit.who when 'staff' then 'Only staff can write now' else 'Everyone can write now' end, jsonb_build_object('what', 'who'), 'who may write: ' || chat_edit.who);
  end if;
  if c.name = title and c.who = chat_edit.who then perform public._chat_signal(chat, 0); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- people by hand, or everybody of one element once (F1).
create or replace function public.chat_add(chat uuid, people uuid[], element text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  r jsonb;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null for update;
  if not found then return public._pt_err('closed', 'This group is closed.'); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if element is not null then
    people := array(select p.id from public.profiles p where p.status = 'approved' and p.membership_type::text = element and not p.is_super_admin
      and not exists (select 1 from public.chat_people m where m.chat_id = chat_add.chat and m.person_id = p.id));
  end if;
  begin
    r := public._chat_add(chat, coalesce(people, '{}'), element is not null);
    if not (r ->> 'ok')::boolean then raise exception using errcode = 'AC001'; end if;
  exception when sqlstate 'AC001' then return r;
  end;
  if jsonb_array_length(r -> 'names') > 0 then
    update public.chats k set rev = rev + 1 where k.id = chat;
    perform public._chat_line(chat, shown || ' added ' || public._chat_names(r -> 'names'), jsonb_build_object('what', 'added'), 'added', (select string_agg(v, ', ') from jsonb_array_elements_text(r -> 'names') v));
  end if;
  return jsonb_build_object('ok', true, 'added', jsonb_array_length(r -> 'names'));
end;
$$;

-- Out of a group: by staff, or by the person themselves (F8). What their phones have stays there; nothing more arrives.
create or replace function public._chat_out(p_chat uuid, person uuid, how text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  shown text := (select public._chat_name(p) from public.profiles p where p.id = person);
  by_name text := (select public._chat_name(p) from public.profiles p where p.id = (select auth.uid()));
begin
  update public.chat_people m set left_at = now(), left_how = how, left_no = k.last_no from public.chats k
  where k.id = m.chat_id and m.chat_id = p_chat and m.person_id = person and m.left_at is null;
  if not found then return; end if;
  update public.chats set rev = rev + 1 where id = p_chat;
  perform public._chat_line(p_chat, case how when 'left' then shown || ' left' else by_name || ' removed ' || shown end, jsonb_build_object('what', how, 'who', person), how, shown);
  if (select owner_id from public.chats where id = p_chat) = person then perform public._chat_next_owner(p_chat); end if;
  perform public._chat_signal(p_chat, 0, person);                              -- their app closes the group at once
end;
$$;
create or replace function public.chat_remove(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  if person = me then return public._pt_err('self', 'Use Leave group for yourself.'); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  perform public._chat_out(chat, person, 'removed');
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_leave(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  if not found then return public._chat_unknown(); end if;
  perform public._chat_out(chat, me, 'left');
  return jsonb_build_object('ok', true);
end;
$$;
-- Within 24 hours: back in as if nothing happened. Whoever left does it themselves, whoever was removed is put back by staff.
create or replace function public.chat_undo(chat uuid, person uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  target uuid := coalesce(person, me);
  shown text;
begin
  if me is null or not public.has_perm('chat.use') or (target <> me and not coalesce(public._chat_runs(chat, me), false)) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = target) for update;
  if not found then return public._chat_unknown(); end if;
  if (select count(*) from public.chat_people m where m.chat_id = chat and m.left_at is null) >= 50 then return public._pt_err('full', 'A group has 50 people at most.'); end if;
  update public.chat_people m set left_at = null, left_how = null, left_no = null
  where m.chat_id = chat and m.person_id = target and m.left_at > now() - interval '24 hours' and m.left_how = case when target = me then 'left' else 'removed' end;
  if not found then return public._pt_err('too_late', 'This can''t be undone any more.'); end if;
  select public._chat_name(p) into shown from public.profiles p where p.id = target;
  update public.chats k set rev = rev + 1 where k.id = chat;
  perform public._chat_line(chat, shown || ' is back', jsonb_build_object('what', 'back', 'who', target), 'back', shown);
  return jsonb_build_object('ok', true);
end;
$$;
-- The owner gives the group to another staff member in it.
create or replace function public.chat_hand_over(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text;
begin
  if not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat and k.closed_at is null for update;
  if not found then return public._pt_err('closed', 'This group is closed.'); end if;
  if not public._chat_may(person, 'chat.open_groups') or not exists (select 1 from public.chat_people m where m.chat_id = chat and m.person_id = person and m.left_at is null) then
    return public._pt_err('not_valid', 'Choose a staff member who is in this group.');
  end if;
  update public.chats k set owner_id = person, rev = rev + 1 where k.id = chat and k.owner_id is distinct from person;
  if found then
    select public._chat_name(p) into shown from public.profiles p where p.id = person;
    perform public._chat_line(chat, shown || ' runs this group now', jsonb_build_object('what', 'owner', 'who', person), 'owner', shown);
  end if;
  return jsonb_build_object('ok', true);
end;
$$;
-- Closed: nobody writes, and it can be opened again for 30 days (F12).
create or replace function public.chat_close(chat uuid, shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
begin
  if shut is null or not coalesce(public._chat_runs(chat, me), false) then return public._chat_unknown(); end if;
  perform 1 from public.chats k where k.id = chat for update;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  update public.chats k set closed_at = case when shut then now() end, rev = rev + 1 where k.id = chat and (k.closed_at is null) = shut;
  if found then
    perform public._chat_line(chat, shown || case when shut then ' closed this group' else ' opened this group again' end, jsonb_build_object('what', case when shut then 'closed' else 'reopened' end), case when shut then 'closed' else 'reopened' end);
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. What happens to members elsewhere counts in chat too
-- ---------------------------------------------------------------------------
create or replace function public._chat_person_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  if old.status = 'approved' and new.status <> 'approved' then
    update public.chat_people set shut_at = now() where person_id = new.id and left_at is null;
  elsif old.status <> 'approved' and new.status = 'approved' then
    update public.chat_people set shut_at = null where person_id = new.id;
  end if;
  for c in select k.id, k.owner_id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = new.id and m.left_at is null order by k.id for update of k loop
    update public.chats set rev = rev + 1 where id = c.id;
    if c.owner_id = new.id and not public._is_staff_account(new.id) then perform public._chat_next_owner(c.id); end if;
    perform public._chat_signal(c.id, 0);
  end loop;
  return null;
end;
$$;
drop trigger if exists chat_person_changed on public.profiles;
create trigger chat_person_changed after update on public.profiles for each row
  when ((old.name, old.display_name, old.status, old.is_admin, old.is_super_admin, old.membership_type, old.member_no)
     is distinct from (new.name, new.display_name, new.status, new.is_admin, new.is_super_admin, new.membership_type, new.member_no))
  execute function public._chat_person_changed();

-- An account is deleted: phones show "Former member" for them from then on (F11). Their words still waiting go with them.
create or replace function public._chat_person_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  for c in select k.id, k.owner_id from public.chats k join public.chat_people m on m.chat_id = k.id and m.person_id = old.id order by k.id for update of k loop
    perform public._chat_put(c.id, gen_random_uuid(), null, 'system', null, null, null, jsonb_build_object('what', 'former', 'who', old.id));
    update public.chats set rev = rev + 1 where id = c.id;
    if c.owner_id = old.id then perform public._chat_next_owner(c.id); end if;
  end loop;
  return old;
end;
$$;
drop trigger if exists chat_person_gone on public.profiles;
create trigger chat_person_gone before delete on public.profiles for each row execute function public._chat_person_gone();

-- ---------------------------------------------------------------------------
-- 8. Who may call what, and who may listen
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like '\_chat\_%' or p.proname like 'chat\_%') loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    if f ~ '(^|\.)_chat_' then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
  foreach f in array array['chat_phone_add(uuid, text)', 'chat_phone_out(uuid)', 'chat_push(uuid, uuid, text, text, uuid)', 'chat_ack(uuid, jsonb)', 'chat_pull(uuid, jsonb)',
    'chat_read(uuid, bigint)', 'chat_seen(uuid)', 'chat_delete(uuid)', 'chat_people_find(text, text, text)', 'chat_open(uuid, text, integer, text, uuid[])',
    'chat_edit(uuid, text, integer, text)', 'chat_add(uuid, uuid[], text)', 'chat_remove(uuid, uuid)', 'chat_leave(uuid)', 'chat_undo(uuid, uuid)',
    'chat_hand_over(uuid, uuid)', 'chat_close(uuid, boolean)'] loop
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- Each person hears only their own channel, and nobody may send on any.
  if to_regclass('realtime.messages') is not null then
    execute 'drop policy if exists "chat: only my own inbox" on realtime.messages';
    execute $p$create policy "chat: only my own inbox" on realtime.messages for select to authenticated
      using (realtime.messages.extension = 'broadcast' and (select realtime.topic()) = 'inbox:' || (select auth.uid()))$p$;
  end if;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'members may hold the permission' as what,
  case when public._perm_lock('member', 'chat.use') is null and public._perm_lock('member', 'chat.open_groups') is false then 'OK' else 'RUN 019 AGAIN' end as result
union all select 'nobody reads the words directly', case when not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname ~ '^chat(s$|_)'
    and (has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select') or not c.relrowsecurity)) then 'OK' else 'RUN 023 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 023 AGAIN' end
union all select 'everyone hears only their own channel', case when exists (select 1 from pg_policies where schemaname = 'realtime' and tablename = 'messages' and policyname = 'chat: only my own inbox')
    then 'OK' else 'STOP: TELL THE DEVELOPER' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat';

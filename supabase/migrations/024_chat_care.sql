-- =====================================================================
-- AnchorClub — care and control for chat (stage 15)
-- (run once in Supabase -> SQL Editor, AFTER 023). Safe to re-run: reports, stops, blocks,
-- the chat rules and the contact somebody wrote are kept.
--
-- docs/chat.md is the plan (F5, F6, F11, F12), docs/chat-care.md says what is built and why.
--
-- * chat_reports  what a member reported: the message and up to 5 before and after it, sent by the
--                 REPORTER'S phone, because the server has no words (D13). Each one is checked against the
--                 fingerprint the server kept. The words go 90 days after the report is closed.
-- * chat_stops    who can't write in chat, until when, and why.
-- * chat_blocks   whose messages somebody doesn't want to see. Their phone hides them.
-- * chat_agreed   who said yes to which version of the chat rules.
-- * chat_settings gets: the pause for everybody, the chat rules with their own switch, the contact.
-- * Who may handle a report depends on whom it is about, as they were then AND as they are now: a member -> all staff
--   with the permission, an admin -> Super Admins, a Super Admin -> the Developer, the Developer -> Super Admins.
-- * Every look at a report, every removal, stop and pause is in chat_log.
--
-- RUN 024 AGAIN after the undo of 024. Running 023 again changes nothing here.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.chat_reports (
  id          uuid primary key,                           -- made by the phone, so a repeat is one report
  at          timestamptz not null default now(),
  by_id       uuid references public.profiles (id) on delete set null,
  chat_id     uuid not null,
  chat        text not null,                              -- its name then
  message_id  uuid not null,
  sender      uuid,
  rank        smallint not null,                          -- what the sender was then: 0 member, 1 admin, 2 Super Admin, 3 Developer
  shown       text, registered text, card bigint,         -- the sender's names then
  reason      text not null check (reason in ('rude', 'spam', 'unsuitable', 'other')),
  note        text,
  items       jsonb,                                      -- the words; null 90 days after closing
  closed_at   timestamptz, closed_by uuid, closed_name text,
  outcome     text
);
create index if not exists chat_reports_at on public.chat_reports (at);
create index if not exists chat_reports_by on public.chat_reports (by_id);
create index if not exists chat_reports_message on public.chat_reports (message_id);

create table if not exists public.chat_stops (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  until     timestamptz,                                  -- null: until somebody lifts it
  reason    text not null,
  by_id     uuid, by_name text,
  at        timestamptz not null default now()
);
create table if not exists public.chat_blocks (
  person_id uuid not null references public.profiles (id) on delete cascade,
  blocked   uuid not null references public.profiles (id) on delete cascade,
  at        timestamptz not null default now(),
  primary key (person_id, blocked)
);
create index if not exists chat_blocks_blocked on public.chat_blocks (blocked);
create table if not exists public.chat_agreed (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  rev       integer not null,
  at        timestamptz not null default now()
);

alter table public.chat_log      add column if not exists about       smallint;
alter table public.chat_settings add column if not exists paused_at   timestamptz;
alter table public.chat_settings add column if not exists paused_name text;
alter table public.chat_settings add column if not exists rules_on    boolean not null default true;
alter table public.chat_settings add column if not exists rules_rev   integer not null default 1;
alter table public.chat_settings add column if not exists contact     text;
alter table public.chat_settings add column if not exists rules       text not null default
'1. Be kind. No insults, threats or hate.
2. No spam, scams or chain messages.
3. Share only what is yours to share. Nothing private about somebody else.
4. Never give anybody your password or points PIN. The club never asks for them.
5. Anybody can report a message. The club then sees it with a few messages around it, and may remove it or stop somebody from writing.';

do $$
declare t text;
begin
  foreach t in array array['chat_reports', 'chat_stops', 'chat_blocks', 'chat_agreed'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Two more permissions
-- ---------------------------------------------------------------------------
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.moderate', 'chat', 'Handle chat reports, remove messages and stop somebody from writing', 480, true, true, false),
  ('chat.settings', 'chat', 'Change the chat rules and the contact, and pause all chat',          485, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin, default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('chat.moderate', 'chat.settings')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Helpers
-- ---------------------------------------------------------------------------
-- 0 member, 1 admin, 2 Super Admin, 3 Developer, by their account. Null: no such account.
create or replace function public._chat_rank(person uuid) returns smallint
language sql stable security definer set search_path = '' as $$
  select (case when not p.is_admin then 0 when p.is_developer and p.is_super_admin then 3 when p.is_super_admin then 2 else 1 end)::smallint
  from public.profiles p where p.id = person;
$$;

-- May this person, as they are logged in now, judge what somebody of that rank did? Never about themselves.
create or replace function public._chat_judges(me uuid, about uuid, about_rank integer) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and about is distinct from me and public.has_perm('chat.moderate') and case coalesce(about_rank, 0)
    when 0 then coalesce(public.my_role(), 'member') <> 'member'
    when 2 then public.my_role() = 'developer'
    else public.my_role() in ('super_admin', 'developer') end;            -- an admin, or the Developer
$$;
create or replace function public._chat_sees(r public.chat_reports, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public._chat_judges(me, r.sender, r.rank) and public._chat_judges(me, r.sender, coalesce(public._chat_rank(r.sender), 0));
$$;

-- p_about: the rank of the person it is about, so that nobody reads in the log that they were reported.
create or replace function public._chat_note(what text, person text, note text, p_about integer default null, p_chat uuid default null, p_chat_name text default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.chat_log (by_id, by_name, chat_id, chat, what, person, note, about)
  select (select auth.uid()), (select name from public.profiles where id = (select auth.uid())), p_chat, coalesce(p_chat_name, (select name from public.chats where id = p_chat)), what, person, note, p_about;
$$;

-- Everybody's phone looks at once, for a pause or new rules.
create or replace function public._chat_ring_all() returns void
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  for c in select id from public.chats where closed_at is null loop perform public._chat_signal(c.id, 0); end loop;
end;
$$;

-- "3 January 2027", in the club's time.
create or replace function public._chat_day(t timestamptz) returns text
language sql stable set search_path = '' as $$ select to_char(t at time zone 'Asia/Singapore', 'FMDD FMMonth YYYY'); $$;

-- The three places step 023 left open for this step.
-- Why this person can't write anywhere in chat right now, or null.
create or replace function public._chat_halt(me uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  s public.chat_settings;
  x public.chat_stops;
begin
  select * into s from public.chat_settings where id;
  if s.paused_at is not null then return public._pt_err('paused', 'Chat is paused by the club.'); end if;
  select * into x from public.chat_stops where person_id = me and (until is null or until > now());
  if found then
    return public._pt_err('stopped', case when x.until is null then 'The club stopped you from writing in chat.'
      else 'The club stopped you from writing in chat until ' || public._chat_day(x.until) || '.' end);
  end if;
  if s.rules_on and not exists (select 1 from public.chat_agreed where person_id = me and rev >= s.rules_rev) then
    return public._pt_err('rules', 'Read the chat rules before you write.');
  end if;
  return null;
end;
$$;

-- What a phone also learns with every pull.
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

-- ---------------------------------------------------------------------------
-- 4. For every member: report, block, the rules
-- ---------------------------------------------------------------------------
-- items: [{"id", "body", "salt"}, ...] from the reporter's phone. Who wrote each one, and when, is what the server knows, not what
-- the phone says. match: the words are the ones that were sent. false: they aren't. null: can't be confirmed.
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

-- Hides somebody's messages on my phones. They aren't told. Staff can't be blocked: their messages are the club's.
create or replace function public.chat_block(person uuid, hide boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if hide then
    if person = me or public._chat_rank(person) is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
    -- The same answer for everybody I share no group with, so nobody can find out who exists.
    if not exists (select 1 from public.chat_people a join public.chat_people b on b.chat_id = a.chat_id where a.person_id = me and b.person_id = chat_block.person) then return public._pt_err('not_valid', 'Choose a member.'); end if;
    if public._is_staff_account(person) then return public._pt_err('not_valid', 'Staff can''t be blocked. You can report a message, or leave the group.'); end if;
    insert into public.chat_blocks (person_id, blocked) values (me, person) on conflict do nothing;
  else
    delete from public.chat_blocks b where b.person_id = me and b.blocked = person;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.chat_agree(rev integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if chat_agree.rev is distinct from (select s.rules_rev from public.chat_settings s where s.id) then
    return public._pt_err('changed', 'The rules have just changed. Please read them again.');
  end if;
  insert into public.chat_agreed (person_id, rev) values (me, chat_agree.rev) on conflict (person_id) do update set rev = excluded.rev, at = now() where chat_agreed.rev < excluded.rev;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. For staff: reports, removing, stopping
-- ---------------------------------------------------------------------------
-- The number for the menu.
create or replace function public.chat_care_me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true, 'reports', case when public.has_perm('chat.moderate') then
    (select count(*) from public.chat_reports r where r.closed_at is null and public._chat_sees(r, public._chat_me())) else 0 end);
$$;

create or replace function public.chat_reports_list(closed boolean default false, before timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  return jsonb_build_object('ok', true, 'reports', (select coalesce(jsonb_agg(q.j order by q.k), '[]'::jsonb) from (
    select jsonb_build_object('id', r.id, 'at', public._chat_ms(r.at), 'chat', r.chat, 'reason', r.reason, 'shown', r.shown, 'registered', r.registered, 'card', r.card,
        'late', r.closed_at is null and r.at < now() - interval '14 days', 'closed', public._chat_ms(r.closed_at), 'closed_by', r.closed_name, 'outcome', r.outcome,
        'cursor', coalesce(r.closed_at, r.at),
        'same', (select count(*) - 1 from public.chat_reports o where o.message_id = r.message_id)) as j,
      row_number() over (order by case when closed then r.closed_at end desc, r.at) as k                       -- open ones: the oldest first
    from public.chat_reports r
    where (r.closed_at is not null) = closed and public._chat_sees(r, me) and (before is null or case when closed then r.closed_at < before else r.at > before end)
    order by k limit 50) q));
end;
$$;

-- One report with its words. Each look is in the log, with who looked.
create or replace function public.chat_report_open(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see reports.'); end if;
  select * into r from public.chat_reports x where x.id = chat_report_open.id;
  -- The same answer for a report that isn't there and one about somebody above: an admin learns nothing about it.
  if not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  perform public._chat_note('report opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true, 'id', r.id, 'at', public._chat_ms(r.at), 'chat', r.chat, 'reason', r.reason, 'note', r.note, 'message', r.message_id,
    'shown', r.shown, 'registered', r.registered, 'card', r.card, 'person', case when public._chat_rank(r.sender) is not null then r.sender end,
    'closed', public._chat_ms(r.closed_at), 'closed_by', r.closed_name, 'outcome', r.outcome,
    'gone', exists (select 1 from public.chat_facts f where f.id = r.message_id and f.gone_no is not null),
    'stopped', (select jsonb_build_object('until', public._chat_ms(s.until), 'reason', s.reason) from public.chat_stops s where s.person_id = r.sender and (s.until is null or s.until > now())),
    'may_name', public.my_role() in ('super_admin', 'developer') and r.by_id is not null,
    'items', (select jsonb_agg(i.e || jsonb_build_object('shown', coalesce(public._chat_name(p), 'Former member'), 'registered', p.name) order by i.n)
              from jsonb_array_elements(r.items) with ordinality i(e, n) left join public.profiles p on p.id = (i.e ->> 'by')::uuid));
end;
$$;

-- Who reported: only a Super Admin or the Developer, and it is in the log.
create or replace function public.chat_report_name(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
begin
  select * into r from public.chat_reports x where x.id = chat_report_name.id;
  if me is null or not found or not public._chat_sees(r, me) or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._pt_err('not_allowed', 'Only a Super Admin can see who reported.'); end if;
  if r.by_id is null then return public._pt_err('not_found', 'This person''s account is gone.'); end if;
  perform public._chat_note('who reported was opened', r.registered, null, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return (select jsonb_build_object('ok', true, 'name', p.name, 'card', p.member_no) from public.profiles p where p.id = r.by_id);
end;
$$;

create or replace function public.chat_report_close(id uuid, outcome text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  r public.chat_reports;
  words text := left(public._chat_clean_name(outcome), 200);
begin
  select * into r from public.chat_reports x where x.id = chat_report_close.id for update;
  if me is null or not found or not public._chat_sees(r, me) then return public._pt_err('not_found', 'This report isn''t there any more.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Write in a few words what was done.'); end if;
  if r.closed_at is not null then return jsonb_build_object('ok', true); end if;
  update public.chat_reports x set closed_at = now(), closed_by = me, closed_name = (select p.name from public.profiles p where p.id = me), outcome = words where x.id = r.id;
  perform public._chat_note('report closed', r.registered, words, greatest(r.rank, public._chat_rank(r.sender)), r.chat_id, r.chat);
  return jsonb_build_object('ok', true);
end;
$$;

-- Removes one message from the group on every phone. Staff can do it in a group they are in, or when it was reported to them.
create or replace function public.chat_message_remove(id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  x public.chat_facts;
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t remove messages.'); end if;
  perform 1 from public.chats k where k.id = (select f.chat_id from public.chat_facts f where f.id = chat_message_remove.id) for update;
  select * into x from public.chat_facts f where f.id = chat_message_remove.id and f.kind <> 'system';
  if not found or not (exists (select 1 from public.chat_people m where m.chat_id = x.chat_id and m.person_id = me and m.left_at is null)
      or exists (select 1 from public.chat_reports r where r.message_id = x.id and public._chat_sees(r, me))) then
    return public._pt_err('not_found', 'This message can''t be removed any more.');
  end if;
  if not public._chat_judges(me, x.sender, coalesce(public._chat_rank(x.sender), 0)) then return public._pt_err('not_allowed', 'You can''t remove a message of this person. Ask a Super Admin.'); end if;
  if x.gone_no is not null then return jsonb_build_object('ok', true); end if;
  perform public._chat_gone(x.id, 'staff');
  perform public._chat_note('message removed', (select p.name from public.profiles p where p.id = x.sender), null, public._chat_rank(x.sender), x.chat_id);
  return jsonb_build_object('ok', true);
end;
$$;

-- They can read, and write nowhere. days null: until somebody lifts it.
create or replace function public.chat_stop(person uuid, days integer, reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  words text := left(public._chat_clean_name(reason), 200);
  end_at timestamptz := case when days is not null then now() + make_interval(days => least(greatest(days, 1), 365)) end;
  who text := (select p.name from public.profiles p where p.id = person);
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t stop anybody.'); end if;
  if who is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
  if public._chat_rank(person) = 3 or not public._chat_judges(me, person, public._chat_rank(person)) then return public._pt_err('not_allowed', 'You can''t stop this person. Ask a Super Admin.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  insert into public.chat_stops (person_id, until, reason, by_id, by_name) values (person, end_at, words, me, (select p.name from public.profiles p where p.id = me))
  on conflict (person_id) do update set until = excluded.until, reason = excluded.reason, by_id = excluded.by_id, by_name = excluded.by_name, at = now();
  perform public._chat_note('stopped ' || case when end_at is null then 'until it is lifted' else 'until ' || public._chat_day(end_at) end, who, words, public._chat_rank(person));
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_unstop(person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t do this.'); end if;
  if not public._chat_judges(me, person, coalesce(public._chat_rank(person), 0)) then return public._pt_err('not_allowed', 'You can''t do this for this person. Ask a Super Admin.'); end if;
  delete from public.chat_stops s where s.person_id = person;
  if found then perform public._chat_note('may write again', (select p.name from public.profiles p where p.id = person), null, public._chat_rank(person)); end if;
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.chat_stops_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.moderate') then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'stops', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'shown', public._chat_name(p), 'card', p.member_no,
      'until', public._chat_ms(s.until), 'reason', s.reason, 'by', s.by_name, 'at', public._chat_ms(s.at), 'mine', public._chat_judges(me, p.id, public._chat_rank(p.id))) order by s.at desc), '[]'::jsonb)
    from public.chat_stops s join public.profiles p on p.id = s.person_id where s.until is null or s.until > now()));
end;
$$;

-- Everything this person wrote, in every group, on every phone (F11). For a serious case, or when somebody asks to be erased.
-- Reaches back 12 months: the server knows no older messages.
create or replace function public.chat_wipe(person uuid, reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  words text := left(public._chat_clean_name(reason), 200);
  who text := (select p.name from public.profiles p where p.id = person);
  c record; n bigint; total bigint := 0;
begin
  if me is null or not public.has_perm('chat.moderate') or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._chat_no('Only a Super Admin can do this.'); end if;
  if who is null then return public._pt_err('not_valid', 'Choose a member.'); end if;
  if public._chat_rank(person) > 0 and not public._chat_judges(me, person, public._chat_rank(person)) then return public._pt_err('not_allowed', 'You can''t do this for this person.'); end if;
  if char_length(coalesce(words, '')) < 3 then return public._pt_err('not_valid', 'Give a reason (at least 3 characters). Only staff see it.'); end if;
  for c in select k.id from public.chats k where exists (select 1 from public.chat_facts f where f.chat_id = k.id and f.sender = person and f.kind <> 'system' and f.gone_no is null) order by k.id for update of k loop
    with m as (select f.id, row_number() over (order by f.no) as rn from public.chat_facts f where f.chat_id = c.id and f.sender = person and f.kind <> 'system' and f.gone_no is null)
    update public.chat_facts f set gone_no = k.gone_no + m.rn, gone_by = 'staff' from m, public.chats k where f.id = m.id and k.id = c.id;
    get diagnostics n = row_count;
    update public.chats k set gone_no = k.gone_no + n where k.id = c.id;
    update public.chat_waiting w set body = null, salt = null, reply_to = null, data = null where w.chat_id = c.id and w.sender = person and w.kind <> 'system';
    perform public._chat_signal(c.id, 0);
    total := total + n;
  end loop;
  perform public._chat_note('all messages removed (' || total || ')', who, words, public._chat_rank(person));
  return jsonb_build_object('ok', true, 'removed', total);
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. For staff: groups, settings, the log
-- ---------------------------------------------------------------------------
-- Every group, without a word of what is written in it (D2): staff see that a group exists and who runs it.
create or replace function public.chat_groups_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not (public.has_perm('chat.moderate') or public.has_perm('chat.open_groups')) then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'may_close', public.has_perm('chat.settings'), 'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'who', k.who,
      'opened', public._chat_ms(k.opened_at), 'closed', public._chat_ms(k.closed_at), 'last', (select public._chat_ms(max(f.at)) from public.chat_facts f where f.chat_id = k.id and f.kind <> 'system'),
      'owner', (select p.name from public.profiles p where p.id = k.owner_id),
      'people', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = k.id and m.left_at is null)) order by k.closed_at nulls first, k.name), '[]'::jsonb)
    from public.chats k));
end;
$$;

-- Closes a group from outside, for when nobody who runs it is around.
create or replace function public.chat_shut(chat uuid, shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t do this.'); end if;
  if chat_shut.shut is null then return public._chat_unknown(); end if;
  update public.chats k set closed_at = case when chat_shut.shut then now() end, rev = rev + 1 where k.id = chat_shut.chat and (k.closed_at is null) = chat_shut.shut;
  if found then
    perform public._chat_line(chat_shut.chat, case when chat_shut.shut then 'The club closed this group' else 'The club opened this group again' end,
      jsonb_build_object('what', case when chat_shut.shut then 'closed' else 'reopened' end), case when chat_shut.shut then 'closed' else 'reopened' end);
  elsif not exists (select 1 from public.chats k where k.id = chat_shut.chat) then return public._chat_unknown();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.chat_settings_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'paused', public._chat_ms(s.paused_at), 'paused_by', s.paused_name, 'rules_on', s.rules_on, 'rules', s.rules, 'rev', s.rules_rev, 'contact', s.contact)
    from public.chat_settings s where s.id);
end;
$$;

-- again: everybody has to say yes once more, for a change that matters. A small correction doesn't ask.
create or replace function public.chat_settings_set(rules_on boolean, rules text, contact text, again boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t text := trim(regexp_replace(coalesce(rules, ''), '[\u0001-\u0008\u000b\u000c\u000d-\u001f\u007f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]', '', 'g'));
  c text := left(public._chat_clean_name(contact), 200);
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  if chat_settings_set.rules_on is null or char_length(t) not between 10 and 4000 then return public._pt_err('not_valid', 'Write the rules (10 to 4,000 characters).'); end if;
  update public.chat_settings s set rules_on = chat_settings_set.rules_on, rules = t, contact = nullif(c, ''), rules_rev = s.rules_rev + case when again then 1 else 0 end where s.id;
  perform public._chat_note('settings changed', null, 'rules ' || case when chat_settings_set.rules_on then 'on' else 'off' end || case when again then ', everybody is asked again' else '' end);
  perform public._chat_ring_all();
  return jsonb_build_object('ok', true);
end;
$$;

-- Nobody can write until it is turned off. Everybody can still read, and messages that were sent before still arrive (F12).
create or replace function public.chat_pause(shut boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t do this.'); end if;
  if shut is null then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  update public.chat_settings s set paused_at = case when shut then now() end, paused_name = case when shut then (select p.name from public.profiles p where p.id = (select auth.uid())) end
  where s.id and (s.paused_at is null) = shut;
  if found then
    perform public._chat_note(case when shut then 'all chat paused' else 'chat on again' end, null, null);
    perform public._chat_ring_all();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- What staff did. Only for those above: it also shows who looked at reports. What is about a Super Admin only the Developer sees, and the
-- other way round.
create or replace function public.chat_log_list(before bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare hide smallint := case public.my_role() when 'developer' then 3 else 2 end;
begin
  if public._chat_me() is null or coalesce(public.my_role() not in ('super_admin', 'developer'), true) then return public._chat_no('Only a Super Admin can see the log.'); end if;
  return jsonb_build_object('ok', true, 'log', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'at', public._chat_ms(q.at), 'by', q.by_name, 'chat', q.chat, 'what', q.what, 'person', q.person, 'note', q.note) order by q.id desc), '[]'::jsonb)
    from (select * from public.chat_log l where (before is null or l.id < before) and l.about is distinct from hide order by l.id desc limit 100) q));
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Who may call what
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
select 'chat knows the pause and the stops' as what, case when (select prosrc from pg_proc where oid = 'public._chat_halt(uuid)'::regprocedure) like '%chat_stops%'
    and (select prosrc from pg_proc where oid = 'public._chat_why_not(uuid, uuid)'::regprocedure) like '%_chat_halt%' then 'OK' else 'RUN 023, THEN 024 AGAIN' end as result
union all select 'members never handle reports', case when public._perm_lock('member', 'chat.moderate') is false and public._perm_lock('member', 'chat.settings') is false then 'OK' else 'RUN 019 AGAIN' end
union all select 'nobody reads reports directly', case when not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname ~ '^chat(s$|_)'
    and (has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select') or not c.relrowsecurity)) then 'OK' else 'RUN 024 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 024 AGAIN' end
union all select 'the chat rules', case when rules_on then 'OK, on' else 'OK, off' end from public.chat_settings;

-- TRIAL ONLY, never on a real project: the least that is needed to measure passing on (docs/chat.md, section 7).
-- Runs on a throwaway local Postgres after supabase/tests/supabase_stub.sql and supabase/schema.sql. Not a real database step.
create schema realtime;                                        -- stand-in for Supabase's live signals
create table realtime.messages(id uuid default gen_random_uuid(), inserted_at timestamp default now(), payload jsonb, event text,
  topic text, private boolean, extension text default 'broadcast', primary key(id, inserted_at));
create function realtime.send(p jsonb, e text, t text, pr boolean default true) returns void language sql as
  $$ insert into realtime.messages(payload, event, topic, private) values(p, e, t, pr) $$;

alter table public.permission_keys drop constraint permission_keys_grp_check;
insert into public.permission_keys(key, grp, label, sort, default_super_admin, default_admin, default_member)
  values('chat.use', 'chat', 'Use chat', 600, true, true, true);
insert into public.role_permissions(role, perm, granted) select r, 'chat.use', true from unnest(array['super_admin','admin','member']) r;
create or replace function public._perm_lock(r text, k text) returns boolean language sql immutable set search_path = '' as $$
  select case when r = 'developer' then true when r = 'member' and k = 'chat.use' then null when r = 'member' then false end $$;

create table public.chats(id uuid primary key, name text, last_no bigint not null default 0) with (fillfactor = 50);
create table public.chat_people(chat_id uuid references public.chats, person_id uuid references public.profiles, primary key(chat_id, person_id));
create index on public.chat_people(person_id);
create table public.chat_got(phone_id uuid, chat_id uuid, person_id uuid, got_no bigint not null default 0,
  primary key(phone_id, chat_id)) with (fillfactor = 70);
create index on public.chat_got(chat_id, got_no);
create table public.chat_waiting(chat_id uuid, no bigint, id uuid unique, sender uuid, body text, at timestamptz default now(), primary key(chat_id, no));
create table public.chat_facts(chat_id uuid, no bigint, id uuid unique, sender uuid, at timestamptz, words_print bytea, primary key(chat_id, no));

create function public.chat_push(p_chat uuid, p_id uuid, p_body text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare me uuid := (select auth.uid()); n bigint; begin
  select no into n from public.chat_facts where id = p_id; if found then return n; end if;                    -- R1, R2
  if not public.has_perm('chat.use') then return -1; end if;
  update public.chats set last_no = last_no + 1 where id = p_chat                                             -- R3, locks the row
    and exists(select 1 from public.chat_people where chat_id = p_chat and person_id = me) returning last_no into n;
  if n is null then return -2; end if;
  insert into public.chat_waiting values(p_chat, n, p_id, me, p_body);
  insert into public.chat_facts values(p_chat, n, p_id, me, now(), extensions.digest(p_id || p_body, 'sha256'));
  perform realtime.send(jsonb_build_object('chat', p_chat, 'no', n), 'chat', 'inbox:' || person_id, true)
    from public.chat_people where chat_id = p_chat;
  return n; end $$;
create function public.chat_pull(p_phone uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(e)), '[]') from (select w.* from public.chat_got g
    join public.chat_waiting w on w.chat_id = g.chat_id and w.no > g.got_no
    where g.phone_id = p_phone and g.person_id = (select auth.uid())
      and exists(select 1 from public.chat_people p where p.chat_id = g.chat_id and p.person_id = g.person_id)
    order by w.chat_id, w.no limit 100) e $$;
create function public.chat_ack(p_phone uuid, p_chat uuid, p_no bigint) returns void
language plpgsql security definer set search_path = '' as $$ declare low bigint; begin
  update public.chat_got set got_no = greatest(got_no, least(p_no, (select last_no from public.chats where id = p_chat)))
    where phone_id = p_phone and chat_id = p_chat and person_id = (select auth.uid());
  select min(got_no) into low from public.chat_got where chat_id = p_chat;
  delete from public.chat_waiting where chat_id = p_chat and no <= low; end $$;
revoke execute on function public.chat_push(uuid, uuid, text), public.chat_pull(uuid), public.chat_ack(uuid, uuid, bigint) from public;
grant execute on function public.chat_push(uuid, uuid, text), public.chat_pull(uuid), public.chat_ack(uuid, uuid, bigint) to authenticated;

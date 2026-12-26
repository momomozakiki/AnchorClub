-- AnchorClub step 025: alerts for chat. A phone whose app is closed shows "New message". Run it once: Supabase -> SQL Editor, paste, Run.
-- Needs step 024. Running it again changes nothing. The way back: supabase/undo/025_chat_alerts.sql
--
-- How it goes: a message comes in -> the database notes which phones should hear of it -> it knocks at the function chat-alert -> that asks
-- which phones, and tells Google -> Google shows "New message" on them. How it was planned, and what the owner does: docs/chat-alerts.md
--
-- * Never words, names or numbers: Google gets "New message", the phone's address there, and the group's random id for the tap.
-- * Nothing is noted until the function has said that it holds a working key (chat_alert_setup.ready), so this step may run long before.
-- * An alert that fails never holds up a message.

-- ---------------------------------------------------------------------------
-- 1. Tables. Nobody reads them: the app and the function use the functions below
-- ---------------------------------------------------------------------------
create table if not exists public.chat_alert_setup (
  id         boolean primary key default true check (id), -- one row
  url        text,                                        -- where the function is. It says so itself
  ready      boolean not null default false,              -- it holds a key that Google accepts
  checked_at timestamptz,
  sent_at    timestamptz,                                 -- the last alert that Google took
  trouble    text, trouble_at timestamptz                 -- the last thing that went wrong
);
insert into public.chat_alert_setup (id) values (true) on conflict (id) do nothing;

create table if not exists public.chat_alert_phones (
  phone_id uuid primary key references public.chat_phones (id) on delete cascade,
  address  text not null unique,                          -- the app's number at Google. One phone has one, whoever is logged in
  at       timestamptz not null default now()
);

-- One line for a phone and a group, used again and again.
create table if not exists public.chat_alerts (
  phone_id uuid not null references public.chat_alert_phones (phone_id) on delete cascade,
  chat_id  uuid not null references public.chats (id) on delete cascade,
  no       bigint not null,                               -- the newest message to tell of
  at       timestamptz not null default now(),
  due      boolean not null default true,
  tries    smallint not null default 0,
  taken_at timestamptz,
  sent_no  bigint not null default 0, sent_at timestamptz,
  primary key (phone_id, chat_id)
) with (fillfactor = 70);
create index if not exists chat_alerts_due on public.chat_alerts (at) where due;
create index if not exists chat_alerts_chat on public.chat_alerts (chat_id);

do $$
declare t text;
begin
  foreach t in array array['chat_alert_setup', 'chat_alert_phones', 'chat_alerts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated, service_role', t);
  end loop;
  -- Supabase's own tool for calling an address from the database.
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then create extension if not exists pg_net; end if;
end $$;

insert into public.features (key, label, about, sort) values
  ('chat_alerts', 'Chat alerts', 'Phones don''t show "New message" while the app is closed. Chat itself goes on.', 105)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- ---------------------------------------------------------------------------
-- 2. A message comes in
-- ---------------------------------------------------------------------------
create or replace function public._chat_alerts_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_on from public.features where key = 'chat_alerts'), false) and exists (select 1 from public.chat_alert_setup where ready and url is not null);
$$;

-- Knocks at the function. Supabase sends it after this message is saved, and nobody waits for it. It carries nothing.
create or replace function public._chat_alert_ring() returns void
language plpgsql security definer set search_path = '' as $$
begin
  execute 'select net.http_post(url := $1, body := ''{}''::jsonb, timeout_milliseconds := 20000)' using (select url from public.chat_alert_setup);
exception when others then
  update public.chat_alert_setup set trouble = 'The database can''t reach the sender.', trouble_at = now() where id;
end;
$$;

-- Who should hear of it: everybody in the group now, but not the sender, nor who blocked the sender. While "New message" from this group
-- is still unread and less than a minute old, no second one follows: a lively group would ring all the time.
create or replace function public._chat_alert_queue() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not public._chat_alerts_on() then return null; end if;
  insert into public.chat_alerts as a (phone_id, chat_id, no)
  select p.phone_id, new.chat_id, new.no
  from public.chat_people m join public.chat_phones f on f.person_id = m.person_id and f.out_at is null join public.chat_alert_phones p on p.phone_id = f.id
  where m.chat_id = new.chat_id and m.left_at is null and m.shut_at is null and m.person_id is distinct from new.sender
    and not exists (select 1 from public.chat_blocks b where b.person_id = m.person_id and b.blocked = new.sender)
  order by p.phone_id
  on conflict (phone_id, chat_id) do update set no = excluded.no, at = now(), due = true, tries = 0
  where a.sent_at is null or a.sent_at < now() - interval '1 minute'
    or (select m.read_no from public.chat_people m join public.chat_phones f on f.person_id = m.person_id where f.id = a.phone_id and m.chat_id = a.chat_id) >= a.sent_no;
  if found then perform public._chat_alert_ring(); end if;
  return null;
exception when others then
  raise warning 'chat alerts: %', sqlerrm;
  return null;
end;
$$;
drop trigger if exists chat_alert_queue on public.chat_waiting;
create trigger chat_alert_queue after insert on public.chat_waiting for each row when (new.kind <> 'system') execute function public._chat_alert_queue();

-- ---------------------------------------------------------------------------
-- 3. The phone
-- ---------------------------------------------------------------------------
-- The app calls this at each start: with its address while the member wants alerts, else with null. on: the app shows its switch for them.
create or replace function public.chat_alert_set(phone uuid, address text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  if not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then
    return public._pt_err('phone_out', 'This phone was logged out. Please log in again.');
  end if;
  if chat_alert_set.address is null then
    delete from public.chat_alert_phones p where p.phone_id = phone;
    return jsonb_build_object('ok', true, 'on', public._chat_alerts_on());
  end if;
  if chat_alert_set.address !~ '^[A-Za-z0-9_:.-]{10,255}$' then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  -- Somebody else used the app on this phone before: from now on it is this member's.
  delete from public.chat_alert_phones p where p.address = chat_alert_set.address and p.phone_id <> phone;
  insert into public.chat_alert_phones (phone_id, address) values (phone, chat_alert_set.address)
  on conflict (phone_id) do update set address = excluded.address, at = now();
  return jsonb_build_object('ok', true, 'on', public._chat_alerts_on());
end;
$$;

-- A phone that was logged out has no address any more.
create or replace function public._chat_alert_phone_out() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.chat_alert_phones where phone_id = new.id;
  return null;
end;
$$;
drop trigger if exists chat_alert_phone_out on public.chat_phones;
create trigger chat_alert_phone_out after update of out_at on public.chat_phones for each row when (new.out_at is not null) execute function public._chat_alert_phone_out();

-- For the website's Chat page.
create or replace function public.chat_alerts_state() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'on', coalesce((select is_on from public.features where key = 'chat_alerts'), false), 'ready', s.ready, 'checked', public._chat_ms(s.checked_at),
      'sent', public._chat_ms(s.sent_at), 'trouble', s.trouble, 'trouble_at', public._chat_ms(s.trouble_at), 'phones', (select count(*) from public.chat_alert_phones))
    from public.chat_alert_setup s);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. The function chat-alert. Their names don't begin with chat_, because steps 023 and 024 give those to members when they run again
-- ---------------------------------------------------------------------------
-- What to send now. What needs no alert any more is dropped: read, or already on the phone, or the person left, logged out or lost chat.
create or replace function public.alerts_take(how_many integer default 500) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  update public.chat_alerts a set due = false, taken_at = null where a.due and (a.at < now() - interval '1 hour' or a.tries >= 5 or not public._chat_alerts_on() or not exists (
    select 1 from public.chat_phones f join public.chat_people m on m.person_id = f.person_id and m.chat_id = a.chat_id and m.left_at is null and m.shut_at is null and m.read_no < a.no
    where f.id = a.phone_id and f.out_at is null and exists (select 1 from auth.sessions s where s.id = f.session_id) and public._chat_may(f.person_id, 'chat.use')
      and not exists (select 1 from public.chat_got g where g.phone_id = f.id and g.chat_id = a.chat_id and g.got_no >= a.no)));
  with pick as (
    select a.phone_id, a.chat_id from public.chat_alerts a where a.due and (a.taken_at is null or a.taken_at < now() - interval '30 seconds')
    order by a.at limit least(greatest(how_many, 1), 500) for update skip locked
  ), took as (
    update public.chat_alerts a set taken_at = now(), tries = a.tries + 1 from pick where a.phone_id = pick.phone_id and a.chat_id = pick.chat_id returning a.phone_id, a.chat_id, a.no
  )
  select jsonb_agg(jsonb_build_object('phone', t.phone_id, 'chat', t.chat_id, 'no', t.no, 'address', p.address)) into r from took t join public.chat_alert_phones p on p.phone_id = t.phone_id;
  return coalesce(r, '[]'::jsonb);
end;
$$;

-- How it went, for each one taken: sent; gone (Google doesn't know the address any more); later (try again); no (Google refused this one).
create or replace function public.alerts_done(results jsonb, trouble text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare e record;
begin
  for e in select * from jsonb_to_recordset(results) as x(phone uuid, chat uuid, no bigint, address text, how text) order by phone, chat loop
    if e.how = 'gone' then
      delete from public.chat_alert_phones p where p.phone_id = e.phone and p.address = e.address;
    elsif e.how = 'later' then
      update public.chat_alerts a set taken_at = null where a.phone_id = e.phone and a.chat_id = e.chat;
    else
      update public.chat_alerts a set taken_at = null, due = false, tries = 0, sent_no = case when e.how = 'sent' then e.no else a.sent_no end, sent_at = case when e.how = 'sent' then now() else a.sent_at end
      where a.phone_id = e.phone and a.chat_id = e.chat;
    end if;
  end loop;
  update public.chat_alert_setup s set sent_at = case when exists (select 1 from jsonb_array_elements(results) x where x ->> 'how' = 'sent') then now() else s.sent_at end,
    trouble = coalesce(alerts_done.trouble, s.trouble), trouble_at = case when alerts_done.trouble is not null then now() else s.trouble_at end
  where s.id;
end;
$$;

-- The function looked at its own key: here I am, and this is how I am.
create or replace function public.alerts_ready(url text, ready boolean, trouble text) returns void
language sql security definer set search_path = '' as $$
  update public.chat_alert_setup s set url = alerts_ready.url, ready = alerts_ready.ready, checked_at = now(), trouble = alerts_ready.trouble, trouble_at = case when alerts_ready.trouble is not null then now() end
  where s.id;
$$;

-- ---------------------------------------------------------------------------
-- 5. Who may call what
-- ---------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['_chat_alerts_on()', '_chat_alert_ring()', '_chat_alert_queue()', '_chat_alert_phone_out()', 'chat_alert_set(uuid, text)', 'chat_alerts_state()',
    'alerts_take(integer)', 'alerts_done(jsonb, text)', 'alerts_ready(text, boolean, text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role', f);
    if f like 'chat%' then execute format('grant execute on function public.%s to authenticated', f); end if;
    if f like 'alerts%' then execute format('grant execute on function public.%s to service_role', f); end if;
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'a message rings' as what, case when exists (select 1 from pg_trigger where tgname = 'chat_alert_queue' and tgrelid = 'public.chat_waiting'::regclass) then 'OK' else 'RUN 025 AGAIN' end as result
union all select 'the database can call out', case when to_regnamespace('net') is not null then 'OK' else 'STOP: TELL THE DEVELOPER' end
union all select 'nobody reads the addresses', case when not has_table_privilege('authenticated', 'public.chat_alert_phones', 'select') and not has_table_privilege('anon', 'public.chat_alert_phones', 'select') then 'OK' else 'RUN 025 AGAIN' end
union all select 'members can''t send alerts', case when not has_function_privilege('authenticated', 'public.alerts_take(integer)', 'execute') and not has_function_privilege('anon', 'public.alerts_ready(text, boolean, text)', 'execute') then 'OK' else 'RUN 025 AGAIN' end
union all select 'the sender', case when ready then 'OK, ready' else 'OK, not set up yet: docs/chat-alerts.md' end from public.chat_alert_setup
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat_alerts';

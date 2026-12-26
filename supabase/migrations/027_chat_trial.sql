-- AnchorClub step 027: chat opens to a trial group first, and staff see whether any message waits too long or was lost.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 024. Running it again changes nothing. The way back: supabase/undo/027_chat_trial.sql
--
-- * The trial starts OFF: chat stays open to everybody who had it. Staff turn it on (website: Chat > Settings) before members get the app.
-- * While it is on, only staff and the members on the list have chat. For everybody else it looks as if chat were turned off, and what is
--   on their phone stays there.
-- * The numbers for staff are counts only: never who, and never words.
--
-- RUN THIS FILE AGAIN after re-running 017 or 023. The check at the end says so.

alter table public.chat_settings add column if not exists trial boolean not null default false;
create table if not exists public.chat_trial (
  person_id uuid primary key references public.profiles (id) on delete cascade,
  added_at  timestamptz not null default now(),
  added_by  text
);
alter table public.chat_trial enable row level security;
revoke all on public.chat_trial from anon, authenticated;

create or replace function public._chat_in_trial(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not (select s.trial from public.chat_settings s where s.id) or public._is_staff_account(person) or exists (select 1 from public.chat_trial t where t.person_id = person);
$$;
revoke all on function public._chat_in_trial(uuid) from public, anon, authenticated, service_role;

-- As in 017, plus one line for the trial.
create or replace function public._has_perm_as(member uuid, k text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  r text := public._role_of(member);
  switched_on boolean;
  lk boolean;
begin
  if r is null then
    return false;
  end if;
  select coalesce(f.is_on, true) into switched_on
  from public.permission_keys p left join public.features f on f.key = p.feature
  where p.key = k;
  if not found or not switched_on then
    return false;
  end if;
  if k = 'chat.use' and not public._chat_in_trial(member) then
    return false;
  end if;
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;

-- As in 023, plus the trial: no alerts for somebody who can't open chat, and staff find only people who have it.
create or replace function public._chat_may(person uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (k <> 'chat.use' or public._chat_in_trial(person)) and coalesce((select coalesce(public._perm_lock(r.role, k), (select granted from public.role_permissions x where x.role = r.role and x.perm = k), false)
    from (select case when p.is_developer then 'developer' when p.is_super_admin then 'super_admin' when p.is_admin then 'admin' else 'member' end as role
          from public.profiles p where p.id = person and p.status = 'approved') r), false);
$$;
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
    where p.status = 'approved' and p.id <> me and public._chat_in_trial(p.id)
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;

create or replace function public.chat_trial_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'on', (select s.trial from public.chat_settings s where s.id), 'people', (
    select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'card', p.member_no, 'since', public._chat_ms(t.added_at), 'by', t.added_by,
      'app', exists (select 1 from public.chat_phones f where f.person_id = p.id and f.out_at is null)) order by p.name, p.id), '[]'::jsonb)
    from public.chat_trial t join public.profiles p on p.id = t.person_id));
end;
$$;

create or replace function public.chat_trial_set(turn_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  if turn_on is null then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
  update public.chat_settings s set trial = turn_on where s.id and s.trial <> turn_on;
  if found then
    perform public._chat_note(case when turn_on then 'chat only for the trial group' else 'chat open to everybody' end, null, null);
    perform public._chat_ring_all();
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- By the number on their Earth Card.
create or replace function public.chat_trial_add(card bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  select * into p from public.profiles x where x.member_no = card and x.status = 'approved';
  if not found then return public._pt_err('not_found', 'No approved member has this Earth Card ID No.'); end if;
  if public._is_staff_account(p.id) then return public._pt_err('not_valid', 'Staff have chat already.'); end if;
  if (select count(*) from public.chat_trial) >= 200 then return public._pt_err('full', 'The trial group is full (200). Open chat to everybody instead.'); end if;
  insert into public.chat_trial (person_id, added_by) values (p.id, (select x.name from public.profiles x where x.id = (select auth.uid()))) on conflict (person_id) do nothing;
  if found then perform public._chat_note('added to the trial group', p.name, null); end if;
  return jsonb_build_object('ok', true, 'name', p.name);
end;
$$;

create or replace function public.chat_trial_remove(person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t change this.'); end if;
  delete from public.chat_trial t where t.person_id = person;
  if found then perform public._chat_note('taken off the trial group', (select p.name from public.profiles p where p.id = person), null); end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- Does chat lose anything? waiting: messages that a phone still has to fetch. late: older than a day. soon: dropped within a week, because
-- they wait up to 30 days. missed: phones that were away so long that some messages were dropped before they came back.
create or replace function public.chat_health() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  return (select jsonb_build_object('ok', true, 'phones', (select count(*) from public.chat_phones f where f.out_at is null and f.seen_at > now() - interval '7 days'),
      'away', (select count(*) from public.chat_phones f where f.out_at is null and f.seen_at between now() - interval '90 days' and now() - interval '7 days'),
      'sent', (select count(*) from public.chat_facts x where x.kind <> 'system' and x.at > now() - interval '7 days'),
      'waiting', count(*), 'late', count(*) filter (where w.at < now() - interval '1 day'), 'soon', count(*) filter (where w.at < now() - interval '23 days'), 'oldest', public._chat_ms(min(w.at)),
      'missed', (select count(distinct g.phone_id) from public.chat_got g join public.chats k on k.id = g.chat_id and k.closed_at is null join public.chat_phones f on f.id = g.phone_id and f.out_at is null
        join public.chat_people m on m.chat_id = g.chat_id and m.person_id = f.person_id and m.left_at is null where g.got_no < k.dropped_no))
    from public.chat_waiting w);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['chat_trial_get()', 'chat_trial_set(boolean)', 'chat_trial_add(bigint)', 'chat_trial_remove(uuid)', 'chat_health()'] loop
    execute format('revoke all on function public.%s from public, anon, service_role', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'chat knows the trial group' as what, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_has_perm_as', '_chat_may', 'chat_people_find')
    and prosrc like '%_chat_in_trial%') = 3 then 'OK' else 'RUN 027 AGAIN' end as result
union all select 'nobody reads the list directly', case when not has_table_privilege('authenticated', 'public.chat_trial', 'select') and not has_table_privilege('anon', 'public.chat_trial', 'select')
  and not has_function_privilege('anon', 'public.chat_trial_get()', 'execute') then 'OK' else 'RUN 027 AGAIN' end
union all select 'the trial group', case when s.trial then 'OK, on: only staff and ' || (select count(*) from public.chat_trial) || ' members have chat' else 'OK, off: chat is open to everybody' end
  from public.chat_settings s;

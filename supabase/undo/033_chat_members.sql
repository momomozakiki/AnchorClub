-- The way back from migrations/033_chat_members.sql: Supabase -> SQL Editor, paste, Run.
-- CLOSES the chats between two members. What phones have stays on them. To only stop new messages, turn off
-- Members write to each other under Settings > Features instead. Who may write to another member is forgotten too.
-- Run this BEFORE the undo of 030.

update public.chats k set closed_at = now(), rev = k.rev + 1 where k.sort = 'direct' and k.closed_at is null
  and not public._is_staff_account(k.opened_by) and not public._is_staff_account(k.with_id);

create or replace function public._chat_talk_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_talk_on(), 'may', public._chat_talk_on() and public._chat_answers(me),
    'wipe', (select coalesce(jsonb_agg(w.chat_id order by w.at), '[]'::jsonb) from public.chat_wipes w where w.person_id = me));
$$;

create or replace function public._chat_staff_sync(person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  yes boolean := public._chat_answers(person);
  staff boolean := public._is_staff_account(person);
  c record;
begin
  for c in select k.id, k.sort, case when k.opened_by = person then k.with_id else k.opened_by end as other from public.chats k
           left join public.chat_people m on m.chat_id = k.id and m.person_id = person and m.left_at is null
           where (k.sort = 'club' and k.with_id <> person and yes <> (m.person_id is not null))
              or (k.sort = 'direct' and not staff and k.opened_by = person and m.person_id is not null)
           order by k.id for update of k loop
    if c.sort = 'direct' then
      if public._is_staff_account(c.other) then                                       -- two staff: the other one is still there
        update public.chats set opened_by = c.other, with_id = person, rev = rev + 1 where id = c.id;
      else
        perform public._chat_staff_out(c.id, person);
        update public.chats set closed_at = coalesce(closed_at, now()) where id = c.id;
      end if;
    elsif yes then
      perform public._chat_join(c.id, person);
      delete from public.chat_wipes w where w.person_id = person and w.chat_id = c.id;
      update public.chats set rev = rev + 1 where id = c.id;
      perform public._chat_signal(c.id, 0, person);
    else
      perform public._chat_staff_out(c.id, person);
    end if;
  end loop;
  delete from public.chat_wipes where at < now() - interval '12 months';
end;
$$;

create or replace function public.chat_direct(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  theirs text;
  k public.chats;
  m record;
begin
  if me is null or not (public.has_perm('chat.use') and public.has_perm('chat.direct') and public._is_staff_account(me)) then return public._chat_no('You can''t write to one person right now.'); end if;
  if person = me then return public._pt_err('self', 'Choose somebody else.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into theirs from public.profiles p where p.id = person and p.status = 'approved' and public._chat_in_trial(p.id);
  if theirs is null then return public._pt_err('not_found', 'This person doesn''t have chat right now.'); end if;
  select * into k from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person) for update;
  if not found then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if (select count(*) from public.chats x where x.sort = 'direct' and x.opened_by = me and x.opened_at > now() - interval '24 hours') >= 30 then
      return public._pt_err('too_many', 'You can start 30 one-to-one chats a day.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id, opened_by) values (chat, 'One to one', 1, 'all', null, 'direct', person, me) returning * into k;
    perform public._chat_join(k.id, me);
    perform public._chat_join(k.id, person);
    perform public._chat_line(k.id, shown || ' started this chat', jsonb_build_object('what', 'opened'), 'one to one opened', theirs);
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  -- Whoever left doesn't want it. Only they can come back.
  if exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = person and x.left_how = 'left' and x.left_at is not null) then
    return public._pt_err('they_left', theirs || ' left this chat.');
  end if;
  if k.closed_at is not null or exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = me and x.left_at is not null) then
    for m in select v.id from (values (me), (person)) v(id) where not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = v.id and x.left_at is null) loop
      perform public._chat_join(k.id, m.id);
      delete from public.chat_wipes w where w.person_id = m.id and w.chat_id = k.id;
    end loop;
    update public.chats x set closed_at = null, opened_by = me, with_id = person, rev = rev + 1 where x.id = k.id;
    perform public._chat_line(k.id, shown || ' opened this chat again', jsonb_build_object('what', 'reopened'), 'one to one opened again', theirs);
  end if;
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person)));
end;
$$;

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
  if c.closed_at is not null then return public._pt_err('closed', case c.sort when 'group' then 'This group is closed.' else 'This chat is closed.' end); end if;
  if c.sort <> 'group' and not public._chat_talk_on() then return public._pt_err('off', 'Writing to one person or to the club is turned off right now.'); end if;
  -- One of the two must be staff who may write to one person. Unticking the box stops it, and ticking it again brings it back.
  if c.sort = 'direct' and not exists (select 1 from public.chat_people m where m.chat_id = c.id and m.left_at is null and public._is_staff_account(m.person_id) and public._chat_may(m.person_id, 'chat.direct')) then
    return public._pt_err('not_allowed', 'Writing to one person is turned off right now.');
  end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
begin
  if me is null or not (public.has_perm('chat.use') and (public.has_perm('chat.open_groups') or public.has_perm('chat.direct'))) then return public._chat_no(); end if;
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

drop function if exists public._chat_pair(uuid, uuid);
drop function if exists public._chat_reach(uuid);
drop function if exists public._chat_members_on();
alter table public.chats drop column if exists staff_id;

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

delete from public.role_permissions where perm = 'chat.members';
delete from public.permission_keys where key = 'chat.members';
delete from public.features where key = 'chat_members';

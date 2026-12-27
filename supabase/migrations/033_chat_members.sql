-- =====================================================================
-- AnchorClub step 033: members see each other in chat, and write to each other one to one.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 030. Running it again changes nothing. The way back: supabase/undo/033_chat_members.sql
--
-- docs/chat-menu.md says what is built and why. The owner, 27 December 2026: "Yes, all members". It replaces D1.
--
-- * Its own switch, "Members write to each other". With it off everything is as after step 030.
-- * A chat between two members is an ordinary "direct" chat. A chat with somebody of the staff stays under the switch "Club chat and one to one".
-- * Words for somebody whose phone has no chat were dropped without a word to anybody, because the server keeps them only until every phone has them.
--   Now such a chat isn't opened, and a message there comes back as "Not sent".
--
-- RUN THIS FILE AGAIN after re-running 023, 027 or 030. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch, the permission and the column
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_members', 'Members write to each other', 'Members don''t see each other in chat, and can''t write to each other. Groups, the club chat and staff go on.', 102)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.members', 'chat', 'See the members in chat, and write to one of them', 477, true, true, true)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat_members' where key = 'chat.members';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'chat.members'
on conflict (role, perm) do nothing;

-- Who is in a one to one chat as staff, or nobody. When they leave the staff, the chat goes from their phone (030). Until now that was whoever opened it.
do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'chats' and column_name = 'staff_id') then
    alter table public.chats add column staff_id uuid references public.profiles (id) on delete set null;
    update public.chats set staff_id = opened_by where sort = 'direct' and public._is_staff_account(opened_by);
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. The rules
-- ---------------------------------------------------------------------------
create or replace function public._chat_members_on() returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = 'chat_members'), false); $$;

-- A phone that still fetches messages: the same phones that _chat_trim waits for.
create or replace function public._chat_reach(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.chat_phones f where f.person_id = person and f.out_at is null and f.seen_at > now() - interval '90 days');
$$;

-- May these two write to each other? With staff in it, one of the staff must be allowed to write to one person.
create or replace function public._chat_pair(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case when public._is_staff_account(a) or public._is_staff_account(b) then public._chat_talk_on() and (public._chat_answers(a) or public._chat_answers(b))
    else public._chat_members_on() and public._chat_may(a, 'chat.members') and public._chat_may(b, 'chat.members') end;
$$;

-- 030, and: members may, and whether members write to each other.
create or replace function public._chat_talk_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_talk_on(), 'members', public._chat_members_on(),
    'may', public._chat_talk_on() and public._chat_answers(me)
      or public._chat_members_on() and public._chat_may(me, 'chat.members') and (public._chat_talk_on() or not public._is_staff_account(me)),
    'wipe', (select coalesce(jsonb_agg(w.chat_id order by w.at), '[]'::jsonb) from public.chat_wipes w where w.person_id = me));
$$;

-- 030, but a one to one chat goes only from somebody who was in it as staff. A member's own chats stay when their account is stopped and approved again.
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
              or (k.sort = 'direct' and not staff and k.staff_id = person and m.person_id is not null)
           order by k.id for update of k loop
    if c.sort = 'direct' then
      if public._is_staff_account(c.other) then                                       -- two staff: the other one is still there
        update public.chats set staff_id = c.other, rev = rev + 1 where id = c.id;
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

-- 030, and members may start one too. A pair has one chat, whoever starts it.
create or replace function public.chat_direct(chat uuid, person uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  shown text := (select public._chat_name(p) from public.profiles p where p.id = me);
  staff boolean := public._is_staff_account(me);
  theirs text;
  there boolean;
  k public.chats;
  m record;
begin
  if me is null or not public.has_perm('chat.use') or not (staff and public.has_perm('chat.direct') or public.has_perm('chat.members')) then
    return public._chat_no('You can''t write to one person right now.');
  end if;
  if person = me then return public._pt_err('self', 'Choose somebody else.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select public._chat_name(p) into theirs from public.profiles p where p.id = person and p.status = 'approved' and public._chat_in_trial(p.id);
  if theirs is null then return public._pt_err('not_found', 'This person doesn''t have chat right now.'); end if;
  if not public._chat_pair(me, person) then return public._pt_err('not_allowed', 'You can''t write to this person right now.'); end if;
  select * into k from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person) for update;
  there := found;
  -- It is open for both: nothing to do.
  if there and k.closed_at is null and not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = me and x.left_at is not null) then
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  -- Whoever left doesn't want it. Only they can come back.
  if there and exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = person and x.left_how = 'left' and x.left_at is not null) then
    return public._pt_err('they_left', theirs || ' left this chat.');
  end if;
  if exists (select 1 from public.chat_blocks b where b.person_id = me and b.blocked = person) then
    return public._pt_err('blocked', 'You blocked ' || theirs || '. Unblock them first.');
  end if;
  -- The same words when they blocked me: they aren't told, and neither am I.
  if not public._chat_reach(person) or exists (select 1 from public.chat_blocks b where b.person_id = chat_direct.person and b.blocked = me) then
    return public._pt_err('not_on_chat', theirs || ' isn''t on chat right now, so a message can''t reach them.');
  end if;
  if not there then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if (select count(*) from public.chats x where x.sort = 'direct' and x.opened_by = me and x.opened_at > now() - interval '24 hours') >= (case when staff then 30 else 10 end) then
      return public._pt_err('too_many', 'You can start ' || case when staff then 30 else 10 end || ' one-to-one chats a day.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id, opened_by, staff_id)
    values (chat, 'One to one', 1, 'all', null, 'direct', person, me, case when staff then me when public._is_staff_account(person) then person end) returning * into k;
    perform public._chat_join(k.id, me);
    perform public._chat_join(k.id, person);
    perform public._chat_line(k.id, shown || ' started this chat', jsonb_build_object('what', 'opened'), 'one to one opened', theirs);
    return jsonb_build_object('ok', true, 'id', k.id);
  end if;
  for m in select v.id from (values (me), (person)) v(id) where not exists (select 1 from public.chat_people x where x.chat_id = k.id and x.person_id = v.id and x.left_at is null) loop
    perform public._chat_join(k.id, m.id);
    delete from public.chat_wipes w where w.person_id = m.id and w.chat_id = k.id;
  end loop;
  update public.chats x set closed_at = null, opened_by = me, with_id = person, rev = rev + 1,
    staff_id = case when staff then me when public._is_staff_account(person) then person end where x.id = k.id;
  perform public._chat_line(k.id, shown || ' opened this chat again', jsonb_build_object('what', 'reopened'), 'one to one opened again', theirs);
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'direct' and least(x.with_id, x.opened_by) = least(me, person) and greatest(x.with_id, x.opened_by) = greatest(me, person)));
end;
$$;

-- 030, and: two members, and somebody nothing can reach.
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
  if c.sort = 'club' and not public._chat_talk_on() then return public._pt_err('off', 'Writing to one person or to the club is turned off right now.'); end if;
  -- Unticking a box or turning a switch off stops it, and the other way round brings it back.
  if c.sort = 'direct' and not public._chat_pair(c.opened_by, c.with_id) then return public._pt_err('not_allowed', 'You can''t write in this chat right now.'); end if;
  if c.sort <> 'group' and not exists (select 1 from public.chat_people m where m.chat_id = c.id and m.left_at is null and m.person_id <> me and public._chat_reach(m.person_id)) then
    return public._pt_err('not_on_chat', case c.sort when 'club' then 'Nobody at the club is on chat right now. Please ask in another way.' else 'They aren''t on chat right now, so a message can''t reach them.' end);
  end if;
  halt := public._chat_halt(me);
  if halt is not null then return halt; end if;
  if c.who = 'staff' and coalesce(public.my_role(), 'member') = 'member' then return public._pt_err('staff_only', 'Only staff can write here.'); end if;
  return null;
end;
$$;

-- 030, and: members see who they may write to, and "chat" says whether a message can reach somebody. The registered name goes along for everybody:
-- the app shows it before the first message, so that nobody can pose as another member (D15).
create or replace function public.chat_people_find(words text default null, element text default null, after text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  w text := lower(public._chat_clean_name(words));
  every boolean := public.has_perm('chat.open_groups') or public.has_perm('chat.direct');
  talk boolean := public._chat_talk_on();
begin
  if me is null or not (public.has_perm('chat.use') and (every or public.has_perm('chat.members'))) then return public._chat_no(); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  return jsonb_build_object('ok', true, 'people', (select coalesce(jsonb_agg(to_jsonb(q) - 'key' || jsonb_build_object('chat', public._chat_reach(q.id)
      and not exists (select 1 from public.chat_blocks b where b.person_id = q.id and b.blocked = me)) order by q.key), '[]'::jsonb) from (
    select p.id, public._chat_name(p) as name, p.name as registered, p.member_no as card, case when not p.is_super_admin then p.membership_type end as element,
      public._is_staff_account(p.id) as staff, lower(public._chat_name(p)) || p.id as key
    from public.profiles p
    where p.status = 'approved' and p.id <> me and public._chat_in_trial(p.id)
      and case when every or not p.is_admin then true else talk and public._chat_answers(p.id) end
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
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
select 'chat knows members who write to each other' as what, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname = '_chat_why_not' and prosrc like '%_chat_pair%'
    or proname = '_chat_talk_care' and prosrc like '%_chat_members_on%' or proname = '_chat_staff_sync' and prosrc like '%staff_id%' or proname = 'chat_direct' and prosrc like '%_chat_reach%'
    or proname = 'chat_people_find' and prosrc like '%_chat_reach%')) = 5 then 'OK' else 'RUN 033 AGAIN' end as result
union all select 'members may write to each other', case when public._perm_lock('member', 'chat.members') is null and public._perm_lock('member', 'chat.direct') is false then 'OK' else 'RUN 019 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 033 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat_members';

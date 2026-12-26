-- =====================================================================
-- AnchorClub step 030: the club chat (one member and the club's staff) and one to one (staff and one person).
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 029. Running it again changes nothing. The way back: supabase/undo/030_chat_direct.sql
--
-- docs/chat-direct.md says what is built and why.
--
-- * Both are ordinary chats with one more word, "sort". So passing on, files, voice, reports, stops and alerts work as in a group.
-- * Members can't write to each other one to one (D1): one of the two is always staff.
-- * A club chat has every staff member who may answer. Whoever joins the staff comes in, whoever leaves it goes out, and the chat goes
--   from their phone the next time it connects.
--
-- RUN THIS FILE AGAIN after re-running 023, 024 or 028. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- 1. The switch, the permission and the tables
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('chat_direct', 'Club chat and one to one', 'Members can''t write to the club, and staff can''t write to one person. Group chats go on.', 101)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('chat.direct', 'chat', 'Read and answer the club chat, and write to one person', 476, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys set feature = 'chat_direct' where key = 'chat.direct';
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'chat.direct'
on conflict (role, perm) do nothing;

-- sort: 'club' is one member and the club's staff, 'direct' is two people. Neither has an owner. with_id: the member, or the person who was
-- written to. When that account is deleted the chat goes with it here; what phones have stays there.
alter table public.chats add column if not exists sort text not null default 'group' check (sort in ('group', 'club', 'direct'));
alter table public.chats add column if not exists with_id uuid references public.profiles (id) on delete cascade;
alter table public.chats add column if not exists opened_by uuid references public.profiles (id) on delete cascade;
create unique index if not exists chats_one_club on public.chats (with_id) where sort = 'club';
create unique index if not exists chats_one_pair on public.chats (least(with_id, opened_by), greatest(with_id, opened_by)) where sort = 'direct';

-- Somebody isn't staff any more: these chats go from their phones. staff_keep true: they stay there instead.
alter table public.chat_settings add column if not exists staff_keep boolean not null default false;
create table if not exists public.chat_wipes (
  person_id uuid not null references public.profiles (id) on delete cascade,
  chat_id   uuid not null,
  at        timestamptz not null default now(),
  primary key (person_id, chat_id)
);
alter table public.chat_wipes enable row level security;
revoke all on public.chat_wipes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Who is in these chats
-- ---------------------------------------------------------------------------
create or replace function public._chat_talk_on() returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((select f.is_on from public.features f where f.key = 'chat_direct'), false); $$;

create or replace function public._chat_answers(person uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select public._is_staff_account(person) and public._chat_may(person, 'chat.direct'); $$;

-- What every pull says: is it on, may I write to one person, and which chats this phone has to drop.
create or replace function public._chat_talk_care(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', public._chat_talk_on(), 'may', public._chat_talk_on() and public._chat_answers(me),
    'wipe', (select coalesce(jsonb_agg(w.chat_id order by w.at), '[]'::jsonb) from public.chat_wipes w where w.person_id = me));
$$;

-- Out, without a line in the chat: it isn't the member's business who leaves the staff. Call it with the chat's row locked.
create or replace function public._chat_staff_out(p_chat uuid, person uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select s.staff_keep from public.chat_settings s where s.id) then
    update public.chat_people m set left_at = now(), left_how = 'removed', left_no = k.last_no from public.chats k
    where k.id = m.chat_id and m.chat_id = p_chat and m.person_id = person and m.left_at is null;
  else
    delete from public.chat_got g using public.chat_phones f where f.id = g.phone_id and f.person_id = person and g.chat_id = p_chat;
    delete from public.chat_people m where m.chat_id = p_chat and m.person_id = person;
    insert into public.chat_wipes (person_id, chat_id) values (person, p_chat) on conflict do nothing;
  end if;
  update public.chats set rev = rev + 1 where id = p_chat;
  perform public._chat_trim(p_chat);
  perform public._chat_signal(p_chat, 0, person);
end;
$$;

-- Puts one person where they belong: every club chat has all staff who may answer, and nobody else. New ones see from now on.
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

create or replace function public._chat_staff_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public._chat_staff_sync(new.id);
  return null;
end;
$$;
drop trigger if exists chat_staff_changed on public.profiles;
create trigger chat_staff_changed after update on public.profiles for each row
  when ((old.status, old.is_admin, old.is_super_admin, old.is_developer) is distinct from (new.status, new.is_admin, new.is_super_admin, new.is_developer))
  execute function public._chat_staff_changed();

-- The box "Read and answer the club chat" was ticked or unticked for a role.
create or replace function public._chat_direct_ticked() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p record;
begin
  for p in select x.id from public.profiles x where x.is_admin union select m.person_id from public.chat_people m join public.chats k on k.id = m.chat_id and k.sort = 'club' and k.with_id <> m.person_id where m.left_at is null loop
    perform public._chat_staff_sync(p.id);
  end loop;
  return null;
end;
$$;
drop trigger if exists chat_direct_ticked on public.role_permissions;
create trigger chat_direct_ticked after update on public.role_permissions for each row
  when (new.perm = 'chat.direct' and old.granted is distinct from new.granted) execute function public._chat_direct_ticked();

-- ---------------------------------------------------------------------------
-- 3. Opening them
-- ---------------------------------------------------------------------------
-- A member's chat with the club: one, for good. chat: the id for a new one, made by the app, so a second try opens no second chat.
create or replace function public.chat_club(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := public._chat_me();
  k public.chats;
  p record;
begin
  if me is null or not public.has_perm('chat.use') then return public._chat_no(); end if;
  if not public._chat_talk_on() then return public._pt_err('off', 'Writing to the club is turned off right now.'); end if;
  if public._is_staff_account(me) then return public._pt_err('staff', 'You are staff. Write to a person or open a group.'); end if;
  if public._chat_halt(me) is not null then return public._chat_halt(me); end if;
  if public._chat_fast(me, false) then return public._pt_err('too_fast', 'Too many tries. Please wait a minute.'); end if;
  select * into k from public.chats x where x.sort = 'club' and x.with_id = me for update;
  if not found then
    if chat is null or exists (select 1 from public.chats x where x.id = chat) then return public._pt_err('not_valid', 'Something went wrong. Please try again.'); end if;
    if not exists (select 1 from public.profiles x where x.is_admin and x.status = 'approved' and public._chat_answers(x.id)) then
      return public._pt_err('nobody', 'Nobody at the club can answer here yet.');
    end if;
    insert into public.chats (id, name, colour, who, owner_id, sort, with_id) values (chat, 'Club chat', 0, 'all', null, 'club', me) returning * into k;
    perform public._chat_join(k.id, me);
    for p in select x.id from public.profiles x where x.is_admin and x.id <> me and public._chat_answers(x.id) order by x.registered_at loop perform public._chat_join(k.id, p.id); end loop;
    perform public._chat_line(k.id, 'Everybody on the club''s staff can read this chat and answer in it', jsonb_build_object('what', 'club'), 'club chat opened', (select x.name from public.profiles x where x.id = me));
  elsif k.closed_at is not null then
    update public.chats x set closed_at = null, rev = rev + 1 where x.id = k.id;
  end if;
  return jsonb_build_object('ok', true, 'id', k.id);
exception when unique_violation then                                                   -- from both phones at the same moment
  return jsonb_build_object('ok', true, 'id', (select x.id from public.chats x where x.sort = 'club' and x.with_id = me));
end;
$$;

-- Staff write to one person. A pair has one chat, whoever starts it.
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

-- What happens to these chats on the phones of somebody who isn't staff any more. Without a value it only says how it is set.
create or replace function public.chat_staff_keep(keep boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if public._chat_me() is null or not public.has_perm('chat.settings') then return public._chat_no('You can''t see this.'); end if;
  if keep is not null then
    update public.chat_settings s set staff_keep = keep where s.id and s.staff_keep <> keep;
    if found then perform public._chat_note('settings changed', null, case when keep then 'former staff keep club chats' else 'former staff lose club chats' end); end if;
  end if;
  return (select jsonb_build_object('ok', true, 'keep', s.staff_keep) from public.chat_settings s where s.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. As before, plus the word "sort"
-- ---------------------------------------------------------------------------
-- 023: what a phone shows. The name is the other side's.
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

create or replace function public._chat_runs(p_chat uuid, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and public.has_perm('chat.use') and public.has_perm('chat.open_groups')
    and exists (select 1 from public.chats where id = p_chat and sort = 'group')      -- a club chat and one to one have no one who runs them
    and exists (select 1 from public.chat_people where chat_id = p_chat and person_id = me and left_at is null);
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

create or replace function public.chat_leave(chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null then return public._chat_no(); end if;
  perform 1 from public.chats k where k.id = chat and exists (select 1 from public.chat_people m where m.chat_id = k.id and m.person_id = me) for update;
  if not found then return public._chat_unknown(); end if;
  if (select k.sort from public.chats k where k.id = chat) = 'club' then return public._pt_err('club', 'This is the chat with the club. It stays, and nobody has to write in it.'); end if;
  perform public._chat_out(chat, me, 'left');
  update public.chats k set closed_at = now(), rev = rev + 1 where k.id = chat and k.sort = 'direct' and k.closed_at is null;   -- nobody writes to an empty chair
  return jsonb_build_object('ok', true);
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

-- 024: the website's list has groups only. Who writes to whom isn't everybody's business (D2).
create or replace function public.chat_groups_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not (public.has_perm('chat.moderate') or public.has_perm('chat.open_groups')) then return public._chat_no('You can''t see this.'); end if;
  return jsonb_build_object('ok', true, 'may_close', public.has_perm('chat.settings'), 'groups', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'who', k.who,
      'opened', public._chat_ms(k.opened_at), 'closed', public._chat_ms(k.closed_at), 'last', (select public._chat_ms(max(f.at)) from public.chat_facts f where f.chat_id = k.id and f.kind <> 'system'),
      'owner', (select p.name from public.profiles p where p.id = k.owner_id),
      'people', (select coalesce(jsonb_agg(p.name order by p.name), '[]'::jsonb) from public.chat_people m join public.profiles p on p.id = m.person_id where m.chat_id = k.id and m.left_at is null)) order by k.closed_at nulls first, k.name), '[]'::jsonb)
    from public.chats k where k.sort = 'group'));
end;
$$;

-- 028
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

create or replace function public.chat_removals(phone uuid, after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  return jsonb_build_object('wipe', public._chat_talk_care(me) -> 'wipe', 'ok', true, 'removals', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'print', q.print) order by q.no), '[]'::jsonb)
    from (select r.no, r.print from public.chat_removed_files r where r.no > coalesce(chat_removals.after, 0) order by r.no limit 500) q));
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
select 'chat knows the club chat' as what, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname = '_chat_info' and prosrc like '%The club%' or proname = '_chat_runs' and prosrc like '%sort%'
    or proname = '_chat_why_not' and prosrc like '%_chat_talk_on%' or proname = 'chat_leave' and prosrc like '%sort%' or proname = 'chat_groups_list' and prosrc like '%sort%' or proname = '_chat_care' and prosrc like '%_chat_talk_care%'
    or proname = 'chat_removals' and prosrc like '%wipe%')) = 7 then 'OK' else 'RUN 030 AGAIN' end as result
union all select 'members never write to one person', case when public._perm_lock('member', 'chat.direct') is false then 'OK' else 'RUN 019 AGAIN' end
union all select 'nobody reads the tables directly', case when not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname ~ '^chat(s$|_)'
    and (has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select') or not c.relrowsecurity)) then 'OK' else 'RUN 030 AGAIN' end
union all select 'visitors can''t call the functions', case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?chat_'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 030 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'chat_direct';

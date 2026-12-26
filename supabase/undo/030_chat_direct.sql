-- The way back from migrations/030_chat_direct.sql: Supabase -> SQL Editor, paste, Run.
-- DELETES the club chats and one-to-one chats here, with what still waits in them. What phones have stays on them. To only stop new messages,
-- turn off Club chat and one to one under Settings > Features instead. Who may write to one person is forgotten too.
-- Run this BEFORE the undo of 029.

drop trigger if exists chat_staff_changed on public.profiles;
drop trigger if exists chat_direct_ticked on public.role_permissions;
delete from public.chats where sort <> 'group';

create or replace function public._chat_info(c public.chats, me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', c.name, 'colour', c.colour, 'who', c.who, 'owner', c.owner_id, 'rev', c.rev,
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._chat_name(p), 'registered', p.name, 'card', p.member_no,
        'element', case when not p.is_super_admin then p.membership_type end, 'staff', public._is_staff_account(p.id)) order by m.joined_at, p.name), '[]'::jsonb)
      from public.chat_people m join public.profiles p on p.id = m.person_id
      where m.chat_id = c.id and m.left_at is null and p.status = 'approved'));
$$;

create or replace function public._chat_runs(p_chat uuid, me uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me is not null and public.has_perm('chat.use') and public.has_perm('chat.open_groups')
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
  if c.closed_at is not null then return public._pt_err('closed', 'This group is closed.'); end if;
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
  perform public._chat_out(chat, me, 'left');
  return jsonb_build_object('ok', true);
end;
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

create or replace function public.chat_removals(phone uuid, after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := public._chat_me();
begin
  if me is null or not exists (select 1 from public.chat_phones f where f.id = phone and f.person_id = me and f.out_at is null) then return public._pt_err('phone_out', 'This phone was logged out. Please log in again.'); end if;
  return jsonb_build_object('ok', true, 'removals', (select coalesce(jsonb_agg(jsonb_build_object('no', q.no, 'print', q.print) order by q.no), '[]'::jsonb)
    from (select r.no, r.print from public.chat_removed_files r where r.no > coalesce(chat_removals.after, 0) order by r.no limit 500) q));
end;
$$;

drop function if exists public.chat_club(uuid);
drop function if exists public.chat_direct(uuid, uuid);
drop function if exists public.chat_staff_keep(boolean);
drop function if exists public._chat_direct_ticked();
drop function if exists public._chat_staff_changed();
drop function if exists public._chat_staff_sync(uuid);
drop function if exists public._chat_staff_out(uuid, uuid);
drop function if exists public._chat_talk_care(uuid);
drop function if exists public._chat_answers(uuid);
drop function if exists public._chat_talk_on();
drop table if exists public.chat_wipes;
alter table public.chat_settings drop column if exists staff_keep;
drop index if exists public.chats_one_club;
drop index if exists public.chats_one_pair;
alter table public.chats drop column if exists sort, drop column if exists with_id, drop column if exists opened_by;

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

delete from public.role_permissions where perm = 'chat.direct';
delete from public.permission_keys where key = 'chat.direct';
delete from public.features where key = 'chat_direct';

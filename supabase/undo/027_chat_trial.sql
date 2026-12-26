-- The way back from migrations/027_chat_trial.sql: Supabase -> SQL Editor, paste, Run.
-- Chat is open to everybody who had it before the step, and the list of the trial group is deleted. To only end the trial, turn it off on the
-- website under Chat > Settings instead. Run this BEFORE the undo of 024 or 023.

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
  lk := public._perm_lock(r, k);
  if lk is not null then
    return lk;
  end if;
  return coalesce((select granted from public.role_permissions where role = r and perm = k), false);
end;
$$;
create or replace function public._chat_may(person uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(public._perm_lock(r.role, k), (select granted from public.role_permissions x where x.role = r.role and x.perm = k), false)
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
    where p.status = 'approved' and p.id <> me
      and (w is null or position(w in lower(p.name)) > 0 or position(w in lower(coalesce(p.display_name, ''))) > 0 or (w ~ '^[0-9]{1,12}$' and p.member_no = w::bigint))
      and (chat_people_find.element is null or (p.membership_type::text = chat_people_find.element and not p.is_super_admin))
      and (chat_people_find.after is null or lower(public._chat_name(p)) || p.id > chat_people_find.after)
    order by key limit 50) q));
end;
$$;
drop function if exists public.chat_trial_get(), public.chat_trial_set(boolean), public.chat_trial_add(bigint), public.chat_trial_remove(uuid), public.chat_health(), public._chat_in_trial(uuid);
drop table if exists public.chat_trial;
alter table public.chat_settings drop column if exists trial;

notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'chat has no trial group' as what, case when to_regclass('public.chat_trial') is null and to_regprocedure('public._chat_in_trial(uuid)') is null
  and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and prosrc like '%_chat_in_trial%') then 'OK' else 'LOOK AGAIN' end as result
union all select 'chat goes on', case when to_regprocedure('public.chat_push(uuid, uuid, text, text, uuid)') is not null then 'OK' else 'LOOK AGAIN' end;

-- AnchorClub step 032: a member asks for their account to be deleted, in the app or on the website. Staff check it and do it.
-- Run it once: Supabase -> SQL Editor, paste, Run. Needs step 031. Running it again changes nothing. The way back: supabase/undo/032_close_account.sql
--
-- * Google Play asks for a way inside the app, and for a web page (docs/google-play/1-check-before-you-start.md).
-- * Nothing is deleted by asking. The member can take it back until staff do it, and staff can only do it 7 days later. So somebody who picks
--   up a phone that isn't locked can't delete an account.
-- * An account with points, or with an open Send code, can't be deleted. An account of staff neither: take the role away first.
-- * What stays: movements of points and deals, because other members' history and the club's books need them. The list of points can't be
--   changed by anybody, on purpose, so an email stays in the lines this member made themselves.

create table if not exists public.account_closings (
  member_id uuid primary key references public.profiles (id) on delete cascade,
  asked_at  timestamptz not null default now(),
  note      text check (char_length(note) <= 300)
);
-- What is left of a deleted account: its card number and when. No name, no email.
create table if not exists public.accounts_closed (
  id       bigint generated always as identity primary key,
  card     bigint not null,
  asked_at timestamptz not null,
  at       timestamptz not null default now(),
  by_id    uuid,
  by_email text
);
alter table public.account_closings enable row level security;
alter table public.accounts_closed enable row level security;
revoke all on public.account_closings, public.accounts_closed from anon, authenticated;

insert into public.features (key, label, about, sort) values
  ('close_account', 'Asking for an account to be deleted', 'The app and the website tell members to ask the club instead. Requests that are there already can still be handled.', 120)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('members.delete', 'members', 'Delete the account of a member who asked for it', 75, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key = 'members.delete'
on conflict (role, perm) do nothing;

-- For the member: is it on, have I asked, and what would be gone.
create or replace function public.account_close_me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select jsonb_build_object('ok', true, 'on', (select f.is_on from public.features f where f.key = 'close_account'), 'asked', c.asked_at, 'from', c.asked_at + interval '7 days',
      'points', coalesce(a.balance, 0), 'staff', p.is_admin or p.is_super_admin or p.is_developer)
    from public.profiles p left join public.account_closings c on c.member_id = p.id left join public.point_accounts a on a.member_id = p.id
    where p.id = (select auth.uid())), public._pt_err('not_allowed', 'Please log in again.'));
$$;

-- Also for somebody who waits for approval or was rejected: it is their own account.
create or replace function public.account_close_ask(note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
  words text := nullif(trim(regexp_replace(coalesce(note, ''), '[[:cntrl:][:space:]]+', ' ', 'g')), '');
begin
  select * into p from public.profiles x where x.id = (select auth.uid());
  if not found then return public._pt_err('not_allowed', 'Please log in again.'); end if;
  if not (select f.is_on from public.features f where f.key = 'close_account') then return public._pt_err('off', 'Please ask the club. Message us on WhatsApp.'); end if;
  if p.is_admin or p.is_super_admin or p.is_developer then return public._pt_err('staff', 'You are on the club''s staff. Ask a Super Admin to take your role away first.'); end if;
  if char_length(words) > 300 then return public._pt_err('not_valid', 'Use 300 characters at most.'); end if;
  insert into public.account_closings (member_id, note) values (p.id, words) on conflict (member_id) do nothing;      -- asking again doesn't start the 7 days again
  return public.account_close_me();
end;
$$;

create or replace function public.account_close_stop() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then return public._pt_err('not_allowed', 'Please log in again.'); end if;
  delete from public.account_closings where member_id = (select auth.uid());
  return public.account_close_me();
end;
$$;

-- For staff: who asked, oldest first, and what stands in the way.
create or replace function public.account_closings_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_perm('members.delete') then return public._pt_err('not_admin', 'You can''t delete accounts.'); end if;
  return jsonb_build_object('ok', true, 'asked', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'card', p.member_no, 'phone', p.phone, 'note', c.note, 'asked', c.asked_at,
      'from', c.asked_at + interval '7 days', 'ready', c.asked_at <= now() - interval '7 days', 'points', coalesce(a.balance, 0), 'staff', p.is_admin or p.is_super_admin or p.is_developer,
      'code', exists (select 1 from public.point_codes o where o.creator_id = p.id and o.kind = 'gift' and o.status = 'open')) order by c.asked_at), '[]'::jsonb)
    from public.account_closings c join public.profiles p on p.id = c.member_id left join public.point_accounts a on a.member_id = p.id),
    'closed', (select coalesce(jsonb_agg(q.j order by q.id desc), '[]'::jsonb) from (select d.id, jsonb_build_object('card', d.card, 'at', d.at, 'by', d.by_email) as j from public.accounts_closed d order by d.id desc limit 50) q));
end;
$$;

-- Deletes it for good. card: typed by staff, so that a tap on the wrong line deletes nobody.
create or replace function public.account_close_do(member uuid, card bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.account_closings;
  p public.profiles;
begin
  if not public.has_perm('members.delete') then return public._pt_err('not_admin', 'You can''t delete accounts.'); end if;
  select * into p from public.profiles x where x.id = member for update;
  select * into c from public.account_closings x where x.member_id = member for update;
  if p.id is null or c.member_id is null then return public._pt_err('not_found', 'This member didn''t ask, or took it back.'); end if;
  if p.is_admin or p.is_super_admin or p.is_developer then return public._pt_err('staff', 'This account is on the club''s staff. Take the role away first.'); end if;
  if card is distinct from p.member_no then return public._pt_err('not_valid', 'This isn''t the Earth Card ID No. of this member.'); end if;
  if c.asked_at > now() - interval '7 days' then return public._pt_err('too_early', 'Wait 7 days after they asked. They may change their mind.'); end if;
  if exists (select 1 from public.point_codes o where o.creator_id = member and o.kind = 'gift' and o.status = 'open') then
    return public._pt_err('code', 'This member has an open Send code that holds points. Cancel it first.');
  end if;
  if coalesce((select a.balance from public.point_accounts a where a.member_id = member), 0) <> 0 then
    return public._pt_err('points', 'This member still has points. Ask what should happen with them. The account can be deleted when it has none.');
  end if;
  insert into public.accounts_closed (card, asked_at, by_id, by_email) values (p.member_no, c.asked_at, (select auth.uid()), (select x.email from public.profiles x where x.id = (select auth.uid())));
  update public.member_changes m set member_email = 'Deleted account' where m.member_id = member;
  delete from auth.users u where u.id = member;      -- the login, and with it the profile and all that hangs on it
  return jsonb_build_object('ok', true);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['account_close_me()', 'account_close_ask(text)', 'account_close_stop()', 'account_closings_list()', 'account_close_do(uuid, bigint)'] loop
    execute format('revoke all on function public.%s from public, anon, service_role', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'visitors can''t call the functions' as what, case when not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'account\_clos%'
    and has_function_privilege('anon', p.oid, 'execute')) then 'OK' else 'RUN 032 AGAIN' end as result
union all select 'nobody reads the tables directly', case when not has_table_privilege('authenticated', 'public.account_closings', 'select') and not has_table_privilege('authenticated', 'public.accounts_closed', 'select') then 'OK' else 'RUN 032 AGAIN' end
union all select 'only Super Admins may delete', case when public._perm_lock('member', 'members.delete') is false and not coalesce((select granted from public.role_permissions where role = 'admin' and perm = 'members.delete'), false) then 'OK' else 'OK, admins too' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key = 'close_account';

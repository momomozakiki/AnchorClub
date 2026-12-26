-- =====================================================================
-- AnchorClub — club rewards, partner offers and the reasons for giving points
-- (run once in Supabase -> SQL Editor, AFTER 018). Safe to re-run: rewards, partners,
-- reasons, swaps, the switches and the permissions somebody set are kept.
--
-- A member swaps points for a reward from the club, or for an offer from a partner the
-- club approved. The points are used up: nobody receives them, a partner included. No
-- money moves here. docs/club-rewards.md has the choices and the reasons.
--
-- * reward_claims  one row for each swap, with a short code to show at the counter. It keeps
--                  its own copy of the words and the points, so an offer that staff change or
--                  stop later never changes what a member already has.
-- * point_ledger   gets one line for the points used (reward_spend) and one if they are given
--                  back (reward_return). points_admin_audit() counts them.
-- * Two switches, club_rewards and partner_offers. Off stops new swaps only: what a member
--   already has can still be used.
-- * point_reasons  the only reasons for giving points. Staff edit the list. Taking points back
--                  still asks for a reason in words.
-- * The tables are closed. Everything goes through the functions below.
--
-- RUN THIS FILE AGAIN after re-running 014 or 018: they put back a lock that doesn't know the new
-- permissions, and 014 puts back the old top-up functions. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.point_reasons (
  id           bigint generated always as identity primary key,
  label        text not null check (char_length(label) between 3 and 60),
  usual_points bigint check (usual_points between 1 and 999999999999),  -- filled in for staff, who can change it
  is_active    boolean not null default true,
  created_at   timestamptz not null default now()
);
create unique index if not exists point_reasons_label on public.point_reasons (lower(label));
-- The first list, once. No usual amounts: those are the club's to set.
insert into public.point_reasons (label)
select v.label from (values (1, 'Helped the club'), (2, 'Came to a club event'), (3, 'Used a club service'),
                            (4, 'Bought from a partner or member company')) v(n, label)
where not exists (select 1 from public.point_reasons) order by v.n;

create table if not exists public.partners (
  id             uuid primary key default gen_random_uuid(),
  name           text not null check (char_length(name) between 2 and 80),
  about          text check (char_length(about) <= 300),              -- where to find them
  member_company boolean not null default false,
  company_id     uuid unique references public.companies (id) on delete set null,
  is_active      boolean not null default true,
  created_at     timestamptz not null default now()
);

create table if not exists public.rewards (
  id         uuid primary key default gen_random_uuid(),
  partner_id uuid references public.partners (id),                    -- null: a reward from the club itself
  title      text not null check (char_length(title) between 2 and 80),
  about      text check (char_length(about) <= 1000),
  how_to_use text check (char_length(how_to_use) <= 300),
  points     bigint not null check (points between 1 and 999999999),
  stock      integer check (stock between 0 and 1000000),             -- how many in all; null: no limit
  per_member integer check (per_member between 1 and 1000),           -- null: no limit
  valid_days integer not null default 30 check (valid_days between 1 and 365),
  last_day   date,                                                    -- the last day to swap AND to use it
  is_active  boolean not null default true,
  rev        integer not null default 1,                              -- goes up with every change, so nobody swaps for what they didn't see
  created_at timestamptz not null default now()
);
create index if not exists rewards_partner on public.rewards (partner_id);

create table if not exists public.reward_claims (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique check (code ~ '^[2-9A-HJKMNP-Z]{8}$'),
  reward_id  uuid not null references public.rewards (id),
  member_id  uuid references public.profiles (id) on delete set null,
  partner_id uuid references public.partners (id),
  words      jsonb not null,                                          -- as it was at the swap
  points     bigint not null check (points > 0),
  state      text not null default 'open' check (state in ('open', 'used', 'cancelled')),
  swapped_at timestamptz not null default now(),
  use_by     date not null,
  used_at    timestamptz,
  used_by_email      text,
  cancelled_at       timestamptz,
  cancelled_by_email text,
  note       text check (char_length(note) <= 200),                   -- why it was cancelled
  constraint reward_claims_used      check (state <> 'used' or used_at is not null),
  constraint reward_claims_cancelled check ((state = 'cancelled') = (cancelled_at is not null))
);
create index if not exists reward_claims_reward on public.reward_claims (reward_id);
create index if not exists reward_claims_member on public.reward_claims (member_id, swapped_at desc);
create index if not exists reward_claims_newest on public.reward_claims (swapped_at desc);

do $$
declare t text;
begin
  foreach t in array array['point_reasons', 'partners', 'rewards', 'reward_claims'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check check (kind in (
  'admin_issue', 'admin_remove', 'transfer_out', 'transfer_in', 'gift_hold', 'gift_claim', 'gift_refund',
  'stock_issue', 'stock_remove', 'topup_out', 'topup_in', 'topup_reverse', 'topup_return', 'type_issue', 'type_in',
  'reward_spend', 'reward_return'));           -- points used up in a swap / given back

-- ---------------------------------------------------------------------------
-- The switches and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('club_rewards',   'Club rewards',   'Nobody can swap points for a club reward. A reward somebody already has can still be used.', 50),
  ('partner_offers', 'Partner offers', 'Nobody can swap points for a partner''s offer. An offer somebody already has can still be used.', 60)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('points.reasons',     'points', 'Change the list of reasons for giving points',                               225, true, true, false),
  ('rewards.use',        'promos', 'Swap points for club rewards',                                               430, true, true, true),
  ('partner_offers.use', 'promos', 'Swap points for partner offers',                                             440, true, true, true),
  ('rewards.manage',     'promos', 'Add and change rewards, partners and their offers',                          450, true, true, false),
  ('rewards.confirm',    'promos', 'Confirm rewards at the counter, or cancel one and give its points back',     460, true, true, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys k set feature = v.feature
from (values ('rewards.use', 'club_rewards'), ('partner_offers.use', 'partner_offers')) v(key, feature)
where k.key = v.key;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('points.reasons', 'rewards.use', 'partner_offers.use', 'rewards.manage', 'rewards.confirm')
on conflict (role, perm) do nothing;

-- As in 018, but what a member may hold comes from the list itself (default_member), so a later step needs no new lock.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql stable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and not exists (select 1 from public.permission_keys p where p.key = k and p.default_member) then false  -- members never get admin features
    else null
  end;
$$;

create or replace function public._perm_lock_reason(r text, k text) returns text
language sql stable set search_path = public as $$
  select case
    when r = 'developer' then 'The Developer always has every permission.'
    when k in ('news.read', 'offers.use') then 'Everyone can read News and use My offers.'
    when k = 'points.create' then 'Only the Developer and Super Admins create points.'
    when k = 'permissions.manage' then 'Only the Developer and Super Admins open the Permissions page.'
    when k = 'points.request_stock' and r = 'super_admin' then 'Super Admins create points instead.'
    when r = 'member' and k = 'points.request_stock' then 'Only admins hold top-up stock.'
    when r = 'member' and not exists (select 1 from public.permission_keys p where p.key = k and p.default_member) then 'Members never get admin features.'
    else null
  end;
$$;

-- ---------------------------------------------------------------------------
-- Reasons for giving points
-- ---------------------------------------------------------------------------
-- The reason as the list has it, or null when it isn't on the list.
create or replace function public._pt_reason(t text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select label from public.point_reasons where is_active and lower(label) = lower(public._co_line(t));
$$;

create or replace function public._pt_bad_reason() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select public._pt_err('bad_reason', 'Choose a reason from the list: '
    || (select string_agg(label, ', ' order by id) from public.point_reasons where is_active) || '.');
$$;

-- For whoever gives points or edits the list. Those that are off are only for the second.
create or replace function public.point_reasons_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  edits boolean := public.has_perm('points.reasons');
begin
  if not (edits or public.is_super_admin() or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to see the reasons.');
  end if;
  return jsonb_build_object('ok', true, 'reasons', (
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'label', label, 'usual_points', usual_points, 'on', is_active) order by id), '[]'::jsonb)
    from public.point_reasons where is_active or edits));
end;
$$;

-- Adds a reason (target null) or changes one. The history keeps the words that were used at the time.
create or replace function public.point_reason_save(target bigint, reason_label text, usual_points bigint, turn_on boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  clean text := public._co_line(reason_label);
  saved public.point_reasons;
begin
  if not public.has_perm('points.reasons') then
    return public._pt_err('not_admin', 'You don''t have permission to change the reasons.');
  end if;
  lock table public.point_reasons in share row exclusive mode;  -- one change at a time, so the last one can't be turned off by two people
  if clean is null or char_length(clean) not between 3 and 60 then
    return public._pt_err('not_valid', 'Give the reason in 3 to 60 characters.');
  elsif usual_points is not null and usual_points not between 1 and 999999999999 then
    return public._pt_err('not_valid', 'The usual points must be at least 1, or empty.');
  elsif turn_on is null then
    return public._pt_err('not_valid', 'Say whether the reason is on or off.');
  elsif exists (select 1 from public.point_reasons r where lower(r.label) = lower(clean) and r.id is distinct from target) then
    return public._pt_err('same_name', 'This reason is on the list already.');
  elsif not turn_on and not exists (select 1 from public.point_reasons r where r.is_active and r.id is distinct from target) then
    return public._pt_err('last_one', 'Keep at least one reason on, or nobody can give points.');
  end if;
  if target is null then
    if (select count(*) from public.point_reasons) >= 50 then
      return public._pt_err('too_many', 'The list can hold 50 reasons. Change an old one instead.');
    end if;
    insert into public.point_reasons (label, usual_points, is_active) values (clean, point_reason_save.usual_points, turn_on) returning * into saved;
  else
    update public.point_reasons r set label = clean, usual_points = point_reason_save.usual_points, is_active = turn_on
    where r.id = target returning * into saved;
    if not found then
      return public._pt_err('not_found', 'This reason isn''t there any more.');
    end if;
  end if;
  perform public._rw_log('reason', to_jsonb(saved) - 'created_at');
  return jsonb_build_object('ok', true, 'id', saved.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Rewards: helpers
-- ---------------------------------------------------------------------------
-- Who changed a reward, a partner or a reason, for whoever may read the points log.
create or replace function public._rw_log(what text, detail jsonb) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (auth.uid(), (select email from public.profiles where id = auth.uid()), what, jsonb_strip_nulls(detail)::text);
$$;

-- Days are the club's: Singapore time, which is also Malaysia's.
create or replace function public._rw_today() returns date
language sql stable set search_path = public, pg_temp as $$
  select (now() at time zone 'Asia/Singapore')::date;
$$;

-- A member company is a partner only while members can see that company (the rule of companies_list()).
create or replace function public._rw_partner_ok(target uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.is_active and (not p.member_company or (co.live is not null and not co.hidden and o.status = 'approved'))
                   from public.partners p left join public.companies co on co.id = p.company_id left join public.profiles o on o.id = co.owner_id
                   where p.id = target), false);
$$;

create or replace function public._rw_partner_name(target uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(co.live ->> 'name', p.name) from public.partners p left join public.companies co on co.id = p.company_id where p.id = target;
$$;

-- How many of a reward are gone, for everybody or for one member. One that ran out unused, or was cancelled, is free again.
create or replace function public._rw_taken(target uuid, who uuid default null) returns integer
language sql stable security definer set search_path = public, pg_temp as $$
  select count(*)::integer from public.reward_claims
  where reward_id = target and (who is null or member_id = who)
    and (state = 'used' or (state = 'open' and use_by >= public._rw_today()));
$$;

-- The last day of something swapped today.
create or replace function public._rw_use_by(r public.rewards) returns date
language sql stable set search_path = public, pg_temp as $$
  select least(public._rw_today() + r.valid_days, r.last_day);
$$;

-- 8 characters without 0, O, 1, I and L, so it can be read out.
create or replace function public._rw_new_code() returns text
language sql volatile set search_path = public, pg_temp as $$
  select string_agg(substr('23456789ABCDEFGHJKMNPQRSTUVWXYZ', 1 + (get_byte(b, i) % 31), 1), '')
  from (select extensions.gen_random_bytes(8) b) x, generate_series(0, 7) i;
$$;

-- What was typed or scanned ("abcd-efgh", "ACRW1.ABCDEFGH") as a code, or null.
create or replace function public._rw_code(t text) returns text
language sql immutable set search_path = public, pg_temp as $$
  select case when c ~ '^[2-9A-HJKMNP-Z]{8}$' then c end
  from (select regexp_replace(regexp_replace(upper(coalesce(t, '')), '^\s*ACRW1\.', ''), '[\s-]', '', 'g') c) x;
$$;

-- One swap, for the member who made it. 'ended': its last day has passed.
create or replace function public._rw_view(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select c.words || jsonb_build_object('id', c.id, 'code', c.code, 'points', c.points, 'swapped_at', c.swapped_at, 'use_by', c.use_by,
    'used_at', c.used_at, 'cancelled_at', c.cancelled_at, 'note', c.note,
    'state', case when c.state = 'open' and c.use_by < public._rw_today() then 'ended' else c.state end,
    'own_cancel', c.state = 'open' and c.use_by >= public._rw_today() and c.partner_id is null,
    'use_now', c.state = 'open' and c.use_by >= public._rw_today() and c.partner_id is not null);
$$;

-- 'staff' for everything, 'partner' for the owner of a member company that is a partner, else null.
create or replace function public._rw_counter() returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when public.has_perm('rewards.confirm') then 'staff'
    when public.my_role() is not null and exists (select 1 from public.partners p join public.companies co on co.id = p.company_id
                                                 where co.owner_id = auth.uid()) then 'partner' end;
$$;

create or replace function public._rw_is_mine(partner uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.partners p join public.companies co on co.id = p.company_id where p.id = partner and co.owner_id = auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- For members
-- ---------------------------------------------------------------------------
-- What can be swapped for now, and what the caller has. The second part doesn't depend on the switches.
create or replace function public.rewards_list() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  club boolean := public.has_perm('rewards.use');
  offers boolean := public.has_perm('partner_offers.use');
begin
  if public.my_role() is null then
    return public._pt_err('not_allowed', 'Rewards aren''t open to you right now.');
  end if;
  return jsonb_build_object('ok', true, 'club', club, 'partners', offers, 'counter', public._rw_counter(),
    'balance', coalesce((select balance from public.point_accounts where member_id = me), 0),
    'pin_set', exists (select 1 from public.point_pins where member_id = me and pin_hash is not null),
    'rewards', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', r.id, 'rev', r.rev, 'title', r.title, 'about', r.about, 'how_to_use', r.how_to_use, 'points', r.points,
        'partner', public._rw_partner_name(r.partner_id), 'partner_about', p.about, 'company_id', p.company_id,
        -- greatest() skips null, which would turn "no limit" into "none left".
        'left', case when r.stock is not null then greatest(0, r.stock - public._rw_taken(r.id)) end,
        'per_member', r.per_member, 'mine_left', case when r.per_member is not null then greatest(0, r.per_member - public._rw_taken(r.id, me)) end,
        'last_day', r.last_day, 'use_by', public._rw_use_by(r)) order by r.points, lower(r.title), r.id), '[]'::jsonb)
      from public.rewards r left join public.partners p on p.id = r.partner_id
      where r.is_active and (r.last_day is null or r.last_day >= public._rw_today())
        and case when r.partner_id is null then club else offers and public._rw_partner_ok(r.partner_id) end),
    'mine', (
      select coalesce(jsonb_agg(public._rw_view(c) order by c.state = 'open' and c.use_by >= public._rw_today() desc, c.swapped_at desc, c.id), '[]'::jsonb)
      from (select * from public.reward_claims where member_id = me
            order by state = 'open' and use_by >= public._rw_today() desc, swapped_at desc limit 50) c));
end;
$$;

-- For the menu: how many the caller can still use, and whether they confirm other people's.
create or replace function public.rewards_me() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('ok', true, 'counter', public._rw_counter(), 'open', case when public.my_role() is null then 0 else
    (select count(*) from public.reward_claims where member_id = auth.uid() and state = 'open' and use_by >= public._rw_today()) end);
$$;

-- Swaps points for one reward. seen_rev: the version on the member's screen, so nobody pays a price they didn't see.
create or replace function public.reward_swap(target uuid, seen_rev integer, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  pin_err text;
  r public.rewards;
  c public.reward_claims;
  bal bigint;
begin
  res := public._pt_actor_check(me);  -- also takes one request of a member at a time
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'reward_swap', jsonb_build_object('reward', target, 'rev', seen_rev));
  if res is not null then return res; end if;
  perform public._pt_sweep_own(me);  -- points of Send codes that ran out count again

  -- Lock order: the reward (so the last one can't go twice), then the balance.
  select * into r from public.rewards where id = target for update;
  if not found or not public.has_perm(case when r.partner_id is null then 'rewards.use' else 'partner_offers.use' end) then
    res := public._pt_err('not_open', 'This isn''t open right now.');
  elsif not r.is_active or r.last_day < public._rw_today() or (r.partner_id is not null and not public._rw_partner_ok(r.partner_id)) then
    res := public._pt_err('gone', 'This isn''t offered any more.');
  elsif r.rev is distinct from seen_rev then
    res := public._pt_err('changed', 'This changed while you were looking. Check it again first.');
  elsif public._rw_taken(r.id) >= r.stock then
    res := public._pt_err('none_left', 'There are none left.');
  elsif public._rw_taken(r.id, me) >= r.per_member then
    res := public._pt_err('limit', case when r.per_member = 1 then 'You''ve already had this one. It''s one for each member.'
                                        else 'You''ve already had this ' || r.per_member || ' times, the most for each member.' end);
  else
    select balance into bal from public.point_accounts where member_id = me for update;
    if bal < r.points then
      res := public._pt_err('not_enough', 'You need ' || r.points || ' points and have ' || bal || '.');
    else
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      else
        loop
          insert into public.reward_claims (code, reward_id, member_id, partner_id, words, points, use_by)
          values (public._rw_new_code(), r.id, me, r.partner_id, jsonb_strip_nulls(jsonb_build_object(
                    'title', r.title, 'about', r.about, 'how_to_use', r.how_to_use, 'partner', public._rw_partner_name(r.partner_id),
                    'partner_about', (select about from public.partners where id = r.partner_id))),
                  r.points, public._rw_use_by(r))
          on conflict (code) do nothing returning * into c;
          exit when found;
        end loop;
        bal := public._pt_post(me, -r.points, 'reward_spend', null, c.id,
                               left(r.title || coalesce(' (' || (c.words ->> 'partner') || ')', ''), 200));
        res := jsonb_build_object('ok', true, 'balance', bal, 'claim', public._rw_view(c));
      end if;
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- "Use now": the member marks a partner's offer as used, in front of the partner, who may have no login.
-- A club reward is only ever confirmed by staff.
create or replace function public.reward_use_now(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.reward_claims;
begin
  if not public._pt_member_ok(auth.uid()) then
    return public._pt_err('not_allowed', 'Your points and rewards can''t be used right now. Please contact the club.');
  end if;
  select * into c from public.reward_claims where id = target and member_id = auth.uid() for update;
  if not found then
    return public._pt_err('not_found', 'This isn''t there any more.');
  elsif c.partner_id is null then
    return public._pt_err('staff_only', 'Club staff confirm this one. Show them the code.');
  end if;
  return public._rw_use(c);
end;
$$;

-- ---------------------------------------------------------------------------
-- At the counter: staff, or the owner of the partner's member company for its own offers
-- ---------------------------------------------------------------------------
-- Why this code can't be used, or null. The caller holds the row.
create or replace function public._rw_why_not(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when c.state = 'used' then public._pt_err('used', 'Already used on ' || to_char(c.used_at at time zone 'Asia/Singapore', 'DD Mon YYYY, HH24:MI') || '.')
    when c.state = 'cancelled' then public._pt_err('cancelled', 'This was cancelled and the points were given back.')
    when c.use_by < public._rw_today() then public._pt_err('ended', 'The last day to use this was ' || to_char(c.use_by, 'DD Mon YYYY') || '.')
    when not public._pt_member_ok(c.member_id) then public._pt_err('member_blocked', 'This member can''t use rewards right now. Please ask the club.')
  end;
$$;

create or replace function public._rw_use(c public.reward_claims) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  res jsonb := public._rw_why_not(c);
begin
  if res is not null then return res; end if;
  update public.reward_claims set state = 'used', used_at = now(), used_by_email = (select email from public.profiles where id = auth.uid())
  where id = c.id returning * into c;
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c));
end;
$$;

-- What a code is, before anything happens. Staff also see whose it is; a partner doesn't.
create or replace function public.reward_code_look(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
  why jsonb;
begin
  if public._rw_counter() is null then
    return public._pt_err('not_admin', 'You don''t have permission to confirm rewards.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.reward_claims x where x.code = public._rw_code(reward_code_look.code);
  if not found or not (staff or public._rw_is_mine(c.partner_id)) then
    return public._pt_err('not_found', case when staff then 'No reward has this code. Check the 8 characters.' else 'This code isn''t for one of your offers.' end);
  end if;
  why := coalesce(public._rw_why_not(c), public._rw_not_your_own(c));
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c) || jsonb_build_object('why_not', why ->> 'message',
    'who', case when staff then public._pt_label(c.member_id) end, 'used_by', case when staff then c.used_by_email end));
end;
$$;

-- Nobody confirms or cancels their own, except a Super Admin, or a club with one person in charge would be stuck.
create or replace function public._rw_not_your_own(c public.reward_claims) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select case when c.member_id = auth.uid() and not public.is_super_admin()
    then public._pt_err('own_reward', 'This one is yours, so someone else must confirm it.') end;
$$;

create or replace function public.reward_code_use(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
begin
  if public._rw_counter() is null then
    return public._pt_err('not_admin', 'You don''t have permission to confirm rewards.');
  elsif not public._pt_rate_hit(auth.uid()) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.reward_claims x where x.code = public._rw_code(reward_code_use.code) for update;
  if not found or not (staff or public._rw_is_mine(c.partner_id)) then
    return public._pt_err('not_found', 'This code isn''t one you can confirm.');
  end if;
  return coalesce(public._rw_not_your_own(c), public._rw_use(c));
end;
$$;

-- Gives the points back. A member: their own club reward, while it can be used. Staff: any, also one that ran out
-- or was marked as used by mistake, and they say why. A partner's offer isn't the member's to cancel, because the
-- partner may have given the discount already.
create or replace function public.reward_cancel(target uuid, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.reward_claims;
  staff boolean := public.has_perm('rewards.confirm');
  why text := public._co_line(reason);
  res jsonb;
  bal bigint;
begin
  select * into c from public.reward_claims where id = target for update;
  if not found or c.member_id is null or not (staff or c.member_id = me) then
    return public._pt_err('not_found', 'This isn''t there any more.');
  elsif c.state = 'cancelled' then
    return public._rw_why_not(c);
  end if;
  if c.member_id = me and c.partner_id is null and c.state = 'open' and c.use_by >= public._rw_today() then
    res := public._pt_actor_check(me);
    if res is not null then return res; end if;
  elsif not staff then
    return public._pt_err('staff_only', 'Please ask the club to cancel this one.');
  else
    res := public._rw_not_your_own(c);
    if res is not null then return res; end if;
    if why is null or char_length(why) not between 3 and 100 then
      return public._pt_err('bad_reason', 'Say why, so the member can read it (3 to 100 characters).');
    end if;
  end if;
  perform 1 from public.point_accounts where member_id = c.member_id for update;
  update public.reward_claims set state = 'cancelled', cancelled_at = now(), note = why,
    cancelled_by_email = (select email from public.profiles where id = me) where id = c.id returning * into c;
  bal := public._pt_post(c.member_id, c.points, 'reward_return', null, c.id, left((c.words ->> 'title') || coalesce(': ' || why, ''), 200));
  return jsonb_build_object('ok', true, 'claim', public._rw_view(c)) || case when c.member_id = me then jsonb_build_object('balance', bal) else '{}' end;
end;
$$;

-- The newest swaps. Staff: all, or those that fit a code, a title, a name or a Card ID. A partner: only what was used with
-- them, without names or codes.
create or replace function public.reward_claims_recent(find text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  part text := lower(public._co_line(find));
  as_who text := public._rw_counter();
begin
  if as_who is null then
    return public._pt_err('not_admin', 'You don''t have permission to see this.');
  elsif as_who = 'partner' then
    return jsonb_build_object('ok', true, 'claims', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.words ->> 'title', 'points', c.points, 'state', c.state, 'used_at', c.used_at) order by c.used_at desc), '[]'::jsonb)
      from (select * from public.reward_claims where state = 'used' and public._rw_is_mine(partner_id) order by used_at desc limit 50) c));
  end if;
  return jsonb_build_object('ok', true, 'claims', (
    select coalesce(jsonb_agg(public._rw_view(c) || jsonb_build_object('who', coalesce(public._pt_label(c.member_id), 'Deleted account'),
      'me', c.member_id = auth.uid(), 'used_by', c.used_by_email, 'cancelled_by', c.cancelled_by_email) order by c.swapped_at desc, c.id), '[]'::jsonb)
    from (select x.* from public.reward_claims x left join public.profiles p on p.id = x.member_id
          where part is null or x.code = public._rw_code(part) or strpos(lower(p.name), part) > 0 or strpos(lower(x.words ->> 'title'), part) > 0
             or lpad(p.member_no::text, 8, '0') = lpad(part, 8, '0')
          order by x.swapped_at desc limit 50) c));
end;
$$;

-- ---------------------------------------------------------------------------
-- For staff who set the rewards. These work while the switches are off.
-- ---------------------------------------------------------------------------
create or replace function public.rewards_manage() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change rewards.');
  end if;
  return jsonb_build_object('ok', true, 'today', public._rw_today(),
    'rewards', (
      select coalesce(jsonb_agg(to_jsonb(r) - 'created_at' || jsonb_build_object(
        'used', (select count(*) from public.reward_claims c where c.reward_id = r.id and c.state = 'used'),
        'open', (select count(*) from public.reward_claims c where c.reward_id = r.id and c.state = 'open' and c.use_by >= public._rw_today()))
        order by not r.is_active, lower(r.title), r.id), '[]'::jsonb) from public.rewards r),
    'partners', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', public._rw_partner_name(p.id), 'about', p.about, 'company_id', p.company_id,
        'member_company', p.member_company, 'is_active', p.is_active, 'on_view', public._rw_partner_ok(p.id)) order by not p.is_active, lower(p.name), p.id), '[]'::jsonb)
      from public.partners p),
    -- Member companies that aren't partners yet.
    'companies', (
      select coalesce(jsonb_agg(jsonb_build_object('id', co.id, 'name', co.live ->> 'name') order by lower(co.live ->> 'name'), co.id), '[]'::jsonb)
      from public.companies co join public.profiles o on o.id = co.owner_id
      where co.live is not null and not co.hidden and o.status = 'approved' and not exists (select 1 from public.partners p where p.company_id = co.id)));
end;
$$;

-- Adding a partner is the club's approval. content: name, about, company_id (only when adding), is_active.
create or replace function public.partner_save(target uuid, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  p public.partners;
  v_name text := public._co_line(content ->> 'name');
  v_about text := public._co_text(content ->> 'about');
  v_company uuid;
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change partners.');
  end if;
  lock table public.partners in share row exclusive mode;  -- one change at a time, so a double tap can't add a partner twice
  if target is not null then
    select * into p from public.partners where id = target;
    if not found then return public._pt_err('not_found', 'This partner isn''t there any more.'); end if;
    v_company := p.company_id;
    if p.member_company then v_name := public._rw_partner_name(p.id); end if;
  elsif coalesce(content ->> 'company_id', '') <> '' then
    select co.id, co.live ->> 'name' into v_company, v_name from public.companies co join public.profiles o on o.id = co.owner_id
    where co.id::text = content ->> 'company_id' and co.live is not null and not co.hidden and o.status = 'approved';
    if not found then return public._pt_err('not_found', 'This company isn''t on the list of member companies.'); end if;
  end if;
  if v_name is null or char_length(v_name) not between 2 and 80 then
    return public._pt_err('not_valid', 'Give the partner''s name (2 to 80 characters).');
  elsif char_length(v_about) > 300 then
    return public._pt_err('not_valid', 'Keep where to find the partner to 300 characters.');
  elsif jsonb_typeof(content -> 'is_active') is distinct from 'boolean' then
    return public._pt_err('not_valid', 'Say whether the partner is on or off.');
  elsif exists (select 1 from public.partners x where x.id is distinct from target and (lower(public._rw_partner_name(x.id)) = lower(v_name) or x.company_id = v_company)) then
    return public._pt_err('same_name', 'This partner is on the list already.');
  end if;
  if target is null then
    insert into public.partners (name, about, member_company, company_id, is_active)
    values (v_name, v_about, v_company is not null, v_company, (content -> 'is_active')::boolean) returning * into p;
  else
    update public.partners set name = v_name, about = v_about, is_active = (content -> 'is_active')::boolean where id = target returning * into p;
  end if;
  perform public._rw_log('partner', to_jsonb(p) - 'created_at');
  return jsonb_build_object('ok', true, 'id', p.id);
end;
$$;

-- A whole number inside a range; empty is null. ok says whether it was one of the two.
create or replace function public._rw_int(t text, low integer, high integer, out n integer, out ok boolean)
language plpgsql immutable set search_path = public, pg_temp as $$
begin
  ok := true;
  if coalesce(btrim(t), '') = '' then return; end if;
  if btrim(t) !~ '^[0-9]{1,9}$' then ok := false; return; end if;
  n := btrim(t)::integer;
  ok := n between low and high;
end;
$$;

-- Adds a reward (target null) or changes one. partner_id counts only when adding. What members already have stays as it was.
create or replace function public.reward_save(target uuid, seen_rev integer, content jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r public.rewards;
  v public.rewards;
  problem text;
  x record;
begin
  if not public.has_perm('rewards.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to change rewards.');
  end if;
  if target is not null then
    select * into r from public.rewards where id = target for update;
    if not found then
      return public._pt_err('not_found', 'This reward isn''t there any more.');
    elsif r.rev is distinct from seen_rev then
      return public._pt_err('changed', 'Somebody else changed this meanwhile. Check the new version first.');
    end if;
    v.partner_id := r.partner_id;
  else
    lock table public.rewards in share row exclusive mode;  -- a double tap can't add it twice
    if coalesce(content ->> 'partner_id', '') <> '' then
      select id into v.partner_id from public.partners where id::text = content ->> 'partner_id';
      if not found then return public._pt_err('not_found', 'Choose a partner from the list.'); end if;
    end if;
  end if;

  v.title := public._co_line(content ->> 'title');
  v.about := public._co_text(content ->> 'about');
  v.how_to_use := public._co_text(content ->> 'how_to_use');
  if v.title is null or char_length(v.title) not between 2 and 80 then problem := 'Give it a name (2 to 80 characters).';
  elsif char_length(v.about) > 1000 then problem := 'Keep the description to 1,000 characters.';
  elsif char_length(v.how_to_use) > 300 then problem := 'Keep "How to use it" to 300 characters.';
  elsif jsonb_typeof(content -> 'is_active') is distinct from 'boolean' then problem := 'Say whether it is on or off.';
  end if;
  if problem is not null then return public._pt_err('not_valid', problem); end if;
  v.is_active := (content -> 'is_active')::boolean;

  select * into x from public._rw_int(content ->> 'points', 1, 999999999);
  if not x.ok or x.n is null then return public._pt_err('not_valid', 'Give the points it takes, a whole number from 1.'); end if;
  v.points := x.n;
  select * into x from public._rw_int(content ->> 'stock', 0, 1000000);
  if not x.ok then return public._pt_err('not_valid', 'How many there are: a whole number, or empty for no limit.'); end if;
  v.stock := x.n;
  select * into x from public._rw_int(content ->> 'per_member', 1, 1000);
  if not x.ok then return public._pt_err('not_valid', 'How many for each member: from 1, or empty for no limit.'); end if;
  v.per_member := x.n;
  select * into x from public._rw_int(content ->> 'valid_days', 1, 365);
  if not x.ok or x.n is null then return public._pt_err('not_valid', 'Give the days to use it, from 1 to 365.'); end if;
  v.valid_days := x.n;
  begin
    v.last_day := nullif(btrim(content ->> 'last_day'), '')::date;
  exception when others then
    return public._pt_err('not_valid', 'Check the last day.');
  end;
  if v.is_active and v.last_day < public._rw_today() then
    return public._pt_err('not_valid', 'The last day has passed. Choose a later one, or turn it off.');
  elsif exists (select 1 from public.rewards o where o.is_active and v.is_active and o.id is distinct from target
                and o.partner_id is not distinct from v.partner_id and lower(o.title) = lower(v.title)) then
    return public._pt_err('same_name', 'There is one with this name already.');
  end if;

  if target is null then
    insert into public.rewards (partner_id, title, about, how_to_use, points, stock, per_member, valid_days, last_day, is_active)
    values (v.partner_id, v.title, v.about, v.how_to_use, v.points, v.stock, v.per_member, v.valid_days, v.last_day, v.is_active) returning * into r;
  else
    update public.rewards set title = v.title, about = v.about, how_to_use = v.how_to_use, points = v.points, stock = v.stock,
      per_member = v.per_member, valid_days = v.valid_days, last_day = v.last_day, is_active = v.is_active, rev = rev + 1
    where id = target returning * into r;
  end if;
  perform public._rw_log('reward', to_jsonb(r) - 'created_at');
  return jsonb_build_object('ok', true, 'id', r.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- The points functions of 014, changed: a reason from the list when points are given, and points used up in the check
-- ---------------------------------------------------------------------------
-- points_topup_pay gets one more argument, so the version without it goes.
drop function if exists public.points_topup_pay(text, text, uuid);
create or replace function public.points_topup_pay(code text, pin text, idem_key uuid, reason text default null)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  cid uuid;
  c public.point_codes;
  bal bigint;
  left_stock bigint;
  why text;
begin
  if not (sa or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to top up.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'topup',
           jsonb_build_object('code', cid) || case when reason is null then '{}'::jsonb else jsonb_build_object('reason', reason) end);
  if res is not null then return res; end if;

  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    -- Lock order: the code, then both accounts in id order (as in points_pay).
    select * into c from public.point_codes where id = cid for update;
    if c.kind not in ('request', 'stock_request') then
      res := public._pt_err('wrong_kind', 'This is a Send code. Use Collect instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t top up yourself.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    elsif c.kind = 'stock_request' and not sa then
      res := public._pt_err('super_admin_only', 'Only the Super Admin can give top-up stock.');
    elsif c.kind = 'request' and reason is not null and public._pt_reason(reason) is null then
      res := public._pt_bad_reason();
    else
      perform 1 from public.point_accounts where member_id in (me, c.creator_id)
      order by member_id for update;
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      elsif c.kind = 'stock_request' and not public._pt_stock_holder_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t hold top-up stock.');
      elsif c.kind = 'request' and not public._pt_member_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t receive points right now.');
      elsif c.kind = 'request' and not sa
            and (select stock from public.point_accounts where member_id = me) < c.amount then
        res := public._pt_err('not_enough_stock',
                 'Your top-up stock is ' || (select stock from public.point_accounts where member_id = me)
                 || ' points. Ask the Super Admin for more.');
      else
        -- An app from before 0.6.0 can't send a reason. That is saved as such, so top-ups go on until everybody has the new one.
        why := coalesce(public._pt_reason(reason), 'No reason chosen (older app)') || coalesce(' · ' || c.note, '');
        if c.kind = 'stock_request' then
          bal := public._pt_post_stock(c.creator_id, c.amount, 'stock_issue', me, c.id, c.note);
        elsif sa then
          bal := public._pt_post(c.creator_id, c.amount, 'admin_issue', me, c.id, why);
        else
          left_stock := public._pt_post_stock(me, -c.amount, 'topup_out', c.creator_id, c.id, why);
          bal := public._pt_post(c.creator_id, c.amount, 'topup_in', me, c.id, why);
        end if;
        update public.point_codes
        set status = 'used', used_by = me, used_by_label = public._pt_label(me),
            used_at = now(), closed_at = now()
        where id = c.id;
        res := jsonb_build_object('ok', true, 'amount', c.amount,
                                  'other', public._pt_label(c.creator_id),
                                  'created', sa,
                                  'stock', (select stock from public.point_accounts where member_id = me));
      end if;
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$function$;

create or replace function public.points_admin_adjust(target uuid, amount bigint, reason text, pin text, idem_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  bal bigint;
  my_stock bigint;
  given bigint;
  -- Given points carry the reason as the list has it; points taken back carry the words typed.
  why text := case when amount > 0 then public._pt_reason(reason) else trim(reason) end;
begin
  if not (sa or public.has_perm('points.topup') or public.has_perm('points.take_back')) then
    return public._pt_err('not_admin', 'You don''t have permission to add or remove points.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  res := public._pt_idem_begin(me, idem_key, 'admin_adjust',
           jsonb_build_object('target', target, 'amount', amount, 'reason', reason));
  if res is not null then return res; end if;

  if target is null or not exists (select 1 from public.point_accounts where member_id = target) then
    res := public._pt_err('not_found', 'Member not found.');
  elsif target = me then
    res := public._pt_err('self', 'Another admin must change your own points.');
  elsif amount is null or amount = 0 or abs(amount) > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount other than 0.');
  elsif amount > 0 and not sa and not public.has_perm('points.topup') then
    res := public._pt_err('not_admin', 'You don''t have permission to top up.');
  elsif amount < 0 and not sa and not public.has_perm('points.take_back') then
    res := public._pt_err('not_admin', 'You don''t have permission to take points back.');
  elsif amount > 0 and public._pt_reason(reason) is null then
    res := public._pt_bad_reason();
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    perform 1 from public.point_accounts where member_id in (me, target) order by member_id for update;
    pin_err := public._pt_check_pin(me, pin);
    select balance into bal from public.point_accounts where member_id = target;
    select stock into my_stock from public.point_accounts where member_id = me;
    select coalesce(sum(l.amount), 0) into given from public.point_ledger l
    where l.member_id = target and l.account = 'points' and l.counterparty_id = me
      and l.kind in ('topup_in', 'topup_reverse');
    if pin_err is not null then
      res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
    elsif amount < 0 and bal < -amount then
      res := public._pt_err('not_enough', 'This member only has ' || bal || ' points.');
    elsif amount < 0 and not sa and given < -amount then
      -- An admin can only take back what they themselves topped up to this member,
      -- so removing points can't be used to fill their stock from other members.
      res := public._pt_err('not_yours', 'You can take back at most the ' || given
               || ' points you topped up to this member. The Super Admin can remove more.');
    elsif amount > 0 and not sa and my_stock < amount then
      res := public._pt_err('not_enough_stock',
               'Your top-up stock is ' || my_stock || ' points. Ask the Super Admin for more.');
    elsif sa then
      bal := public._pt_post(target, amount,
               case when amount > 0 then 'admin_issue' else 'admin_remove' end,
               null, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'created', amount > 0);
    elsif amount > 0 then
      my_stock := public._pt_post_stock(me, -amount, 'topup_out', target, null, why);
      bal := public._pt_post(target, amount, 'topup_in', me, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    else
      bal := public._pt_post(target, amount, 'topup_reverse', me, null, why);
      my_stock := public._pt_post_stock(me, -amount, 'topup_return', target, null, why);
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$function$;

create or replace function public.points_admin_audit()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  issued bigint;
  by_sa bigint;
  by_each jsonb;
  balances bigint;
  stocks bigint;
  held bigint;
  spent bigint;      -- used up in swaps, less what was given back
  in_swaps bigint;   -- the same, from the swaps themselves
  bad jsonb;
begin
  if not public.has_perm('points.audit') then
    return public._pt_err('not_admin', 'You don''t have permission to run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  select coalesce(sum(l.amount), 0) into by_sa from public.point_ledger l
  join public.profiles p on p.id = l.actor_id and p.is_super_admin
  where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  -- Who created how much (each Super Admin, and points made with no one logged in).
  select coalesce(jsonb_agg(jsonb_build_object('who', x.who, 'amount', x.amt) order by x.amt desc), '[]'::jsonb)
  into by_each
  from (select case when l.actor_id is null then 'Set up in Supabase' else public._pt_label(l.actor_id) end as who,
               sum(l.amount) as amt
        from public.point_ledger l
        where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue')
        group by 1) x;
  select coalesce(sum(balance), 0), coalesce(sum(stock), 0) into balances, stocks from public.point_accounts;
  select coalesce(sum(amount), 0) into held from public.point_codes where kind = 'gift' and status = 'open';
  select coalesce(-sum(amount), 0) into spent from public.point_ledger where kind in ('reward_spend', 'reward_return');
  select coalesce(sum(points), 0) into in_swaps from public.reward_claims where state <> 'cancelled';
  select coalesce(jsonb_agg(jsonb_build_object('member', public._pt_label(x.member_id),
                                               'balance', x.balance, 'history', x.hist,
                                               'stock', x.stock, 'stock_history', x.shist)), '[]'::jsonb)
  into bad
  from (select a.member_id, a.balance, a.stock,
               coalesce(sum(l.amount) filter (where l.account = 'points'), 0) as hist,
               coalesce(sum(l.amount) filter (where l.account = 'stock'), 0) as shist
        from public.point_accounts a
        left join public.point_ledger l on l.member_id = a.member_id
        group by a.member_id, a.balance, a.stock
        having a.balance <> coalesce(sum(l.amount) filter (where l.account = 'points'), 0)
            or a.stock <> coalesce(sum(l.amount) filter (where l.account = 'stock'), 0)) x;
  return jsonb_build_object(
    'ok', true,
    'balanced', issued = balances + stocks + held + spent and spent = in_swaps and jsonb_array_length(bad) = 0,
    'issued', issued, 'created_by_super_admin', by_sa, 'created_by', by_each,
    'balances', balances, 'stock', stocks, 'held_in_codes', held, 'used_up', spent,
    'mismatched_members', bad,
    'checked_at', now());
end;
$function$;

-- As in 014, with a where. Without it Supabase's API refuses the update, so "Pause all transfers" and the limits did nothing.
create or replace function public.points_admin_set_settings(changes jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  me uuid := auth.uid();
  k text;
  allowed text[] := array['transfers_enabled', 'max_per_transfer', 'daily_send_limit', 'request_minutes',
                          'gift_minutes', 'max_open_codes', 'actions_per_minute', 'pin_max_tries',
                          'pin_lock_minutes'];
begin
  if not (public.has_perm('points.limits') or public.has_perm('points.pause')) then
    return public._pt_err('not_admin', 'You don''t have permission to change point settings.');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'object' then
    return public._pt_err('bad_settings', 'No settings given.');
  end if;
  if not public.has_perm('points.limits') and changes <> '{"transfers_enabled": false}'::jsonb then
    return public._pt_err('super_admin_only',
             'You can switch transfers off. Changing points limits needs that permission.');
  end if;
  for k in select jsonb_object_keys(changes) loop
    if not k = any (allowed) then
      return public._pt_err('bad_settings', 'Unknown setting: ' || k);
    end if;
  end loop;
  begin
    update public.point_settings set
      transfers_enabled  = coalesce((changes ->> 'transfers_enabled')::boolean, transfers_enabled),
      max_per_transfer   = coalesce((changes ->> 'max_per_transfer')::bigint, max_per_transfer),
      daily_send_limit   = coalesce((changes ->> 'daily_send_limit')::bigint, daily_send_limit),
      request_minutes    = coalesce((changes ->> 'request_minutes')::integer, request_minutes),
      gift_minutes       = coalesce((changes ->> 'gift_minutes')::integer, gift_minutes),
      max_open_codes     = coalesce((changes ->> 'max_open_codes')::integer, max_open_codes),
      actions_per_minute = coalesce((changes ->> 'actions_per_minute')::integer, actions_per_minute),
      pin_max_tries      = coalesce((changes ->> 'pin_max_tries')::integer, pin_max_tries),
      pin_lock_minutes   = coalesce((changes ->> 'pin_lock_minutes')::integer, pin_lock_minutes),
      updated_at = now(),
      updated_by_email = (select email from public.profiles where id = me)
    where id;
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    return public._pt_err('bad_settings', 'A setting is outside its allowed range.');
  end;
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (me, (select email from public.profiles where id = me), 'settings', changes::text);
  return jsonb_build_object('ok', true);
end;
$function$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._perm_lock(text, text)', 'public._perm_lock_reason(text, text)', 'public._pt_reason(text)', 'public._pt_bad_reason()',
    'public._rw_log(text, jsonb)', 'public._rw_today()', 'public._rw_partner_ok(uuid)', 'public._rw_partner_name(uuid)',
    'public._rw_taken(uuid, uuid)', 'public._rw_use_by(public.rewards)', 'public._rw_new_code()', 'public._rw_code(text)',
    'public._rw_view(public.reward_claims)', 'public._rw_counter()', 'public._rw_is_mine(uuid)', 'public._rw_why_not(public.reward_claims)',
    'public._rw_use(public.reward_claims)', 'public._rw_not_your_own(public.reward_claims)',
    'public._rw_int(text, integer, integer)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.point_reasons_list()', 'public.point_reason_save(bigint, text, bigint, boolean)', 'public.rewards_list()', 'public.rewards_me()',
    'public.reward_swap(uuid, integer, text, uuid)', 'public.reward_use_now(uuid)', 'public.reward_code_look(text)', 'public.reward_code_use(text)',
    'public.reward_cancel(uuid, text)', 'public.reward_claims_recent(text)', 'public.rewards_manage()', 'public.partner_save(uuid, jsonb)',
    'public.reward_save(uuid, integer, jsonb)', 'public.points_topup_pay(text, text, uuid, text)',
    'public.points_admin_adjust(uuid, bigint, text, text, uuid)', 'public.points_admin_audit()',
    'public.points_admin_set_settings(jsonb)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'members may hold the permissions' as what,
  case when public._perm_lock('member', 'rewards.use') is null and public._perm_lock('member', 'partner_offers.use') is null
        and public._perm_lock('member', 'rewards.confirm') is false then 'OK' else 'RUN 019 AGAIN' end as result
union all select 'nobody reads the tables directly', case when not has_table_privilege('authenticated', 'public.reward_claims', 'select')
  and not has_table_privilege('anon', 'public.rewards', 'select') then 'OK' else 'RUN 019 AGAIN' end
union all select 'points are given for a reason from the list', case when pg_get_functiondef('public.points_admin_adjust(uuid, bigint, text, text, uuid)'::regprocedure) like '%_pt_bad_reason%'
  and to_regprocedure('public.points_topup_pay(text, text, uuid)') is null then 'OK' else 'RUN 019 AGAIN' end
union all select 'the points check counts used points', case when pg_get_functiondef('public.points_admin_audit()'::regprocedure) like '%reward_spend%' then 'OK' else 'RUN 019 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key in ('club_rewards', 'partner_offers');

-- =====================================================================
-- AnchorClub — introductions between members, and deal records
-- (run once in Supabase -> SQL Editor, AFTER 019). Safe to re-run: introductions, deals,
-- the switches and the permissions somebody set are kept.
--
-- The club keeps a record of who brought whom together and of the deals that came from it. It
-- signs nothing, takes no payment and is no party to any contract. No points are given for an
-- introduction or a deal. docs/introductions-deals.md has the choices and the reasons.
--
-- * introductions       one row for each: who started it, why, and where it stands.
-- * introduction_sides  the two members in it: their answer, and the contact details they typed
--                       at their own yes. The other one gets those only after BOTH said yes. They
--                       are wiped when it is over, and go with the member's account.
-- * deals               what the two agreed, always from an introduction where both said yes. The
--                       other member confirms it. Staff add the commission by the club's own
--                       agreement, for an invoice made outside the app.
-- * deal_changes        every version and every step of a deal. Lines are only added.
-- * Amounts are exact decimals (numeric). They travel as text and are never rounded.
-- * Only the two members of a deal and staff with deals.manage see it. Not the member who
--   introduced them, and not staff who only see introductions.
-- * The tables are closed. Everything goes through the functions below.
-- * Two switches, introductions and deal_records. Off stops new ones only.
--
-- After re-running 014 or 018, run 019 again: they put back a lock that doesn't know the
-- permissions below. The check at the end says so.
-- =====================================================================

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.introductions (
  id          uuid primary key default gen_random_uuid(),
  kind        text not null check (kind in ('club', 'member', 'asked')),  -- by staff, by a member for two others, or a member for themselves
  starter_id  uuid references public.profiles (id) on delete set null,
  why         text not null check (char_length(why) between 5 and 500),
  state       text not null default 'open' check (state in ('open', 'met', 'over')),
  answer_by   date not null,                      -- still 'open' after this day counts as over: see _in_state()
  created_at  timestamptz not null default now(),
  met_at      timestamptz,                        -- when the second one said yes
  over_at     timestamptz,
  over_how    text check (over_how in ('no', 'withdrawn', 'ended', 'stopped')),
  over_by     uuid references public.profiles (id) on delete set null,
  note        text check (char_length(note) <= 200),  -- why staff stopped it
  request_key uuid not null,                      -- the same key again is the same request, not a second one
  constraint introductions_once unique (starter_id, request_key),
  constraint introductions_fits check ((state = 'over') = (over_how is not null) and (over_how is null) = (over_at is null)
    and (state <> 'met' or met_at is not null) and (state <> 'open' or met_at is null))
);
create index if not exists introductions_newest on public.introductions (created_at desc);

create table if not exists public.introduction_sides (
  introduction_id uuid not null references public.introductions (id) on delete cascade,
  n           smallint not null check (n in (1, 2)),
  member_id   uuid not null references public.profiles (id) on delete cascade,
  label       text not null,                      -- what the others see before both said yes
  company_id  uuid references public.companies (id) on delete set null,
  answer      text check (answer in ('yes', 'no')),
  answered_at timestamptz,
  contact     jsonb,                              -- phone, whatsapp, email: only what this member typed for this introduction
  thanked_at  timestamptz,
  thanks      text check (char_length(thanks) <= 200),
  primary key (introduction_id, n),
  constraint introduction_sides_two unique (introduction_id, member_id)
);
create index if not exists introduction_sides_member on public.introduction_sides (member_id);

-- A new currency is one row here. decimals: how many the money has (yen have none).
create table if not exists public.deal_currencies (
  code     text primary key check (code ~ '^[A-Z]{3}$'),
  label    text not null,
  decimals smallint not null check (decimals between 0 and 3),
  sort     integer not null
);
insert into public.deal_currencies (code, label, decimals, sort) values
  ('SGD', 'Singapore dollar', 2, 10), ('MYR', 'Malaysian ringgit', 2, 20), ('USD', 'US dollar', 2, 30), ('EUR', 'Euro', 2, 40),
  ('GBP', 'British pound', 2, 50), ('AUD', 'Australian dollar', 2, 60), ('BND', 'Brunei dollar', 2, 70), ('CNY', 'Chinese yuan', 2, 80),
  ('HKD', 'Hong Kong dollar', 2, 90), ('IDR', 'Indonesian rupiah', 2, 100), ('INR', 'Indian rupee', 2, 110), ('JPY', 'Japanese yen', 0, 120),
  ('KRW', 'Korean won', 0, 130), ('PHP', 'Philippine peso', 2, 140), ('THB', 'Thai baht', 2, 150), ('TWD', 'Taiwan dollar', 2, 160),
  ('VND', 'Vietnamese dong', 0, 170), ('AED', 'UAE dirham', 2, 180)
on conflict (code) do nothing;

create table if not exists public.deals (
  id              uuid primary key default gen_random_uuid(),
  no              bigint generated always as identity unique,   -- the number people use: D-000012
  introduction_id uuid not null references public.introductions (id),
  -- The two members, in the order of the introduction. The names stay when an account is deleted: the club's books need them.
  member1         uuid references public.profiles (id) on delete set null,
  member2         uuid references public.profiles (id) on delete set null,
  name1           text not null,
  name2           text not null,
  card1           bigint,
  card2           bigint,
  what            text not null check (char_length(what) between 3 and 120),
  amount          numeric not null check (amount > 0 and amount < 1000000000000000),
  currency        text not null references public.deal_currencies (code),
  day             date not null,
  seller          smallint not null check (seller in (1, 2)),   -- who provided it and is paid by the other
  ok1             boolean not null default false,
  ok2             boolean not null default false,
  state           text not null default 'waiting' check (state in ('waiting', 'wrong', 'confirmed', 'cancelled')),
  settled         boolean not null default false,               -- confirmed by the club without both members
  note            text check (char_length(note) <= 200),        -- why it is wrong, cancelled or settled
  rev             integer not null default 1,                   -- goes up with every change, so nobody confirms what they didn't see
  created_by      uuid references public.profiles (id) on delete set null,
  created_side    smallint check (created_side in (1, 2)),      -- null: the club
  created_at      timestamptz not null default now(),
  confirmed_at    timestamptz,
  request_key     uuid not null,
  -- For staff only.
  commission      numeric check (commission >= 0),              -- null: not decided. 0: none
  commission_from smallint check (commission_from in (1, 2)),
  commission_basis text check (char_length(commission_basis) <= 200),
  invoice_no      text check (char_length(invoice_no) <= 40),
  invoiced_on     date,
  constraint deals_once unique (created_by, request_key),
  constraint deals_confirmed  check ((state = 'confirmed') = (confirmed_at is not null) and (state <> 'confirmed' or settled or (ok1 and ok2))),
  constraint deals_commission check (commission is null or (state = 'confirmed' and commission <= amount and (commission = 0 or commission_from is not null))),
  constraint deals_invoiced   check (invoiced_on is null or (commission > 0))
);
create index if not exists deals_introduction on public.deals (introduction_id);
create index if not exists deals_member1 on public.deals (member1);
create index if not exists deals_member2 on public.deals (member2);
create index if not exists deals_day on public.deals (day desc);

create table if not exists public.deal_changes (
  id       bigint generated always as identity primary key,
  deal_id  uuid not null references public.deals (id),
  at       timestamptz not null default now(),
  side     smallint,                               -- which of the two did it; null: the club
  by_email text,                                   -- only for the club's own steps
  action   text not null check (action in ('recorded', 'corrected', 'confirmed', 'wrong', 'cancelled', 'settled', 'commission', 'invoiced', 'not_invoiced')),
  terms    jsonb,                                  -- the deal, or the commission, as it was from then on
  note     text
);
create index if not exists deal_changes_deal on public.deal_changes (deal_id, id);

do $$
declare t text;
begin
  foreach t in array array['introductions', 'introduction_sides', 'deal_currencies', 'deals', 'deal_changes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- The switches and the permissions
-- ---------------------------------------------------------------------------
insert into public.features (key, label, about, sort) values
  ('introductions', 'Introductions', 'Nobody can start an introduction or say yes to one. Members who have met still see each other''s details.', 70),
  ('deal_records',  'Deal records',  'Members can''t record new deals. Old records are kept and can still be confirmed or corrected.', 80)
on conflict (key) do update set label = excluded.label, about = excluded.about, sort = excluded.sort;

-- They go with the group companies, so the list of groups (018) stays as it is.
insert into public.permission_keys (key, grp, label, sort, default_super_admin, default_admin, default_member) values
  ('introductions.use',    'companies', 'Introduce two members, or ask to be introduced',                       370, true, true,  true),
  ('introductions.manage', 'companies', 'See every introduction, introduce members for the club, or stop one',  380, true, true,  false),
  ('deals.use',            'companies', 'Record a deal with a member they were introduced to',                  390, true, true,  true),
  ('deals.manage',         'companies', 'See every deal and its amount, and note commission and invoices',      400, true, false, false)
on conflict (key) do update set grp = excluded.grp, label = excluded.label, sort = excluded.sort,
  default_super_admin = excluded.default_super_admin, default_admin = excluded.default_admin,
  default_member = excluded.default_member;
update public.permission_keys k set feature = v.feature
from (values ('introductions.use', 'introductions'), ('deals.use', 'deal_records')) v(key, feature)
where k.key = v.key;
insert into public.role_permissions (role, perm, granted)
select r.role, k.key, case r.role when 'super_admin' then k.default_super_admin when 'admin' then k.default_admin else k.default_member end
from public.permission_keys k cross join (values ('super_admin'), ('admin'), ('member')) r(role)
where k.key in ('introductions.use', 'introductions.manage', 'deals.use', 'deals.manage')
on conflict (role, perm) do nothing;

-- ---------------------------------------------------------------------------
-- Introductions: helpers
-- ---------------------------------------------------------------------------
-- The caller, when they are an approved member with a password of their own. After an admin reset, somebody else knows the
-- temporary one, so contact details and amounts wait until they have chosen a new one.
create or replace function public._in_me() returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select id from public.profiles where id = auth.uid() and status = 'approved' and not coalesce(must_change_password, false);
$$;

create or replace function public._in_off(what text) returns jsonb
language sql immutable set search_path = public, pg_temp as $$
  select public._pt_err('not_allowed', what || ' aren''t open to you right now.');
$$;

-- Where it stands today: also over when nobody answered in time, or when one of the two left the club before both said yes.
create or replace function public._in_state(i public.introductions) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select case when i.state = 'open' and (i.answer_by < public._rw_today()
      or (select count(*) from public.introduction_sides s where s.introduction_id = i.id) < 2) then 'over' else i.state end;
$$;

-- What a member shares at their yes. Only what they typed; at least one way to reach them.
create or replace function public._in_contact(c jsonb, out clean jsonb, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v_phone text := public._co_line(c ->> 'phone');
  v_whatsapp text := public._co_line(c ->> 'whatsapp');
  v_email text := public._co_line(c ->> 'email');
begin
  if v_phone is not null and public._co_phone(v_phone) is null then
    problem := 'Check the phone number. Start with + and the country code, like +65 8123 4567.';
  elsif v_whatsapp is not null and public._co_phone(v_whatsapp) is null then
    problem := 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.';
  elsif v_email is not null and (char_length(v_email) > 254 or v_email !~* '^[a-z0-9._+''-]+@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$') then
    problem := 'Check the email address.';
  elsif coalesce(v_phone, v_whatsapp, v_email) is null then
    problem := 'Give at least one way to reach you: phone, WhatsApp or email.';
  else
    clean := jsonb_strip_nulls(jsonb_build_object('phone', public._co_phone(v_phone), 'whatsapp', public._co_phone(v_whatsapp), 'email', v_email));
  end if;
end;
$$;

-- Does a text give away an email address or a phone number? Dates and years are not one.
create or replace function public._in_tells(t text) returns boolean
language sql immutable set search_path = public, pg_temp as $$
  select t ~* '[a-z0-9._%+-]+@[a-z0-9-]+\.[a-z]'
    or regexp_replace(t, '\m([0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}|[0-9]{1,2}[-/.][0-9]{1,2}[-/.][0-9]{2,4}|(19|20)[0-9]{2} ?[-/] ?(19|20)[0-9]{2})\M', ' x ', 'g')
       ~ '[0-9]([ ().-]{0,2}[0-9]){7,}';
$$;

-- The member meant by {"company": id} or {"card": "12", "name": "Amy Tan"}. The name is asked so that a wrong number never
-- reaches a stranger, and so that numbers can't be tried one after another to read names. Two of their names are enough (one,
-- when they have only one), and only the words typed are shown to the others.
create or replace function public._in_who(w jsonb, out member uuid, out label text, out company uuid, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  card text := regexp_replace(coalesce(w ->> 'card', ''), '\s', '', 'g');
  typed text[] := regexp_split_to_array(lower(public._co_line(w ->> 'name')), ' ');
begin
  if coalesce(w ->> 'company', '') <> '' then
    if public.has_perm('companies.use') then
      select co.id, co.owner_id, co.live ->> 'name' into company, member, label
      from public.companies co join public.profiles p on p.id = co.owner_id
      where co.id::text = w ->> 'company' and co.live is not null and not co.hidden and p.status = 'approved';
    end if;
    if member is null then problem := 'This company isn''t listed any more.'; end if;
    return;
  end if;
  if card !~ '^[0-9]{1,12}$' or typed is null then
    problem := 'Choose a company, or type the Card ID and the name of the member.'; return;
  end if;
  select p.id, x.shown into member, label
  from public.profiles p cross join lateral (
    -- The registered name first, then the name they chose for their card.
    select string_agg(t.word, ' ' order by t.n) as shown
    from (values (1, p.name), (2, p.display_name)) names(k, full_name), regexp_split_to_table(names.full_name, '\s+') with ordinality t(word, n)
    where lower(t.word) = any (typed)
    group by names.k, names.full_name
    having array_agg(lower(t.word)) @> typed and cardinality(typed) >= least(2, cardinality(regexp_split_to_array(names.full_name, '\s+')))
    order by names.k limit 1) x
  where p.member_no = card::bigint and p.status = 'approved' and char_length(x.shown) >= 2;
  if member is null then problem := 'No member has this Card ID and name. Type both as on their Earth Card, with at least two of their names.'; end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Introductions: for members
-- ---------------------------------------------------------------------------
-- one: {"me": true} to ask for yourself, or a member. two: the other member. Each is {"company": id} or {"card", "name"}.
-- contact: only when one is me. Asking is the caller's own yes; everybody else is asked.
create or replace function public.introduction_start(one jsonb, two jsonb, why text, contact jsonb, request_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  staff boolean := public.has_perm('introductions.manage');
  asks boolean := coalesce(one -> 'me' = 'true'::jsonb, false);
  words text := public._co_text(introduction_start.why);
  a record; b record; c record;
  shared jsonb;
  i public.introductions;
begin
  if me is null or not public.has_perm('introductions.use') then
    return public._in_off('Introductions');
  elsif introduction_start.request_key is null then
    return public._pt_err('key_required', 'Missing request key.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  perform 1 from public.profiles where id = me for no key update;  -- one request of a member at a time
  select * into i from public.introductions x where x.starter_id = me and x.request_key = introduction_start.request_key;
  if found then
    return jsonb_build_object('ok', true, 'id', i.id);
  end if;

  if words is null or char_length(words) not between 5 and 500 then
    return public._pt_err('not_valid', 'Say in a few words why they should meet (5 to 500 characters).');
  elsif public._in_tells(words) then
    return public._pt_err('not_valid', 'Leave phone numbers and email addresses out of your words. They get each other''s details when both have said yes.');
  end if;
  if asks then
    select * into c from public._in_contact(introduction_start.contact);
    if c.problem is not null then return public._pt_err('not_valid', c.problem); end if;
    shared := c.clean;
    select id as member, name as label, null::uuid as company, null::text as problem into a from public.profiles where id = me;
  else
    select * into a from public._in_who(one);
    if a.problem is not null then return public._pt_err('not_found', a.problem); end if;
  end if;
  select * into b from public._in_who(two);
  if b.problem is not null then
    return public._pt_err('not_found', b.problem);
  elsif asks and b.member = me then
    return public._pt_err('self', 'That''s you. Choose somebody else.');
  elsif not asks and me in (a.member, b.member) then
    return public._pt_err('self', 'One of these is you. Choose "Me and another member" instead.');
  elsif a.member = b.member then
    -- Not the reason, because two companies of one owner would give away that they are.
    return public._pt_err('not_possible', case when staff then 'Both are the same member.' else 'These two can''t be introduced. Please choose somebody else, or ask the club.' end);
  end if;

  if not staff and ((select count(*) from public.introductions x where x.starter_id = me and public._in_state(x) = 'open') >= 10
     or (select count(*) from public.introductions x where x.starter_id = me and x.created_at > now() - interval '1 day') >= 20) then
    return public._pt_err('too_many', 'You have many introductions waiting. Please wait until some are answered.');
  end if;

  -- The same two at the same moment, from two people: one after the other.
  perform pg_advisory_xact_lock(hashtextextended('introduction:' || least(a.member, b.member) || ':' || greatest(a.member, b.member), 0));
  if exists (select 1 from public.introductions x join public.introduction_sides s on s.introduction_id = x.id and s.member_id = a.member
             join public.introduction_sides t on t.introduction_id = x.id and t.member_id = b.member where public._in_state(x) <> 'over') then
    return public._pt_err('already', case when staff then 'These two are introduced already, or have been asked and haven''t answered yet.'
      when asks then 'You may have an introduction with this member already. Look under My introductions.'
      else 'These two can''t be introduced right now. They may know each other already.' end);
  end if;
  -- After a no, or no answer, only that person can start again for 90 days. The club's staff can always.
  if not staff and exists (
    select 1 from public.introductions x join public.introduction_sides s on s.introduction_id = x.id and s.member_id = a.member
      join public.introduction_sides t on t.introduction_id = x.id and t.member_id = b.member
    where coalesce(x.over_at, x.answer_by::timestamptz) > now() - interval '90 days'
      and (x.over_how = 'stopped'
        or (x.over_how = 'no' and ((s.answer = 'no' and s.member_id <> me) or (t.answer = 'no' and t.member_id <> me)))
        or (x.state = 'open' and ((s.answer is null and s.member_id <> me) or (t.answer is null and t.member_id <> me))))) then
    return public._pt_err('not_again', case when asks then 'You asked not long ago. You can ask again about three months after that, or ask the club.'
      else 'These two can''t be introduced right now. Please ask the club.' end);
  end if;

  insert into public.introductions (kind, starter_id, why, answer_by, request_key)
  values (case when asks then 'asked' when staff then 'club' else 'member' end, me, words, public._rw_today() + 30, introduction_start.request_key)
  returning * into i;
  insert into public.introduction_sides (introduction_id, n, member_id, label, company_id, answer, answered_at, contact)
  values (i.id, 1, a.member, a.label, a.company, case when asks then 'yes' end, case when asks then now() end, shared),
         (i.id, 2, b.member, b.label, b.company, null, null, null);
  return jsonb_build_object('ok', true, 'id', i.id);
end;
$$;

-- Says yes and types what the other one gets. Said again: changes those details.
create or replace function public.introduction_accept(target uuid, contact jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  i public.introductions;
  mine public.introduction_sides;
  c record;
begin
  if me is null or not public.has_perm('introductions.use') then
    return public._in_off('Introductions');
  end if;
  select * into i from public.introductions where id = target for update;
  select * into mine from public.introduction_sides s where s.introduction_id = target and s.member_id = me;
  if mine.member_id is null then
    return public._pt_err('not_found', 'This introduction isn''t there any more.');
  elsif public._in_state(i) = 'over' then
    return public._pt_err('over', 'This introduction is over, so it can''t be answered any more.');
  end if;
  select * into c from public._in_contact(introduction_accept.contact);
  if c.problem is not null then
    return public._pt_err('not_valid', c.problem);
  end if;
  update public.introduction_sides s set answer = 'yes', answered_at = case when mine.answer = 'yes' then s.answered_at else now() end, contact = c.clean
  where s.introduction_id = i.id and s.n = mine.n;
  if i.state = 'open' and not exists (select 1 from public.introduction_sides s where s.introduction_id = i.id and s.answer is distinct from 'yes') then
    update public.introductions set state = 'met', met_at = now() where id = i.id returning * into i;
  end if;
  return jsonb_build_object('ok', true, 'state', i.state);
end;
$$;

-- One of the two: a no, taking a yes back, or (after both said yes) no longer sharing. Whoever started it: taking it back
-- while it waits. Staff: stopping it, with a reason both can read. The contact details are wiped each time.
-- Works while the feature is off, because it only ever shares less.
create or replace function public.introduction_close(target uuid, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  i public.introductions;
  side smallint;
  how text;
  words text := public._co_line(reason);
begin
  if me is null then
    return public._in_off('Introductions');
  end if;
  select * into i from public.introductions where id = target for update;
  select n into side from public.introduction_sides s where s.introduction_id = target and s.member_id = me;
  if i.id is null or (side is null and i.starter_id is distinct from me and not public.has_perm('introductions.manage')) then
    return public._pt_err('not_found', 'This introduction isn''t there any more.');
  elsif public._in_state(i) = 'over' then
    return public._pt_err('over', 'This introduction is over already.');
  end if;
  if i.state = 'open' and i.starter_id = me then how := 'withdrawn';
  elsif side is not null then how := case i.state when 'open' then 'no' else 'ended' end;
  elsif not public.has_perm('introductions.manage') then
    return public._pt_err('met', 'Both have said yes, so it is theirs now.');
  elsif words is null or char_length(words) not between 3 and 200 then
    return public._pt_err('bad_reason', 'Say why. Both members can read it (3 to 200 characters).');
  else how := 'stopped';
  end if;
  update public.introduction_sides s set contact = null, answer = case when how = 'no' and s.n = side then 'no' else s.answer end,
    answered_at = case when how = 'no' and s.n = side then now() else s.answered_at end where s.introduction_id = i.id;
  update public.introductions set state = 'over', over_how = how, over_at = now(), over_by = me, note = case when how = 'stopped' then words end where id = i.id;
  return jsonb_build_object('ok', true);
end;
$$;

-- A thank you to whoever brought them together: words, never points. Once for each of the two.
create or replace function public.introduction_thank(target uuid, words text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  said text := public._co_line(words);
begin
  if me is null then
    return public._in_off('Introductions');
  elsif char_length(said) > 200 then
    return public._pt_err('not_valid', 'Keep your words to 200 characters.');
  end if;
  update public.introduction_sides s set thanked_at = coalesce(s.thanked_at, now()), thanks = case when s.thanked_at is null then said else s.thanks end
  from public.introductions i
  where s.introduction_id = target and s.member_id = me and i.id = target and i.met_at is not null and i.kind <> 'asked' and i.starter_id is not null;
  if not found then
    return public._pt_err('not_found', 'There is nobody to thank for this one.');
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- For the menu: how many things wait for the caller, and whether there is anything to see at all while a switch is off.
create or replace function public.introductions_me() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  with me as (select public._in_me() as id)
  select jsonb_build_object('ok', true,
    'introductions', (select case when public.has_perm('introductions.use') then count(*) else 0 end from me join public.introduction_sides s on s.member_id = me.id
      join public.introductions i on i.id = s.introduction_id where s.answer is null and public._in_state(i) = 'open'),
    'deals', (select count(*) from me join public.deals d on me.id in (d.member1, d.member2)
      where (d.state = 'waiting' and not case when d.member1 = me.id then d.ok1 else d.ok2 end)
         or (d.state = 'wrong' and case when d.member1 = me.id then d.ok1 else d.ok2 end)),
    'any', exists (select 1 from me join public.introduction_sides s on s.member_id = me.id)
      or exists (select 1 from me join public.introductions i on i.starter_id = me.id)
      or exists (select 1 from me join public.deals d on me.id in (d.member1, d.member2)));
$$;

-- What the caller is in, or started. Before both said yes: the other's label only. A no is never shown as somebody's no.
create or replace function public.introductions_mine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
begin
  if me is null then
    return public._in_off('Introductions');
  end if;
  return jsonb_build_object('ok', true, 'can_start', public.has_perm('introductions.use'), 'can_deal', public.has_perm('deals.use'), 'list', (
    select coalesce(jsonb_agg(x.item order by x.rank, x.created_at desc, x.id), '[]'::jsonb) from (
      select i.id, i.created_at,
        case when st.now = 'open' and mine.n is not null and mine.answer is null then 0 when st.now = 'open' then 1 when st.now = 'met' then 2 else 3 end as rank,
        jsonb_strip_nulls(jsonb_build_object(
          'id', i.id, 'kind', i.kind, 'why', i.why, 'created_at', i.created_at, 'answer_by', i.answer_by, 'met_at', i.met_at,
          'mine', i.starter_id = me,
          'from', case when i.starter_id is distinct from me then coalesce((select name from public.profiles where id = i.starter_id), 'A former member') end,
          'state', case when st.now = 'open' and mine.n is not null and mine.answer is null then 'answer' when st.now = 'open' then 'waiting' else st.now end,
          -- Why it is over, without saying who said no or who didn't answer.
          'over', case when st.now = 'over' then case when i.over_how in ('stopped', 'ended') then i.over_how
            when i.over_how in ('no', 'withdrawn') and i.over_by = me then 'by_me' else 'not_ahead' end end,
          'note', i.note)
        || case when mine.n is null then jsonb_build_object('two', (select jsonb_agg(s.label order by s.n) from public.introduction_sides s where s.introduction_id = i.id),
             'thanks', (select coalesce(jsonb_agg(jsonb_build_object('who', s.label, 'words', s.thanks) order by s.thanked_at), '[]'::jsonb)
                        from public.introduction_sides s where s.introduction_id = i.id and s.thanked_at is not null))
           else jsonb_build_object('other', coalesce(ot.label, 'A former member'), 'company_id', ot.company_id,
             -- The whole name and the details: only after both said yes, and only while both share them.
             'name', case when i.met_at is not null then op.name end,
             'contact', case when st.now = 'met' and op.status = 'approved' then ot.contact end,
             'away', case when st.now = 'met' and op.status is distinct from 'approved' then true end,
             'my_contact', case when st.now <> 'over' then mine.contact end,
             'can_thank', i.met_at is not null and i.kind <> 'asked' and i.starter_id is not null and mine.thanked_at is null,
             'thanked', mine.thanked_at is not null,
             'can_deal', i.met_at is not null and op.id is not null and public.has_perm('deals.use')) end) as item
      from public.introductions i
        left join public.introduction_sides mine on mine.introduction_id = i.id and mine.member_id = me
        left join public.introduction_sides ot on ot.introduction_id = i.id and ot.n = 3 - mine.n
        left join public.profiles op on op.id = ot.member_id
        cross join lateral (select public._in_state(i) as now) st
      where (mine.n is not null or i.starter_id = me)
        -- Asked, but over before they answered: nothing to see.
        and not (st.now = 'over' and mine.n is not null and mine.answer is null and i.starter_id is distinct from me)
      order by 3, 2 desc limit 100) x));
end;
$$;

-- ---------------------------------------------------------------------------
-- Introductions: for staff. Who, when and what was answered; never the contact details they shared. Works while the feature is off.
-- ---------------------------------------------------------------------------
create or replace function public.introductions_all(find text default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  part text := lower(public._co_line(find));
begin
  if public._in_me() is null or not public.has_perm('introductions.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to see introductions.');
  end if;
  return jsonb_build_object('ok', true,
    'counts', (select jsonb_build_object('open', count(*) filter (where s = 'open'), 'met', count(*) filter (where met), 'over', count(*) filter (where s = 'over' and not met))
               from (select public._in_state(i) as s, i.met_at is not null as met from public.introductions i) c),
    'list', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', x.id, 'kind', x.kind, 'why', x.why, 'note', x.note, 'created_at', x.created_at, 'answer_by', x.answer_by, 'met_at', x.met_at, 'over_at', x.over_at,
        'by', coalesce(public._pt_label(x.starter_id), 'Deleted account'), 'state', public._in_state(x),
        'how', case when public._in_state(x) = 'over' then coalesce(x.over_how, 'no_answer') end,
        'over_by', case when x.over_how is not null then coalesce(public._pt_label(x.over_by), 'Deleted account') end,
        'sides', (select jsonb_agg(case when s.n is null then jsonb_build_object('who', 'Deleted account') else jsonb_build_object('who', public._pt_label(s.member_id),
                    'label', s.label, 'answer', s.answer, 'answered_at', s.answered_at, 'thanked', s.thanked_at is not null, 'me', s.member_id = auth.uid()) end order by g.n)
                  from (values (1), (2)) g(n) left join public.introduction_sides s on s.introduction_id = x.id and s.n = g.n)) order by x.created_at desc, x.id), '[]'::jsonb)
      from (select i.* from public.introductions i
            where part is null or strpos(lower(public._pt_label(i.starter_id)), part) > 0
              or exists (select 1 from public.introduction_sides s where s.introduction_id = i.id and strpos(lower(s.label || ' ' || public._pt_label(s.member_id)), part) > 0)
            order by i.created_at desc limit 200) x));
end;
$$;

-- ---------------------------------------------------------------------------
-- Deals: helpers
-- ---------------------------------------------------------------------------
create or replace function public._de_text(n numeric, cur text) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select round(n, (select decimals from public.deal_currencies where code = cur))::text;
$$;

-- "12,500.00" as an exact number, or what is wrong with it. Never rounds.
create or replace function public._de_amount(t text, cur text, out n numeric, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v text := public._co_line(t);
  places integer := (select decimals from public.deal_currencies where code = cur);
begin
  if places is null then
    problem := 'Choose a currency from the list.';
  elsif v is null or v !~ '^([0-9]{1,15}|[0-9]{1,3}(,[0-9]{3}){1,4})(\.[0-9]+)?$' then
    problem := 'Type the amount in numbers, like 12500 or 12,500.00.';
  elsif char_length(coalesce(substring(v from '\.([0-9]+)$'), '')) > places then
    problem := case places when 0 then cur || ' has no cents. Type a whole number.' else 'Type the amount with at most ' || places || ' numbers after the point.' end;
  else
    n := replace(v, ',', '')::numeric;
  end if;
end;
$$;

create or replace function public._de_day(t text, out d date, out problem text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if coalesce(btrim(t), '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then problem := 'Give the day.'; return; end if;
  d := btrim(t)::date;
  if d > public._rw_today() then d := null; problem := 'The day can''t be in the future.'; end if;
exception when others then
  d := null; problem := 'Check the day.';
end;
$$;

create or replace function public._de_terms(d public.deals) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('what', d.what, 'amount', public._de_text(d.amount, d.currency), 'currency', d.currency, 'day', d.day, 'seller', d.seller);
$$;

create or replace function public._de_log(d public.deals, side smallint, what text, terms jsonb, note text) returns void
language sql security definer set search_path = public, pg_temp as $$
  insert into public.deal_changes (deal_id, side, by_email, action, terms, note)
  values (d.id, side, case when side is null then (select email from public.profiles where id = auth.uid()) end, what, terms, note);
$$;

create or replace function public._de_currencies() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_agg(jsonb_build_object('code', code, 'label', label, 'decimals', decimals) order by sort, code) from public.deal_currencies;
$$;

-- A deal as one of its two members sees it. Nothing about commission or invoices, only that the club has closed it.
create or replace function public._de_view(d public.deals, side smallint) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select public._de_terms(d) - 'seller' || jsonb_build_object(
    'id', d.id, 'no', d.no, 'rev', d.rev, 'introduction_id', d.introduction_id, 'other', case side when 1 then d.name2 else d.name1 end,
    'i_sold', d.seller = side, 'by', case when d.created_side is null then 'club' when d.created_side = side then 'me' else 'other' end,
    'state', case when d.state = 'waiting' and not (case side when 1 then d.ok1 else d.ok2 end) then 'confirm' else d.state end,
    'said_wrong', d.state = 'wrong' and not (case side when 1 then d.ok1 else d.ok2 end),
    'settled', d.settled, 'note', d.note, 'locked', d.state = 'confirmed' or d.state = 'cancelled',
    'can_cancel', d.state in ('waiting', 'wrong') and d.created_side = side,
    'history', (select coalesce(jsonb_agg(jsonb_build_object('at', h.at, 'by', case when h.side is null then 'club' when h.side = _de_view.side then 'me' else 'other' end,
                 'action', h.action, 'note', h.note, 'terms', case when h.terms is not null then h.terms - 'seller' || jsonb_build_object('i_sold', (h.terms ->> 'seller')::integer = _de_view.side) end) order by h.id), '[]'::jsonb)
               from public.deal_changes h where h.deal_id = d.id and h.action not in ('commission', 'invoiced', 'not_invoiced')));
$$;

-- ---------------------------------------------------------------------------
-- Deals: recording and correcting
-- ---------------------------------------------------------------------------
-- Records a deal (target null, for the introduction it came from) or corrects one (target and seen_rev). content: what, amount,
-- currency, day, seller. A member says seller 'me' or 'other'. Staff add "as": "club", say seller 1 or 2, and why they correct.
-- Whoever types it agrees to it; the other member confirms. After a correction they confirm again.
create or replace function public.deal_save(target uuid, introduction uuid, seen_rev integer, content jsonb, request_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  club boolean := coalesce(content ->> 'as' = 'club', false);
  i public.introductions;
  d public.deals;
  before public.deals;
  s1 public.introduction_sides;
  s2 public.introduction_sides;
  side smallint;
  words text := public._co_line(content ->> 'what');
  reason text := public._co_line(content ->> 'reason');
  money record; dated record;
  sold smallint;
begin
  if me is null then
    return public._in_off('Deal records');
  elsif club and not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to work with deals.');
  elsif not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;

  if target is null then
    if not club and not public.has_perm('deals.use') then
      return public._in_off('Deal records');
    elsif deal_save.request_key is null then
      return public._pt_err('key_required', 'Missing request key.');
    end if;
    perform 1 from public.profiles where id = me for no key update;  -- one request of a person at a time
    select * into d from public.deals x where x.created_by = me and x.request_key = deal_save.request_key;
    if found then
      return jsonb_build_object('ok', true, 'id', d.id, 'no', d.no);
    end if;
    select * into i from public.introductions where id = introduction for update;  -- so the two can't record the same deal at the same moment
    select * into s1 from public.introduction_sides s where s.introduction_id = i.id and s.n = 1;
    select * into s2 from public.introduction_sides s where s.introduction_id = i.id and s.n = 2;
    if s1.member_id = me then side := 1; elsif s2.member_id = me then side := 2; end if;
    if i.id is null or (not club and side is null) then
      return public._pt_err('not_found', 'This introduction isn''t there any more.');
    elsif i.met_at is null then
      return public._pt_err('not_met', 'A deal can be recorded after both have said yes to the introduction.');
    elsif s1.member_id is null or s2.member_id is null then
      return public._pt_err('gone', 'One of the two has left the club, so a new deal can''t be recorded.');
    end if;
  else
    select * into d from public.deals where id = target for update;
    if d.member1 = me then side := 1; elsif d.member2 = me then side := 2; end if;
    if d.id is null or (not club and side is null) then
      return public._pt_err('not_found', 'This deal isn''t there any more.');
    elsif d.rev is distinct from seen_rev then
      return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
    elsif d.state = 'cancelled' then
      return public._pt_err('cancelled', 'This record was cancelled.');
    elsif d.invoiced_on is not null then
      return public._pt_err('invoiced', case when club then 'It is marked as invoiced. Take that back first.' else 'The club has closed this record. Please ask the club to correct it.' end);
    elsif not club and d.state = 'confirmed' then
      return public._pt_err('confirmed', 'Both of you confirmed this deal. Please ask the club to correct it.');
    end if;
    select * into i from public.introductions where id = d.introduction_id;
  end if;
  if club then
    if side is not null and not public.is_super_admin() then
      return public._pt_err('own_deal', 'This deal is yours, so someone else must do this for the club.');
    elsif target is not null and (reason is null or char_length(reason) not between 3 and 200) then
      return public._pt_err('bad_reason', 'Say why you correct it. Both members can read it (3 to 200 characters).');
    end if;
    side := null;
  end if;

  if words is null or char_length(words) not between 3 and 120 then
    return public._pt_err('not_valid', 'Say what the deal is for (3 to 120 characters).');
  end if;
  select * into money from public._de_amount(content ->> 'amount', content ->> 'currency');
  if money.problem is not null then return public._pt_err('not_valid', money.problem); end if;
  if money.n <= 0 then return public._pt_err('not_valid', 'The amount must be more than 0.'); end if;
  select * into dated from public._de_day(content ->> 'day');
  if dated.problem is not null then return public._pt_err('not_valid', dated.problem); end if;
  if dated.d < (i.met_at at time zone 'Asia/Singapore')::date then
    return public._pt_err('not_valid', 'The day is before the introduction (' || to_char(i.met_at at time zone 'Asia/Singapore', 'DD Mon YYYY') || '). Only deals after that go here.');
  end if;
  sold := case content ->> 'seller' when '1' then 1 when '2' then 2 when 'me' then side when 'other' then 3 - side end;
  if sold is null then return public._pt_err('not_valid', 'Say who provides it and gets paid.'); end if;

  if exists (select 1 from public.deals x where x.introduction_id = i.id and x.id is distinct from target and x.state <> 'cancelled'
             and x.day = dated.d and x.amount = money.n and x.currency = content ->> 'currency' and lower(x.what) = lower(words)) then
    return public._pt_err('same', 'This deal is recorded already. If it is a second one, say so in "What it is for".');
  end if;

  if target is null then
    if not club and (select count(*) from public.deals x where x.created_by = me and x.created_at > now() - interval '1 day') >= 30 then
      return public._pt_err('too_many', 'That''s a lot of deals for one day. Please try again tomorrow, or ask the club.');
    end if;
    insert into public.deals (introduction_id, member1, member2, name1, name2, card1, card2, what, amount, currency, day, seller, ok1, ok2, created_by, created_side, request_key)
    select i.id, p1.id, p2.id, p1.name, p2.name, p1.member_no, p2.member_no, words, money.n, content ->> 'currency', dated.d, sold,
      coalesce(side = 1, false), coalesce(side = 2, false), me, side, deal_save.request_key
    from public.profiles p1, public.profiles p2 where p1.id = s1.member_id and p2.id = s2.member_id returning * into d;
    perform public._de_log(d, side, 'recorded', public._de_terms(d), null);
  else
    before := d;
    if (d.what, d.amount, d.currency, d.day, d.seller) is not distinct from (words, money.n, content ->> 'currency', dated.d, sold) then
      return public._pt_err('nothing', 'Nothing is changed.');
    end if;
    update public.deals set what = words, amount = money.n, currency = content ->> 'currency', day = dated.d, seller = sold,
      ok1 = coalesce(side = 1, false), ok2 = coalesce(side = 2, false), state = 'waiting', settled = false, confirmed_at = null, note = null, rev = rev + 1,
      commission = null, commission_from = null, commission_basis = null where id = d.id returning * into d;
    perform public._de_log(d, side, 'corrected', public._de_terms(d), reason);
    if before.commission is not null then  -- it was worked out for the earlier version
      perform public._de_log(d, null, 'commission', null, 'Cleared by the correction');
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', d.id, 'no', d.no);
end;
$$;

-- One of the two: confirm (it is right), wrong (it isn't, and why) or cancel (their own record, before both confirmed).
create or replace function public.deal_answer(target uuid, seen_rev integer, decision text, reason text default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  d public.deals;
  side smallint;
  agreed boolean;
  words text := public._co_line(reason);
begin
  if me is null then
    return public._in_off('Deal records');
  end if;
  select * into d from public.deals where id = target for update;
  if d.member1 = me then side := 1; agreed := d.ok1; elsif d.member2 = me then side := 2; agreed := d.ok2; end if;
  if side is null then
    return public._pt_err('not_found', 'This deal isn''t there any more.');
  elsif d.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
  elsif d.state = 'cancelled' then
    return public._pt_err('cancelled', 'This record was cancelled.');
  elsif d.state = 'confirmed' then
    return public._pt_err('confirmed', 'This deal is confirmed. Please ask the club to correct it.');
  end if;

  if decision = 'confirm' then
    if agreed then return public._pt_err('nothing', 'You have confirmed it already. The other member hasn''t.'); end if;
    if side = 1 then d.ok1 := true; else d.ok2 := true; end if;
    update public.deals set ok1 = d.ok1, ok2 = d.ok2, note = null, rev = rev + 1, state = case when d.ok1 and d.ok2 then 'confirmed' else 'waiting' end,
      confirmed_at = case when d.ok1 and d.ok2 then now() end where id = d.id returning * into d;
    perform public._de_log(d, side, 'confirmed', null, null);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  if decision = 'wrong' then
    if words is null or char_length(words) not between 3 and 200 then
      return public._pt_err('bad_reason', 'Say what is wrong. The other member and the club can read it (3 to 200 characters).');
    end if;
    update public.deals set ok1 = ok1 and side <> 1, ok2 = ok2 and side <> 2, state = 'wrong', note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, side, 'wrong', null, words);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  if decision = 'cancel' and d.created_side = side then
    update public.deals set state = 'cancelled', note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, side, 'cancelled', null, words);
    return jsonb_build_object('ok', true, 'state', d.state);
  end if;
  return public._pt_err('nothing', 'There is nothing to do for this deal now.');
end;
$$;

create or replace function public.deals_mine() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
begin
  if me is null then
    return public._in_off('Deal records');
  end if;
  return jsonb_build_object('ok', true, 'can_record', public.has_perm('deals.use'), 'today', public._rw_today(), 'currencies', public._de_currencies(),
    -- Those a deal can be recorded with.
    'pairs', (select coalesce(jsonb_agg(jsonb_build_object('introduction_id', i.id, 'other', p.name, 'since', (i.met_at at time zone 'Asia/Singapore')::date) order by lower(p.name), i.met_at), '[]'::jsonb)
      from public.introduction_sides mine join public.introductions i on i.id = mine.introduction_id join public.introduction_sides ot on ot.introduction_id = i.id and ot.n = 3 - mine.n
        join public.profiles p on p.id = ot.member_id where mine.member_id = me and i.met_at is not null),
    'deals', (select coalesce(jsonb_agg(public._de_view(d, case when d.member1 = me then 1 else 2 end::smallint)
        order by d.state <> 'waiting' and d.state <> 'wrong', d.day desc, d.no desc), '[]'::jsonb)
      from (select * from public.deals where me in (member1, member2) order by state not in ('waiting', 'wrong'), day desc, no desc limit 200) d));
end;
$$;

-- ---------------------------------------------------------------------------
-- Deals: for staff with deals.manage. Works while the feature is off.
-- ---------------------------------------------------------------------------
-- Every deal with a day in the range (empty: all), and what they add up to, each currency by itself.
create or replace function public.deals_all(from_day date default null, to_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if public._in_me() is null or not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to see deals.');
  end if;
  return jsonb_build_object('ok', true, 'today', public._rw_today(), 'currencies', public._de_currencies(),
    'totals', (select coalesce(jsonb_agg(jsonb_build_object('currency', t.currency, 'confirmed', public._de_text(t.confirmed, t.currency),
        'to_invoice', public._de_text(t.to_invoice, t.currency), 'invoiced', public._de_text(t.invoiced, t.currency)) order by c.sort, t.currency), '[]'::jsonb)
      from (select currency, coalesce(sum(amount) filter (where state = 'confirmed'), 0) as confirmed,
              coalesce(sum(commission) filter (where invoiced_on is null), 0) as to_invoice, coalesce(sum(commission) filter (where invoiced_on is not null), 0) as invoiced
            from public.deals where (from_day is null or day >= from_day) and (to_day is null or day <= to_day) and state <> 'cancelled' group by currency) t
        join public.deal_currencies c on c.code = t.currency),
    'deals', (select coalesce(jsonb_agg(public._de_terms(d) || jsonb_build_object(
        'id', d.id, 'no', d.no, 'rev', d.rev, 'introduction_id', d.introduction_id, 'state', d.state, 'settled', d.settled, 'note', d.note,
        'names', jsonb_build_array(d.name1, d.name2), 'cards', jsonb_build_array(d.card1, d.card2), 'here', jsonb_build_array(d.member1 is not null, d.member2 is not null),
        'ok', jsonb_build_array(d.ok1, d.ok2), 'own', auth.uid() in (d.member1, d.member2), 'confirmed_at', d.confirmed_at,
        'commission', public._de_text(d.commission, d.currency), 'commission_from', d.commission_from, 'commission_basis', d.commission_basis,
        'invoice_no', d.invoice_no, 'invoiced_on', d.invoiced_on,
        'introduced_by', case i.kind when 'asked' then null else coalesce(public._pt_label(i.starter_id), 'Deleted account') end, 'kind', i.kind,
        'introduced_on', (i.met_at at time zone 'Asia/Singapore')::date,
        'history', (select jsonb_agg(jsonb_build_object('at', h.at, 'by', case h.side when 1 then d.name1 when 2 then d.name2 else coalesce(h.by_email, 'The club') end,
                      'action', h.action, 'note', h.note, 'terms', h.terms) order by h.id) from public.deal_changes h where h.deal_id = d.id))
        order by d.day desc, d.no desc), '[]'::jsonb)
      from (select * from public.deals where (from_day is null or day >= from_day) and (to_day is null or day <= to_day) order by day desc, no desc limit 5000) d
        join public.introductions i on i.id = d.introduction_id));
end;
$$;

-- action: settle (confirm for the club, when a member can't or doesn't answer; with a reason), commission (amount, from 1 or 2,
-- basis; an empty amount: not decided), invoiced (invoice_no, day), not_invoiced and cancel (each with a reason).
create or replace function public.deal_manage(target uuid, seen_rev integer, action text, content jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public._in_me();
  d public.deals;
  words text := public._co_line(content ->> 'reason');
  basis text := public._co_line(content ->> 'basis');
  no_text text := public._co_line(content ->> 'invoice_no');
  payer smallint := case content ->> 'from' when '1' then 1 when '2' then 2 end;
  money record; dated record;
begin
  if me is null or not public.has_perm('deals.manage') then
    return public._pt_err('not_admin', 'You don''t have permission to work with deals.');
  end if;
  select * into d from public.deals where id = target for update;
  if d.id is null then
    return public._pt_err('not_found', 'This deal isn''t there any more.');
  elsif d.rev is distinct from seen_rev then
    return public._pt_err('changed', 'This deal changed while you were looking. Check the new version first.');
  elsif me in (d.member1, d.member2) and not public.is_super_admin() then
    return public._pt_err('own_deal', 'This deal is yours, so someone else must do this for the club.');
  elsif action in ('settle', 'not_invoiced', 'cancel') and (words is null or char_length(words) not between 3 and 200) then
    return public._pt_err('bad_reason', 'Say why (3 to 200 characters).');
  end if;

  if action = 'settle' and d.state in ('waiting', 'wrong') then
    update public.deals set state = 'confirmed', settled = true, confirmed_at = now(), note = words, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'settled', null, words);
  elsif action = 'cancel' and d.state <> 'cancelled' and d.invoiced_on is null then
    update public.deals set state = 'cancelled', settled = false, confirmed_at = null, note = words, rev = rev + 1,
      commission = null, commission_from = null, commission_basis = null where id = d.id returning * into d;
    perform public._de_log(d, null, 'cancelled', null, words);
  elsif action = 'commission' and d.state = 'confirmed' and d.invoiced_on is null then
    if char_length(basis) > 200 then return public._pt_err('not_valid', 'Keep the note to 200 characters.'); end if;
    if public._co_line(content ->> 'amount') is null then
      update public.deals set commission = null, commission_from = null, commission_basis = null, rev = rev + 1 where id = d.id returning * into d;
    else
      select * into money from public._de_amount(content ->> 'amount', d.currency);
      if money.problem is not null then return public._pt_err('not_valid', money.problem);
      elsif money.n > d.amount then return public._pt_err('not_valid', 'The commission is more than the deal. Check the amount.');
      elsif money.n > 0 and payer is null then return public._pt_err('not_valid', 'Say who the club invoices.');
      end if;
      update public.deals set commission = money.n, commission_from = case when money.n > 0 then payer end, commission_basis = basis, rev = rev + 1 where id = d.id returning * into d;
    end if;
    perform public._de_log(d, null, 'commission', jsonb_strip_nulls(jsonb_build_object('amount', public._de_text(d.commission, d.currency), 'currency', d.currency,
      'from', case d.commission_from when 1 then d.name1 when 2 then d.name2 end)), basis);
  elsif action = 'invoiced' and d.commission > 0 and d.invoiced_on is null then
    if char_length(no_text) > 40 then return public._pt_err('not_valid', 'Keep the invoice number to 40 characters.'); end if;
    select * into dated from public._de_day(coalesce(nullif(btrim(content ->> 'day'), ''), public._rw_today()::text));
    if dated.problem is not null then return public._pt_err('not_valid', dated.problem);
    elsif dated.d < d.day then return public._pt_err('not_valid', 'The invoice can''t be from before the deal.');
    end if;
    update public.deals set invoice_no = no_text, invoiced_on = dated.d, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'invoiced', jsonb_strip_nulls(jsonb_build_object('invoice_no', no_text, 'day', dated.d)), null);
  elsif action = 'not_invoiced' and d.invoiced_on is not null then
    update public.deals set invoice_no = null, invoiced_on = null, rev = rev + 1 where id = d.id returning * into d;
    perform public._de_log(d, null, 'not_invoiced', null, words);
  else
    return public._pt_err('nothing', case when d.invoiced_on is not null then 'It is marked as invoiced. Take that back first.' else 'There is nothing to do for this deal now.' end);
  end if;
  return jsonb_build_object('ok', true, 'state', d.state);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public._in_me()', 'public._in_off(text)', 'public._in_state(public.introductions)', 'public._in_contact(jsonb)', 'public._in_tells(text)', 'public._in_who(jsonb)',
    'public._de_text(numeric, text)', 'public._de_amount(text, text)', 'public._de_day(text)', 'public._de_terms(public.deals)',
    'public._de_log(public.deals, smallint, text, jsonb, text)', 'public._de_currencies()', 'public._de_view(public.deals, smallint)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
  foreach f in array array[
    'public.introduction_start(jsonb, jsonb, text, jsonb, uuid)', 'public.introduction_accept(uuid, jsonb)', 'public.introduction_close(uuid, text)',
    'public.introduction_thank(uuid, text)', 'public.introductions_me()', 'public.introductions_mine()', 'public.introductions_all(text)',
    'public.deal_save(uuid, uuid, integer, jsonb, uuid)', 'public.deal_answer(uuid, integer, text, text)', 'public.deals_mine()',
    'public.deals_all(date, date)', 'public.deal_manage(uuid, integer, text, jsonb)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Make the Supabase API see the new functions at once.
notify pgrst, 'reload schema';

-- The check: every line must say OK. It only reads.
select 'members may hold the permissions' as what,
  case when public._perm_lock('member', 'introductions.use') is null and public._perm_lock('member', 'deals.use') is null
        and public._perm_lock('member', 'deals.manage') is false then 'OK' else 'RUN 019 AGAIN' end as result
union all select 'nobody reads the tables directly', case when not has_table_privilege('authenticated', 'public.introduction_sides', 'select')
  and not has_table_privilege('authenticated', 'public.deals', 'select') and not has_table_privilege('anon', 'public.deal_changes', 'select') then 'OK' else 'RUN 020 AGAIN' end
union all select 'visitors can''t call the functions', case when not has_function_privilege('anon', 'public.deals_all(date, date)', 'execute')
  and not has_function_privilege('anon', 'public.introductions_mine()', 'execute') then 'OK' else 'RUN 020 AGAIN' end
union all select label, case when is_on then 'OK, on' else 'OK, off' end from public.features where key in ('introductions', 'deal_records');

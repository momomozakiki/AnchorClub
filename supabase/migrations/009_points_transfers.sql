-- =====================================================================
-- AnchorClub — points balances and QR point transfers
-- (run once in Supabase -> SQL Editor). Already included in
-- supabase/schema.sql for new installs. Safe to re-run until 013 is run (then it refuses).
--
-- What it adds
-- * A points balance for every member, separate from the Fire..Earth
--   "membership points" on the Settings page (those stay fixed amounts).
--   Balances start at 0. Only admins add or remove points.
-- * Two kinds of QR code, both one-time and short-lived:
--     request: "Receive" — the receiver sets an amount, the payer scans,
--              sees who and how much, and pays with their 6-digit PIN.
--     gift:    "Send" — the sender locks points into the code with their
--              PIN; another member scans and collects them. Unclaimed or
--              cancelled codes give the points back to the sender.
--   The QR carries only a random 32-character code. The database keeps
--   only its SHA-256 fingerprint, never the code itself.
-- * A 6-digit points PIN (stored as a bcrypt hash). Setting it needs the
--   login password. Too many wrong tries locks points for a while.
-- * Limits admins can change (point_settings), an append-only history
--   (point_ledger), an admin action log, and a balance check.
--
-- Security model
-- * Members can READ their own balance, history and codes. Nobody can
--   write any points table through the website: every change goes
--   through the security definer functions below, which check the caller,
--   lock the rows they change (code first, then balances in id order),
--   and write one history line per balance change in the same transaction.
-- * point_ledger refuses every UPDATE, DELETE and TRUNCATE.
-- * point_accounts.balance can only change inside _pt_post(), even for
--   the database owner or the Supabase dashboard (a guard trigger checks a
--   transaction-local flag that only _pt_post() sets).
-- * Points are closed loyalty points: no buying, no cash-out, no ringgit
--   value. See docs/points-transfers.md.
-- =====================================================================

-- Don't run this again once 013 (Super Admin and top-ups) is in: it would put
-- back the old admin functions that let any admin create points.
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'profiles' and column_name = 'is_super_admin') then
    raise exception '009 is already in, and 013 changed it. Do not run 009 again; run 013 if needed.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------
create table if not exists public.point_settings (
  id                 boolean primary key default true check (id),   -- a single row
  transfers_enabled  boolean not null default true,
  max_per_transfer   bigint  not null default 5000000  check (max_per_transfer between 1 and 999999999999),
  daily_send_limit   bigint  not null default 10000000 check (daily_send_limit between 1 and 999999999999),
  request_minutes    integer not null default 10  check (request_minutes between 1 and 1440),
  gift_minutes       integer not null default 30  check (gift_minutes between 1 and 1440),
  max_open_codes     integer not null default 5   check (max_open_codes between 1 and 50),
  actions_per_minute integer not null default 20  check (actions_per_minute between 1 and 600),
  pin_max_tries      integer not null default 5   check (pin_max_tries between 3 and 20),
  pin_lock_minutes   integer not null default 15  check (pin_lock_minutes between 1 and 1440),
  updated_at         timestamptz not null default now(),
  updated_by_email   text
);

insert into public.point_settings (id) values (true) on conflict (id) do nothing;

create table if not exists public.point_accounts (
  member_id     uuid primary key references public.profiles (id) on delete cascade,
  balance       bigint not null default 0 check (balance between 0 and 999999999999999),
  frozen        boolean not null default false,
  frozen_reason text,
  updated_at    timestamptz not null default now()
);

create table if not exists public.point_ledger (
  id                 bigint generated always as identity primary key,
  created_at         timestamptz not null default now(),
  member_id          uuid not null,     -- no foreign key: history stays if a member is deleted
  amount             bigint not null check (amount <> 0),
  balance_after      bigint not null check (balance_after >= 0),
  kind               text not null check (kind in (
                       'admin_issue', 'admin_remove',
                       'transfer_out', 'transfer_in',
                       'gift_hold', 'gift_claim', 'gift_refund')),
  counterparty_id    uuid,
  counterparty_label text,
  code_id            uuid,
  actor_id           uuid,
  actor_email        text,
  note               text check (note is null or char_length(note) <= 200)
);

create index if not exists point_ledger_member on public.point_ledger (member_id, created_at desc);
create index if not exists point_ledger_created on public.point_ledger (created_at desc);

create table if not exists public.point_codes (
  id            uuid primary key default gen_random_uuid(),
  token_hash    bytea not null unique,
  kind          text not null check (kind in ('request', 'gift')),
  creator_id    uuid not null references public.profiles (id) on delete cascade,
  amount        bigint not null check (amount > 0),
  note          text check (note is null or char_length(note) <= 50),
  for_member_no bigint check (for_member_no is null or for_member_no between 1 and 99999999),
  status        text not null default 'open' check (status in ('open', 'used', 'cancelled', 'expired')),
  created_at    timestamptz not null default now(),
  expires_at    timestamptz not null,
  used_by       uuid,
  used_by_label text,
  used_at       timestamptz,
  closed_at     timestamptz
);

create index if not exists point_codes_creator on public.point_codes (creator_id, status);
create index if not exists point_codes_open_expiry on public.point_codes (expires_at) where status = 'open';

create table if not exists public.point_pins (
  member_id    uuid primary key references public.profiles (id) on delete cascade,
  pin_hash     text,                        -- bcrypt; null until the member sets a PIN
  failed_tries integer not null default 0,
  locked_until timestamptz,
  updated_at   timestamptz not null default now()
);

create table if not exists public.point_ops (           -- one-time keys for repeated taps
  actor_id   uuid not null,
  idem_key   uuid not null,
  action     text not null,
  request    jsonb not null,
  result     jsonb,
  created_at timestamptz not null default now(),
  primary key (actor_id, idem_key)
);

create table if not exists public.point_rate (
  member_id    uuid primary key,
  window_start timestamptz not null,
  hits         integer not null
);

create table if not exists public.point_admin_log (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  admin_id    uuid,
  admin_email text,
  member_id   uuid,
  action      text not null,
  detail      text
);

-- ---------------------------------------------------------------------
-- Guards
-- ---------------------------------------------------------------------
-- History can never be edited or deleted.
create or replace function public._pt_ledger_append_only() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'Points history cannot be changed or deleted';
end;
$$;

drop trigger if exists point_ledger_no_update on public.point_ledger;
create trigger point_ledger_no_update
  before update or delete on public.point_ledger
  for each row execute function public._pt_ledger_append_only();

drop trigger if exists point_ledger_no_truncate on public.point_ledger;
create trigger point_ledger_no_truncate
  before truncate on public.point_ledger
  for each statement execute function public._pt_ledger_append_only();

-- A balance only changes inside _pt_post(), which also writes the history line.
create or replace function public._pt_guard_balance() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    if new.balance <> 0 then
      raise exception 'A new points account starts at 0';
    end if;
    return new;
  end if;
  if new.balance is distinct from old.balance
     and coalesce(current_setting('anchorclub.pt_post', true), '') <> '1' then
    raise exception 'Points balances can only change through the points functions';
  end if;
  if new.member_id is distinct from old.member_id then
    raise exception 'A points account cannot move to another member';
  end if;
  return new;
end;
$$;

drop trigger if exists point_accounts_guard on public.point_accounts;
create trigger point_accounts_guard
  before insert or update on public.point_accounts
  for each row execute function public._pt_guard_balance();

-- A member with points, or with points held in an open Send code, can't be deleted.
create or replace function public._pt_guard_delete() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if old.balance <> 0 then
    raise exception 'This member still has % points. An admin must remove them first.', old.balance;
  end if;
  if exists (select 1 from public.point_codes
             where creator_id = old.member_id and kind = 'gift' and status = 'open') then
    raise exception 'This member has an open Send code holding points. Cancel it first.';
  end if;
  return old;
end;
$$;

drop trigger if exists point_accounts_no_delete_with_points on public.point_accounts;
create trigger point_accounts_no_delete_with_points
  before delete on public.point_accounts
  for each row execute function public._pt_guard_delete();

-- Every member gets an account; new members get one when they sign up.
insert into public.point_accounts (member_id)
select id from public.profiles
on conflict (member_id) do nothing;

create or replace function public._pt_new_account() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.point_accounts (member_id) values (new.id) on conflict (member_id) do nothing;
  return new;
end;
$$;

drop trigger if exists point_new_account on public.profiles;
create trigger point_new_account
  after insert on public.profiles
  for each row execute function public._pt_new_account();

-- ---------------------------------------------------------------------
-- Internal helpers (not callable from the website)
-- ---------------------------------------------------------------------
create or replace function public._pt_err(code text, msg text) returns jsonb
language sql immutable as $$
  select jsonb_build_object('ok', false, 'error', code, 'message', msg);
$$;

create or replace function public._pt_label(member uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select p.name || ' (Earth Card ID No. ' || lpad(p.member_no::text, 8, '0') || ')'
  from public.profiles p where p.id = member;
$$;

-- Approved and not frozen.
create or replace function public._pt_member_ok(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.status = 'approved' and not a.frozen
                   from public.profiles p join public.point_accounts a on a.member_id = p.id
                   where p.id = member), false);
$$;

create or replace function public._pt_hash(token text) returns bytea
language sql immutable set search_path = public, pg_temp as $$
  select extensions.digest(convert_to(token, 'UTF8'), 'sha256');
$$;

create or replace function public._pt_new_token() returns text
language sql volatile set search_path = public, pg_temp as $$
  -- 24 random bytes -> exactly 32 URL-safe characters.
  select translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/', '-_');
$$;

-- Counts one action for the rate limit. Returns false when over the limit.
create or replace function public._pt_rate_hit(actor uuid) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  lim integer := (select actions_per_minute from public.point_settings);
  r public.point_rate;
begin
  insert into public.point_rate as pr (member_id, window_start, hits)
  values (actor, now(), 1)
  on conflict (member_id) do update
    set hits = case when pr.window_start < now() - interval '1 minute' then 1 else pr.hits + 1 end,
        window_start = case when pr.window_start < now() - interval '1 minute' then now() else pr.window_start end
  returning * into r;
  return r.hits <= lim;
end;
$$;

-- Checks a PIN. Returns null when right, otherwise an error code. Wrong
-- tries are saved, so the caller must RETURN (not raise) after a failure.
create or replace function public._pt_check_pin(actor uuid, pin text) returns text
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.point_settings;
  p public.point_pins;
begin
  select * into s from public.point_settings;
  select * into p from public.point_pins where member_id = actor for update;
  if not found or p.pin_hash is null then
    return 'pin_not_set';
  end if;
  if p.locked_until is not null and p.locked_until > now() then
    return 'pin_locked';
  end if;
  if pin is not null and pin ~ '^[0-9]{6}$' and extensions.crypt(pin, p.pin_hash) = p.pin_hash then
    update public.point_pins set failed_tries = 0, locked_until = null where member_id = actor;
    return null;
  end if;
  if p.failed_tries + 1 >= s.pin_max_tries then
    update public.point_pins
    set failed_tries = 0, locked_until = now() + make_interval(mins => s.pin_lock_minutes)
    where member_id = actor;
    return 'pin_locked';
  end if;
  update public.point_pins set failed_tries = failed_tries + 1 where member_id = actor;
  return 'wrong_pin';
end;
$$;

create or replace function public._pt_pin_message(code text) returns text
language sql immutable as $$
  select case code
    when 'pin_not_set' then 'Set your points PIN first.'
    when 'pin_locked'  then 'Too many wrong PINs. Points are locked for a while; try again later.'
    else 'Wrong PIN.'
  end;
$$;

-- Moves points on one account and writes the history line.
-- The caller must already hold the lock on that account row.
create or replace function public._pt_post(
  member uuid, amt bigint, kind text, counterparty uuid, code uuid, note text
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  nb bigint;
begin
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts
  set balance = balance + amt, updated_at = now()
  where member_id = member
  returning balance into nb;
  perform set_config('anchorclub.pt_post', '', true);
  if nb is null then
    raise exception 'Points account not found';
  end if;
  insert into public.point_ledger
    (member_id, amount, balance_after, kind, counterparty_id, counterparty_label, code_id,
     actor_id, actor_email, note)
  values
    (member, amt, nb, kind, counterparty,
     case when counterparty is null then null else public._pt_label(counterparty) end,
     code, auth.uid(), (select email from public.profiles where id = auth.uid()), note);
  return nb;
end;
$$;

-- Expires the caller's own open codes that are past their time, refunding
-- Send codes. Skips codes another step is using, so it never waits on them.
-- Call it only after taking any other locks (or with none).
create or replace function public._pt_sweep_own(actor uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c record;
begin
  for c in
    select id, kind, amount from public.point_codes
    where creator_id = actor and status = 'open' and expires_at <= now()
    order by created_at
    for update skip locked
  loop
    update public.point_codes set status = 'expired', closed_at = now() where id = c.id;
    if c.kind = 'gift' then
      perform 1 from public.point_accounts where member_id = actor for update;
      perform public._pt_post(actor, c.amount, 'gift_refund', null, c.id, 'Send code expired');
    end if;
  end loop;
end;
$$;

-- One-time keys. Returns the earlier result for a repeated key, or null to go ahead.
create or replace function public._pt_idem_begin(actor uuid, key uuid, act text, req jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  op public.point_ops;
begin
  if key is null then
    return public._pt_err('key_required', 'Missing request key.');
  end if;
  insert into public.point_ops (actor_id, idem_key, action, request)
  values (actor, key, act, req)
  on conflict (actor_id, idem_key) do nothing;
  if found then
    return null;
  end if;
  select * into op from public.point_ops where actor_id = actor and idem_key = key;
  if op.action <> act or op.request <> req then
    return public._pt_err('key_reused', 'This request key was already used for something else.');
  end if;
  return coalesce(op.result, public._pt_err('in_progress', 'This request is still running.'));
end;
$$;

create or replace function public._pt_idem_end(actor uuid, key uuid, res jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.point_ops set result = res where actor_id = actor and idem_key = key;
  return res;
end;
$$;

-- Common checks for a member starting a points action.
create or replace function public._pt_actor_check(actor uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if actor is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if not (select transfers_enabled from public.point_settings) then
    return public._pt_err('transfers_off', 'Point transfers are switched off for now.');
  end if;
  if not public._pt_member_ok(actor) then
    return public._pt_err('not_allowed', 'Your points can''t be used right now. Please contact the club.');
  end if;
  if not public._pt_rate_hit(actor) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  return null;
end;
$$;

-- Points the member sent in the last 24 hours (transfers paid + Send codes not given back).
create or replace function public._pt_sent_24h(actor uuid) returns bigint
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select -sum(amount) from public.point_ledger
                   where member_id = actor and kind = 'transfer_out'
                     and created_at > now() - interval '24 hours'), 0)
       + coalesce((select sum(amount) from public.point_codes
                   where creator_id = actor and kind = 'gift' and status in ('open', 'used')
                     and created_at > now() - interval '24 hours'), 0);
$$;

-- Turns a code into its row, locked. Accepts the raw code or the whole QR text.
create or replace function public._pt_find_code(token text) returns uuid
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  t text := coalesce(token, '');
begin
  if t like 'ACPT1.%' then
    t := substr(t, 7);
  end if;
  if t !~ '^[A-Za-z0-9_-]{32}$' then
    return null;
  end if;
  return (select id from public.point_codes where token_hash = public._pt_hash(t));
end;
$$;

-- ---------------------------------------------------------------------
-- Member functions (called by the app)
-- ---------------------------------------------------------------------

-- My balance and status. Also gives back my expired Send codes.
create or replace function public.points_my() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  a public.point_accounts;
  p public.point_pins;
  s public.point_settings;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  perform public._pt_sweep_own(me);
  select * into a from public.point_accounts where member_id = me;
  select * into p from public.point_pins where member_id = me;
  select * into s from public.point_settings;
  return jsonb_build_object(
    'ok', true,
    'balance', coalesce(a.balance, 0),
    'frozen', coalesce(a.frozen, false),
    'can_use', public._pt_member_ok(me),
    'member_no', (select member_no from public.profiles where id = me),
    'name', (select name from public.profiles where id = me),
    'is_admin', public.is_admin(),
    'pin_set', p.pin_hash is not null,
    'pin_locked_until', case when p.locked_until > now() then p.locked_until end,
    'transfers_enabled', s.transfers_enabled,
    'max_per_transfer', s.max_per_transfer,
    'daily_send_limit', s.daily_send_limit,
    'sent_24h', public._pt_sent_24h(me),
    'request_minutes', s.request_minutes,
    'gift_minutes', s.gift_minutes
  );
end;
$$;

-- Set or change the points PIN. Needs the member's login password.
create or replace function public.points_set_pin(password text, new_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  p public.point_pins;
  enc text;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if not exists (select 1 from public.profiles where id = me and status = 'approved') then
    return public._pt_err('not_allowed', 'Your account must be approved first.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  if new_pin is null or new_pin !~ '^[0-9]{6}$' then
    return public._pt_err('bad_pin', 'The PIN must be 6 digits.');
  end if;
  if new_pin ~ '^(\d)\1{5}$' or new_pin in ('123456', '654321', '012345', '543210') then
    return public._pt_err('weak_pin', 'Please choose a PIN that is harder to guess.');
  end if;
  select * into s from public.point_settings;
  insert into public.point_pins (member_id) values (me) on conflict (member_id) do nothing;
  select * into p from public.point_pins where member_id = me for update;
  if p.locked_until is not null and p.locked_until > now() then
    return public._pt_err('pin_locked', public._pt_pin_message('pin_locked'));
  end if;
  select encrypted_password into enc from auth.users where id = me;
  if enc is null or password is null or extensions.crypt(password, enc) <> enc then
    if p.failed_tries + 1 >= s.pin_max_tries then
      update public.point_pins
      set failed_tries = 0, locked_until = now() + make_interval(mins => s.pin_lock_minutes)
      where member_id = me;
      return public._pt_err('pin_locked', public._pt_pin_message('pin_locked'));
    end if;
    update public.point_pins set failed_tries = failed_tries + 1 where member_id = me;
    return public._pt_err('wrong_password', 'Wrong password.');
  end if;
  update public.point_pins
  set pin_hash = extensions.crypt(new_pin, extensions.gen_salt('bf', 10)),
      failed_tries = 0, locked_until = null, updated_at = now()
  where member_id = me;
  return jsonb_build_object('ok', true);
end;
$$;

-- "Receive": make a one-time code asking for an amount.
create or replace function public.points_create_request(amount bigint, note text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'request',
           jsonb_build_object('amount', amount, 'note', note));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if amount is null or amount < 1 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif amount > s.max_per_transfer then
    res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.request_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, expires_at)
    values (public._pt_hash(tok), 'request', me, amount, nullif(trim(note), ''), exp)
    returning id into cid;
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp);
  end if;
  perform public._pt_sweep_own(me);
  -- Never keep the code itself in the saved result.
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$$;

-- "Send": lock points into a one-time code for another member to collect.
create or replace function public.points_create_gift(
  amount bigint, note text, for_member_no bigint, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  pin_err text;
  bal bigint;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'gift',
           jsonb_build_object('amount', amount, 'note', note, 'for', for_member_no));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  -- Lock my balance first, then check it.
  select balance into bal from public.point_accounts where member_id = me for update;
  pin_err := public._pt_check_pin(me, pin);
  if pin_err is not null then
    res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
  elsif amount is null or amount < 1 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif amount > s.max_per_transfer then
    res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif for_member_no is not null and not exists (
          select 1 from public.profiles where member_no = for_member_no and status = 'approved') then
    res := public._pt_err('no_such_member', 'No approved member has that Earth Card ID No.');
  elsif for_member_no is not null and for_member_no = (select member_no from public.profiles where id = me) then
    res := public._pt_err('self', 'You can''t send points to yourself.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  elsif public._pt_sent_24h(me) + amount > s.daily_send_limit then
    res := public._pt_err('daily_limit', 'This would go over your 24-hour limit of ' || s.daily_send_limit || ' points.');
  elsif bal < amount then
    res := public._pt_err('not_enough', 'You don''t have enough points.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.gift_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, for_member_no, expires_at)
    values (public._pt_hash(tok), 'gift', me, amount, nullif(trim(note), ''), for_member_no, exp)
    returning id into cid;
    bal := public._pt_post(me, -amount, 'gift_hold', null, cid, 'Points held in a Send code');
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp, 'balance', bal);
  end if;
  perform public._pt_sweep_own(me);
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$$;

-- What a scanned code is, before the member confirms. Changes nothing.
create or replace function public.points_preview(code text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  cid uuid;
  c public.point_codes;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  if cid is null then
    return public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  end if;
  select * into c from public.point_codes where id = cid;
  if c.creator_id = me then
    return public._pt_err('own_code', 'This is your own code. Show it to the other member.');
  end if;
  if c.status = 'used' then
    return public._pt_err('used', 'This code has already been used.');
  elsif c.status = 'cancelled' then
    return public._pt_err('cancelled', 'This code was cancelled.');
  elsif c.status = 'expired' or c.expires_at <= now() then
    return public._pt_err('expired', 'This code has expired.');
  end if;
  if c.kind = 'gift' and c.for_member_no is not null
     and c.for_member_no <> (select member_no from public.profiles where id = me) then
    return public._pt_err('not_for_you', 'This code is for another member.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'action', case c.kind when 'request' then 'pay' else 'collect' end,
    'amount', c.amount,
    'note', c.note,
    'other', public._pt_label(c.creator_id),
    'expires_at', c.expires_at,
    'needs_pin', c.kind = 'request'
  );
end;
$$;

-- Pay a "Receive" code.
create or replace function public.points_pay(code text, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  pin_err text;
  cid uuid;
  c public.point_codes;
  bal bigint;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'pay', jsonb_build_object('code', cid));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    -- Lock order: the code, then both balances in id order.
    select * into c from public.point_codes where id = cid for update;
    if c.kind <> 'request' then
      res := public._pt_err('wrong_kind', 'This is a Send code. Use Collect instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t pay your own code.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    else
      perform 1 from public.point_accounts where member_id in (me, c.creator_id)
      order by member_id for update;
      pin_err := public._pt_check_pin(me, pin);
      if pin_err is not null then
        res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
      elsif not public._pt_member_ok(c.creator_id) then
        res := public._pt_err('receiver_blocked', 'This member can''t receive points right now.');
      elsif c.amount > s.max_per_transfer then
        res := public._pt_err('over_limit', 'The most for one transfer is ' || s.max_per_transfer || ' points.');
      elsif public._pt_sent_24h(me) + c.amount > s.daily_send_limit then
        res := public._pt_err('daily_limit', 'This would go over your 24-hour limit of ' || s.daily_send_limit || ' points.');
      elsif (select balance from public.point_accounts where member_id = me) < c.amount then
        res := public._pt_err('not_enough', 'You don''t have enough points.');
      else
        bal := public._pt_post(me, -c.amount, 'transfer_out', c.creator_id, c.id, c.note);
        perform public._pt_post(c.creator_id, c.amount, 'transfer_in', me, c.id, c.note);
        update public.point_codes
        set status = 'used', used_by = me, used_by_label = public._pt_label(me),
            used_at = now(), closed_at = now()
        where id = c.id;
        res := jsonb_build_object('ok', true, 'amount', c.amount, 'balance', bal,
                                  'other', public._pt_label(c.creator_id));
      end if;
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- Collect a "Send" code.
create or replace function public.points_claim(code text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  cid uuid;
  c public.point_codes;
  bal bigint;
begin
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'claim', jsonb_build_object('code', cid));
  if res is not null then return res; end if;

  if cid is null then
    res := public._pt_err('not_found', 'This isn''t a valid AnchorClub points code.');
  else
    select * into c from public.point_codes where id = cid for update;
    if c.kind <> 'gift' then
      res := public._pt_err('wrong_kind', 'This is a Receive code. Use Pay instead.');
    elsif c.creator_id = me then
      res := public._pt_err('self', 'You can''t collect your own code. Cancel it to get the points back.');
    elsif c.status <> 'open' then
      res := public._pt_err(c.status, 'This code has already been ' || c.status || '.');
    elsif c.expires_at <= now() then
      res := public._pt_err('expired', 'This code has expired.');
    elsif c.for_member_no is not null
          and c.for_member_no <> (select member_no from public.profiles where id = me) then
      res := public._pt_err('not_for_you', 'This code is for another member.');
    elsif not public._pt_member_ok(c.creator_id) then
      res := public._pt_err('sender_blocked', 'This code can''t be collected right now.');
    else
      perform 1 from public.point_accounts where member_id = me for update;
      bal := public._pt_post(me, c.amount, 'gift_claim', c.creator_id, c.id, c.note);
      update public.point_codes
      set status = 'used', used_by = me, used_by_label = public._pt_label(me),
          used_at = now(), closed_at = now()
      where id = c.id;
      res := jsonb_build_object('ok', true, 'amount', c.amount, 'balance', bal,
                                'other', public._pt_label(c.creator_id));
    end if;
  end if;
  perform public._pt_sweep_own(me);
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- Cancel one of my open codes. A Send code gives the points back.
-- Allowed even when transfers are switched off or the member is frozen.
create or replace function public.points_cancel(code_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.point_codes;
  bal bigint;
begin
  if me is null then
    return public._pt_err('not_signed_in', 'Please log in.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  select * into c from public.point_codes where id = code_id and creator_id = me for update;
  if not found then
    return public._pt_err('not_found', 'Code not found.');
  end if;
  if c.status <> 'open' then
    return public._pt_err(c.status, 'This code has already been ' || c.status || '.');
  end if;
  update public.point_codes
  set status = case when c.expires_at <= now() then 'expired' else 'cancelled' end, closed_at = now()
  where id = c.id;
  if c.kind = 'gift' then
    perform 1 from public.point_accounts where member_id = me for update;
    bal := public._pt_post(me, c.amount, 'gift_refund', null, c.id, 'Send code cancelled');
  end if;
  perform public._pt_sweep_own(me);
  return jsonb_build_object('ok', true, 'refunded', case when c.kind = 'gift' then c.amount else 0 end,
                            'balance', (select balance from public.point_accounts where member_id = me));
end;
$$;

-- ---------------------------------------------------------------------
-- Admin functions
-- ---------------------------------------------------------------------

-- Add (positive) or remove (negative) points, with a reason.
create or replace function public.points_admin_adjust(target uuid, amount bigint, reason text, idem_key uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  bal bigint;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can add or remove points.');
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
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    select balance into bal from public.point_accounts where member_id = target for update;
    if amount < 0 and bal < -amount then
      res := public._pt_err('not_enough', 'This member only has ' || bal || ' points.');
    else
      bal := public._pt_post(target, amount,
               case when amount > 0 then 'admin_issue' else 'admin_remove' end,
               null, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

create or replace function public.points_admin_freeze(target uuid, do_freeze boolean, reason text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can freeze points.');
  end if;
  if do_freeze is null or not exists (select 1 from public.point_accounts where member_id = target) then
    return public._pt_err('not_found', 'Member not found.');
  end if;
  update public.point_accounts
  set frozen = do_freeze, frozen_reason = case when do_freeze then nullif(trim(reason), '') end, updated_at = now()
  where member_id = target;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action, detail)
  values (me, (select email from public.profiles where id = me), target,
          case when do_freeze then 'freeze' else 'unfreeze' end, nullif(trim(reason), ''));
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.points_admin_clear_pin(target uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can clear a PIN.');
  end if;
  delete from public.point_pins where member_id = target;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action)
  values (me, (select email from public.profiles where id = me), target, 'clear_pin');
  return jsonb_build_object('ok', true);
end;
$$;

-- Change limits. Pass only the settings to change, e.g. {"max_per_transfer": 1000000}.
create or replace function public.points_admin_set_settings(changes jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  k text;
  allowed text[] := array['transfers_enabled', 'max_per_transfer', 'daily_send_limit', 'request_minutes',
                          'gift_minutes', 'max_open_codes', 'actions_per_minute', 'pin_max_tries',
                          'pin_lock_minutes'];
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can change point settings.');
  end if;
  if changes is null or jsonb_typeof(changes) <> 'object' then
    return public._pt_err('bad_settings', 'No settings given.');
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
      updated_by_email = (select email from public.profiles where id = me);
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range then
    return public._pt_err('bad_settings', 'A setting is outside its allowed range.');
  end;
  insert into public.point_admin_log (admin_id, admin_email, action, detail)
  values (me, (select email from public.profiles where id = me), 'settings', changes::text);
  return jsonb_build_object('ok', true);
end;
$$;

-- Cancel any member's open code (for example before deleting a member).
create or replace function public.points_admin_cancel_code(code_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  c public.point_codes;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can cancel other members'' codes.');
  end if;
  select * into c from public.point_codes where id = code_id for update;
  if not found then
    return public._pt_err('not_found', 'Code not found.');
  end if;
  if c.status <> 'open' then
    return public._pt_err(c.status, 'This code has already been ' || c.status || '.');
  end if;
  update public.point_codes set status = 'cancelled', closed_at = now() where id = c.id;
  if c.kind = 'gift' then
    perform 1 from public.point_accounts where member_id = c.creator_id for update;
    perform public._pt_post(c.creator_id, c.amount, 'gift_refund', null, c.id, 'Send code cancelled by an admin');
  end if;
  insert into public.point_admin_log (admin_id, admin_email, member_id, action, detail)
  values (me, (select email from public.profiles where id = me), c.creator_id, 'cancel_code', c.id::text);
  return jsonb_build_object('ok', true);
end;
$$;

-- Expire every member's past-due codes and give Send points back.
-- One code at a time, skipping any in use, so it never waits on a transfer.
create or replace function public.points_admin_sweep() returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  n integer := 0;
  c record;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run this.');
  end if;
  for c in
    select id, kind, amount, creator_id from public.point_codes
    where status = 'open' and expires_at <= now()
    order by creator_id, created_at
    for update skip locked
  loop
    update public.point_codes set status = 'expired', closed_at = now() where id = c.id;
    if c.kind = 'gift' then
      perform 1 from public.point_accounts where member_id = c.creator_id for update;
      perform public._pt_post(c.creator_id, c.amount, 'gift_refund', null, c.id, 'Send code expired');
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'expired', n);
end;
$$;

-- Balance check: each balance equals its history, and points added minus
-- removed equal all balances plus points held in open Send codes.
create or replace function public.points_admin_audit() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  issued bigint;
  balances bigint;
  held bigint;
  bad jsonb;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove');
  select coalesce(sum(balance), 0) into balances from public.point_accounts;
  select coalesce(sum(amount), 0) into held from public.point_codes where kind = 'gift' and status = 'open';
  select coalesce(jsonb_agg(jsonb_build_object('member', public._pt_label(x.member_id),
                                               'balance', x.balance, 'history', x.hist)), '[]'::jsonb)
  into bad
  from (select a.member_id, a.balance, coalesce(sum(l.amount), 0) as hist
        from public.point_accounts a
        left join public.point_ledger l on l.member_id = a.member_id
        group by a.member_id, a.balance
        having a.balance <> coalesce(sum(l.amount), 0)) x;
  return jsonb_build_object(
    'ok', true,
    'balanced', issued = balances + held and jsonb_array_length(bad) = 0,
    'issued', issued, 'balances', balances, 'held_in_codes', held,
    'mismatched_members', bad,
    'checked_at', now());
end;
$$;

-- Members' balances for the admin list.
create or replace function public.points_admin_accounts()
returns table (member_id uuid, name text, email text, member_no bigint, status text,
               balance bigint, frozen boolean, pin_set boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see all balances';
  end if;
  return query
    select p.id, p.name, p.email, p.member_no, p.status::text, a.balance, a.frozen,
           exists (select 1 from public.point_pins pp where pp.member_id = p.id and pp.pin_hash is not null)
    from public.profiles p
    join public.point_accounts a on a.member_id = p.id
    order by p.member_no;
end;
$$;

-- ---------------------------------------------------------------------
-- Access: read-only tables, functions only for signed-in members
-- ---------------------------------------------------------------------
alter table public.point_settings  enable row level security;
alter table public.point_accounts  enable row level security;
alter table public.point_ledger    enable row level security;
alter table public.point_codes     enable row level security;
alter table public.point_pins      enable row level security;
alter table public.point_ops       enable row level security;
alter table public.point_rate      enable row level security;
alter table public.point_admin_log enable row level security;

revoke all on public.point_settings, public.point_accounts, public.point_ledger, public.point_codes,
              public.point_pins, public.point_ops, public.point_rate, public.point_admin_log
  from anon, authenticated;

grant select on public.point_settings to authenticated;
grant select on public.point_accounts to authenticated;
grant select on public.point_ledger to authenticated;
grant select (id, kind, creator_id, amount, note, for_member_no, status, created_at, expires_at,
              used_by_label, used_at, closed_at)
  on public.point_codes to authenticated;
grant select on public.point_admin_log to authenticated;

drop policy if exists "read point settings" on public.point_settings;
create policy "read point settings" on public.point_settings
  for select to authenticated using (true);

drop policy if exists "read own points or admin" on public.point_accounts;
create policy "read own points or admin" on public.point_accounts
  for select to authenticated using (member_id = auth.uid() or public.is_admin());

drop policy if exists "read own history or admin" on public.point_ledger;
create policy "read own history or admin" on public.point_ledger
  for select to authenticated using (member_id = auth.uid() or public.is_admin());

drop policy if exists "read own codes or admin" on public.point_codes;
create policy "read own codes or admin" on public.point_codes
  for select to authenticated using (creator_id = auth.uid() or public.is_admin());

drop policy if exists "admins read points log" on public.point_admin_log;
create policy "admins read points log" on public.point_admin_log
  for select to authenticated using (public.is_admin());
-- point_pins, point_ops and point_rate: no policies, so nobody reads them through the website.

-- Internal helpers: nobody calls them through the website.
do $$
declare f text;
begin
  foreach f in array array[
    'public._pt_ledger_append_only()', 'public._pt_guard_balance()', 'public._pt_guard_delete()',
    'public._pt_new_account()', 'public._pt_err(text, text)', 'public._pt_label(uuid)',
    'public._pt_member_ok(uuid)', 'public._pt_hash(text)', 'public._pt_new_token()',
    'public._pt_rate_hit(uuid)', 'public._pt_check_pin(uuid, text)', 'public._pt_pin_message(text)',
    'public._pt_post(uuid, bigint, text, uuid, uuid, text)', 'public._pt_sweep_own(uuid)',
    'public._pt_idem_begin(uuid, uuid, text, jsonb)', 'public._pt_idem_end(uuid, uuid, jsonb)',
    'public._pt_actor_check(uuid)', 'public._pt_sent_24h(uuid)', 'public._pt_find_code(text)']
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;

  foreach f in array array[
    'public.points_my()', 'public.points_set_pin(text, text)',
    'public.points_create_request(bigint, text, uuid)',
    'public.points_create_gift(bigint, text, bigint, text, uuid)',
    'public.points_preview(text)', 'public.points_pay(text, text, uuid)',
    'public.points_claim(text, uuid)', 'public.points_cancel(uuid)',
    'public.points_admin_adjust(uuid, bigint, text, uuid)',
    'public.points_admin_freeze(uuid, boolean, text)', 'public.points_admin_clear_pin(uuid)',
    'public.points_admin_set_settings(jsonb)', 'public.points_admin_cancel_code(uuid)',
    'public.points_admin_sweep()', 'public.points_admin_audit()', 'public.points_admin_accounts()']
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

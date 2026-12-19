-- =====================================================================
-- AnchorClub — Super Admin and top-ups
-- (run once in Supabase -> SQL Editor, AFTER 001-012). Safe to re-run.
-- Design and security check: docs/topups.md
--
-- What it adds
-- * Super Admin (SA): one account, marked by profiles.is_super_admin.
--   It can only be set in the Supabase SQL Editor (database owner). The
--   website, the phone app and the password-reset Edge Function can't change
--   it, and at most one SA can exist. Admins can't reject the SA, remove the
--   SA's admin access, or reset the SA's password (the Edge Function already
--   refuses every admin).
-- * Top-up stock: a second balance on point_accounts, used by admins only to
--   top up members. It can't be spent, paid by QR or moved into the admin's
--   own points.
-- * Only the SA creates points:
--     SA -> admin stock   (QR: the admin shows a "stock" code, the SA scans
--                          and confirms with a PIN; or from the admin screen)
--     SA -> member points (the member shows a Receive code, the SA scans)
--     admin stock -> member points (the member shows a Receive code, the
--                          admin scans in Top up mode; or from the admin screen)
--   Every top-up needs the giver's 6-digit points PIN. Points always land
--   with whoever made the QR code.
-- * An admin can take back only points they themselves topped up to that
--   member; those go back into their stock. Only the SA deletes points or
--   takes stock back.
-- * Only the SA changes point settings. Any admin can still switch
--   transfers OFF in an emergency.
-- * The balance check adds stock: points created = balances + stock +
--   points held in open Send codes.
-- * One balance (section 8): a membership type's points go into the member's
--   points balance. When a member is approved, or moved up to a type worth
--   more, the difference is added, once: moving down takes nothing away and
--   moving back up adds only what was never added before. An admin's change
--   takes those points from their top-up stock; the SA's change creates them.
--   Only the SA changes how many points each type is worth.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Super Admin flag
-- ---------------------------------------------------------------------
alter table public.profiles add column if not exists is_super_admin boolean not null default false;

alter table public.profiles drop constraint if exists profiles_super_admin_is_admin;
alter table public.profiles add constraint profiles_super_admin_is_admin
  check (not is_super_admin or is_admin);

create unique index if not exists profiles_one_super_admin on public.profiles ((true)) where is_super_admin;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_super_admin and is_admin and status = 'approved'
                   from public.profiles where id = auth.uid()), false);
$$;
revoke execute on function public.is_super_admin() from public, anon;
grant  execute on function public.is_super_admin() to authenticated;

-- Second lock (from 011, with 012's nationality): from the website a member may
-- still only change name and phone. is_super_admin is added to the list.
create or replace function public.guard_profile_columns()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.id, new.email, new.status, new.is_admin, new.tier, new.membership_type,
          new.must_change_password, new.registered_at, new.consent_at, new.nationality,
          new.is_super_admin)
         is distinct from
         (old.id, old.email, old.status, old.is_admin, old.tier, old.membership_type,
          old.must_change_password, old.registered_at, old.consent_at, old.nationality,
          old.is_super_admin) then
    raise exception 'You can only change your name and phone here.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_profile_columns() from public, anon, authenticated;

-- Only the database owner (SQL Editor) may set or clear Super Admin. This also
-- stops the Edge Function's service_role and any security definer function
-- that isn't owned by the database owner.
create or replace function public.guard_super_admin()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.is_super_admin and tg_op = 'INSERT' then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  if tg_op = 'UPDATE' and new.is_super_admin is distinct from old.is_super_admin
     and current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'Super Admin can only be set in the Supabase SQL Editor.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_super_admin() from public, anon, authenticated;

drop trigger if exists guard_super_admin on public.profiles;
create trigger guard_super_admin
  before insert or update on public.profiles
  for each row execute function public.guard_super_admin();

-- Change log: Super Admin on and off are recorded too.
alter table public.member_changes drop constraint if exists member_changes_field_check;
alter table public.member_changes add constraint member_changes_field_check
  check (field in ('joined', 'status', 'admin', 'tier', 'password', 'type', 'nationality', 'super_admin'));

create or replace function public.log_super_admin_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.is_super_admin is distinct from old.is_super_admin then
    insert into public.member_changes (changed_by, changed_by_email, member_id, member_email, field, old_value, new_value)
    values (auth.uid(), (select email from public.profiles where id = auth.uid()),
            new.id, new.email, 'super_admin', old.is_super_admin::text, new.is_super_admin::text);
  end if;
  return new;
end;
$$;
revoke execute on function public.log_super_admin_change() from public, anon, authenticated;

drop trigger if exists log_super_admin_change on public.profiles;
create trigger log_super_admin_change
  after update of is_super_admin on public.profiles
  for each row execute function public.log_super_admin_change();

-- Admins can't change the Super Admin's status.
create or replace function public.set_member_status(target uuid, new_status public.member_status)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can approve members';
  end if;
  if new_status is null then
    raise exception 'Status is required';
  end if;
  if target = auth.uid() then
    raise exception 'You cannot change your own status';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if (select is_super_admin from public.profiles where id = target) then
    raise exception 'The Super Admin''s status can only be changed in Supabase';
  end if;
  update public.profiles set status = new_status where id = target;
  if new_status = 'approved' then
    -- Approval is the gate, so let them log in even if "Confirm email" is on.
    update auth.users set email_confirmed_at = now()
    where id = target and email_confirmed_at is null;
    -- One balance: their membership type's points go into their balance (section 8).
    perform public._pt_credit_type(target);
  end if;
end;
$$;
revoke execute on function public.set_member_status(uuid, public.member_status) from public, anon;
grant execute on function public.set_member_status(uuid, public.member_status) to authenticated;

-- Admins can't remove the Super Admin's admin access, and an admin holding
-- top-up stock keeps admin access until the Super Admin takes the stock back.
create or replace function public.set_member_admin(target uuid, make_admin boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change admin access';
  end if;
  if make_admin is null then
    raise exception 'make_admin must be true or false';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if make_admin and (select status from public.profiles where id = target) <> 'approved' then
    raise exception 'Approve this member before making them an admin';
  end if;
  if not make_admin then
    if target = auth.uid() then
      raise exception 'You cannot remove your own admin access';
    end if;
    if (select is_super_admin from public.profiles where id = target) then
      raise exception 'The Super Admin''s admin access can only be changed in Supabase';
    end if;
    if coalesce((select stock from public.point_accounts where member_id = target), 0) > 0 then
      raise exception 'This admin still holds top-up stock. The Super Admin must take it back first.';
    end if;
    -- Lock the admin rows so two admins removing each other at the same time
    -- cannot leave the club with no admin.
    perform 1 from public.profiles where is_admin for update;
    if (select count(*) from public.profiles where is_admin and status = 'approved' and id <> target) < 1 then
      raise exception 'At least one admin is required';
    end if;
  end if;
  update public.profiles set is_admin = make_admin where id = target;
end;
$$;
revoke execute on function public.set_member_admin(uuid, boolean) from public, anon;
grant execute on function public.set_member_admin(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 2. Top-up stock, new history kinds, new QR code kind
-- ---------------------------------------------------------------------
alter table public.point_accounts add column if not exists stock bigint not null default 0;
-- The most membership-type points ever added to this member's balance (section 8).
alter table public.point_accounts add column if not exists type_credited bigint not null default 0;
alter table public.point_accounts drop constraint if exists point_accounts_stock_range;
alter table public.point_accounts add constraint point_accounts_stock_range
  check (stock between 0 and 999999999999999);

-- Which balance a history line moved: the member's points or an admin's stock.
alter table public.point_ledger add column if not exists account text not null default 'points';
alter table public.point_ledger drop constraint if exists point_ledger_account_check;
alter table public.point_ledger add constraint point_ledger_account_check
  check (account in ('points', 'stock'));

alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check check (kind in (
  'admin_issue', 'admin_remove',               -- points created / deleted (the SA only, from 013)
  'transfer_out', 'transfer_in',
  'gift_hold', 'gift_claim', 'gift_refund',
  'stock_issue', 'stock_remove',               -- stock created / deleted by the SA
  'topup_out', 'topup_in',                     -- admin's stock -> member's points
  'topup_reverse', 'topup_return',             -- member's points -> back to that admin's stock
  'type_issue', 'type_in'));                   -- membership type points: created by the SA / from an admin's stock

alter table public.point_codes drop constraint if exists point_codes_kind_check;
alter table public.point_codes add constraint point_codes_kind_check
  check (kind in ('request', 'gift', 'stock_request'));

-- Stock, like the balance, only changes inside the posting functions.
create or replace function public._pt_guard_balance() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    if new.balance <> 0 or new.stock <> 0 or new.type_credited <> 0 then
      raise exception 'A new points account starts at 0';
    end if;
    return new;
  end if;
  if (new.balance is distinct from old.balance or new.stock is distinct from old.stock
      or new.type_credited is distinct from old.type_credited)
     and coalesce(current_setting('anchorclub.pt_post', true), '') <> '1' then
    raise exception 'Points balances can only change through the points functions';
  end if;
  if new.member_id is distinct from old.member_id then
    raise exception 'A points account cannot move to another member';
  end if;
  return new;
end;
$$;

create or replace function public._pt_guard_delete() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if old.balance <> 0 then
    raise exception 'This member still has % points. An admin must remove them first.', old.balance;
  end if;
  if old.stock <> 0 then
    raise exception 'This admin still holds % top-up stock. The Super Admin must take it back first.', old.stock;
  end if;
  if exists (select 1 from public.point_codes
             where creator_id = old.member_id and kind = 'gift' and status = 'open') then
    raise exception 'This member has an open Send code holding points. Cancel it first.';
  end if;
  return old;
end;
$$;

-- Moves an admin's stock and writes the history line (account 'stock').
-- The caller must already hold the lock on that account row.
create or replace function public._pt_post_stock(
  member uuid, amt bigint, kind text, counterparty uuid, code uuid, note text
) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  nb bigint;
begin
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts
  set stock = stock + amt, updated_at = now()
  where member_id = member
  returning stock into nb;
  perform set_config('anchorclub.pt_post', '', true);
  if nb is null then
    raise exception 'Points account not found';
  end if;
  insert into public.point_ledger
    (member_id, account, amount, balance_after, kind, counterparty_id, counterparty_label, code_id,
     actor_id, actor_email, note)
  values
    (member, 'stock', amt, nb, kind, counterparty,
     case when counterparty is null then null else public._pt_label(counterparty) end,
     code, auth.uid(), (select email from public.profiles where id = auth.uid()), note);
  return nb;
end;
$$;

-- An approved admin who isn't the SA and whose points aren't frozen: who can hold stock.
create or replace function public._pt_stock_holder_ok(member uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select p.is_admin and not p.is_super_admin and p.status = 'approved' and not a.frozen
                   from public.profiles p join public.point_accounts a on a.member_id = p.id
                   where p.id = member), false);
$$;

-- ---------------------------------------------------------------------
-- 3. Top-ups by QR
-- ---------------------------------------------------------------------

-- An admin asks the SA for stock: a one-time code the SA scans.
create or replace function public.points_create_stock_request(amount bigint, note text, idem_key uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  s public.point_settings;
  res jsonb;
  tok text;
  cid uuid;
  exp timestamptz;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins hold top-up stock.');
  end if;
  if public.is_super_admin() then
    return public._pt_err('super_admin', 'The Super Admin doesn''t need stock.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  res := public._pt_idem_begin(me, idem_key, 'stock_request',
           jsonb_build_object('amount', amount, 'note', note));
  if res is not null then return res; end if;

  select * into s from public.point_settings;
  if amount is null or amount < 1 or amount > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount of at least 1 point.');
  elsif note is not null and char_length(note) > 50 then
    res := public._pt_err('bad_note', 'The note can be up to 50 characters.');
  elsif (select count(*) from public.point_codes
         where creator_id = me and status = 'open' and expires_at > now()) >= s.max_open_codes then
    res := public._pt_err('too_many_codes', 'You have too many open codes. Cancel one first.');
  else
    tok := public._pt_new_token();
    exp := now() + make_interval(mins => s.request_minutes);
    insert into public.point_codes (token_hash, kind, creator_id, amount, note, expires_at)
    values (public._pt_hash(tok), 'stock_request', me, amount, nullif(trim(note), ''), exp)
    returning id into cid;
    res := jsonb_build_object('ok', true, 'code_id', cid, 'qr', 'ACPT1.' || tok,
                              'amount', amount, 'expires_at', exp);
  end if;
  perform public._pt_sweep_own(me);
  perform public._pt_idem_end(me, idem_key, res - 'qr' || jsonb_build_object('qr_shown_once', true));
  return res;
end;
$$;

-- What a scanned code is. Adds stock codes and tells admins they can top up.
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
  if c.kind = 'stock_request' and not public.is_super_admin() then
    return public._pt_err('super_admin_only', 'Only the Super Admin can give top-up stock.');
  end if;
  if c.kind = 'gift' and c.for_member_no is not null
     and c.for_member_no <> (select member_no from public.profiles where id = me) then
    return public._pt_err('not_for_you', 'This code is for another member.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'action', case c.kind when 'request' then 'pay' when 'gift' then 'collect' else 'give_stock' end,
    'amount', c.amount,
    'note', c.note,
    'other', public._pt_label(c.creator_id),
    'expires_at', c.expires_at,
    'needs_pin', c.kind <> 'gift',
    -- Admins may pay a Receive code from their top-up stock instead (the SA creates the points).
    'can_top_up', c.kind = 'request' and public.is_admin(),
    'stock', (select stock from public.point_accounts where member_id = me),
    'is_super_admin', public.is_super_admin()
  );
end;
$$;

-- Top up by QR. A Receive code: an admin pays it from their stock, the SA
-- creates the points. A stock code: only the SA, creating stock for that admin.
create or replace function public.points_topup_pay(code text, pin text, idem_key uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  cid uuid;
  c public.point_codes;
  bal bigint;
  left_stock bigint;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can top up.');
  end if;
  res := public._pt_actor_check(me);
  if res is not null then return res; end if;
  cid := public._pt_find_code(code);
  res := public._pt_idem_begin(me, idem_key, 'topup', jsonb_build_object('code', cid));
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
        if c.kind = 'stock_request' then
          bal := public._pt_post_stock(c.creator_id, c.amount, 'stock_issue', me, c.id, c.note);
        elsif sa then
          bal := public._pt_post(c.creator_id, c.amount, 'admin_issue', me, c.id, c.note);
        else
          left_stock := public._pt_post_stock(me, -c.amount, 'topup_out', c.creator_id, c.id, c.note);
          bal := public._pt_post(c.creator_id, c.amount, 'topup_in', me, c.id, c.note);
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
$$;

-- ---------------------------------------------------------------------
-- 4. Top-ups without meeting (admin screens). Same rules, PIN needed.
-- ---------------------------------------------------------------------

-- Replaces the 4-argument version from 009, which let any admin create points.
drop function if exists public.points_admin_adjust(uuid, bigint, text, uuid);

-- Positive: top up. Negative: remove. An admin tops up from their stock and
-- may take back only what they topped up to that member (it returns to their
-- stock); the SA creates and deletes points.
create or replace function public.points_admin_adjust(
  target uuid, amount bigint, reason text, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  sa boolean := public.is_super_admin();
  res jsonb;
  pin_err text;
  bal bigint;
  my_stock bigint;
  given bigint;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can add or remove points.');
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
               null, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'created', amount > 0);
    elsif amount > 0 then
      my_stock := public._pt_post_stock(me, -amount, 'topup_out', target, null, trim(reason));
      bal := public._pt_post(target, amount, 'topup_in', me, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    else
      bal := public._pt_post(target, amount, 'topup_reverse', me, null, trim(reason));
      my_stock := public._pt_post_stock(me, -amount, 'topup_return', target, null, trim(reason));
      res := jsonb_build_object('ok', true, 'balance', bal, 'stock', my_stock);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- SA only: give stock to an admin (positive) or take it back (negative).
create or replace function public.points_sa_stock(
  target uuid, amount bigint, reason text, pin text, idem_key uuid
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  res jsonb;
  pin_err text;
  st bigint;
begin
  if not public.is_super_admin() then
    return public._pt_err('super_admin_only', 'Only the Super Admin can give or take back top-up stock.');
  end if;
  if not public._pt_rate_hit(me) then
    return public._pt_err('too_fast', 'Too many tries. Please wait a minute.');
  end if;
  res := public._pt_idem_begin(me, idem_key, 'sa_stock',
           jsonb_build_object('target', target, 'amount', amount, 'reason', reason));
  if res is not null then return res; end if;

  if target is null or not exists (select 1 from public.point_accounts where member_id = target) then
    res := public._pt_err('not_found', 'Member not found.');
  elsif target = me then
    res := public._pt_err('self', 'The Super Admin doesn''t need stock.');
  elsif amount is null or amount = 0 or abs(amount) > 999999999999 then
    res := public._pt_err('bad_amount', 'Enter an amount other than 0.');
  elsif reason is null or char_length(trim(reason)) < 3 or char_length(reason) > 200 then
    res := public._pt_err('bad_reason', 'Give a reason (3 to 200 characters).');
  else
    perform 1 from public.point_accounts where member_id in (me, target) order by member_id for update;
    pin_err := public._pt_check_pin(me, pin);
    select stock into st from public.point_accounts where member_id = target;
    if pin_err is not null then
      res := public._pt_err(pin_err, public._pt_pin_message(pin_err));
    elsif amount > 0 and not public._pt_stock_holder_ok(target) then
      res := public._pt_err('not_admin_target', 'Only an approved admin whose points aren''t on hold can hold stock.');
    elsif amount < 0 and st < -amount then
      res := public._pt_err('not_enough_stock', 'This admin only holds ' || st || ' stock.');
    else
      st := public._pt_post_stock(target, amount,
              case when amount > 0 then 'stock_issue' else 'stock_remove' end,
              me, null, trim(reason));
      res := jsonb_build_object('ok', true, 'stock', st);
    end if;
  end if;
  return public._pt_idem_end(me, idem_key, res);
end;
$$;

-- ---------------------------------------------------------------------
-- 5. Settings: the SA only. Any admin may still switch transfers off.
-- ---------------------------------------------------------------------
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
  if not public.is_super_admin() and changes <> '{"transfers_enabled": false}'::jsonb then
    return public._pt_err('super_admin_only',
             'Only the Super Admin can change point settings. Admins can switch transfers off.');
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

-- ---------------------------------------------------------------------
-- 6. Reading: my stock, everyone's stock, the bigger balance check
-- ---------------------------------------------------------------------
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
    'stock', coalesce(a.stock, 0),
    'frozen', coalesce(a.frozen, false),
    'can_use', public._pt_member_ok(me),
    'member_no', (select member_no from public.profiles where id = me),
    'name', (select name from public.profiles where id = me),
    'is_admin', public.is_admin(),
    'is_super_admin', public.is_super_admin(),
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

-- The return columns change, so the old version is dropped first.
drop function if exists public.points_admin_accounts();
create function public.points_admin_accounts()
returns table (member_id uuid, name text, email text, member_no bigint, status text,
               balance bigint, frozen boolean, pin_set boolean,
               stock bigint, is_admin boolean, is_super_admin boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can see all balances';
  end if;
  return query
    select p.id, p.name, p.email, p.member_no, p.status::text, a.balance, a.frozen,
           exists (select 1 from public.point_pins pp where pp.member_id = p.id and pp.pin_hash is not null),
           a.stock, p.is_admin, p.is_super_admin
    from public.profiles p
    join public.point_accounts a on a.member_id = p.id
    order by p.member_no;
end;
$$;

-- Balance check: each balance and each stock equals its own history, and the
-- points created (minus deleted) equal all balances + all stock + points held
-- in open Send codes.
create or replace function public.points_admin_audit() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  issued bigint;
  by_sa bigint;
  balances bigint;
  stocks bigint;
  held bigint;
  bad jsonb;
begin
  if not public.is_admin() then
    return public._pt_err('not_admin', 'Only admins can run the balance check.');
  end if;
  select coalesce(sum(amount), 0) into issued from public.point_ledger
  where kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  select coalesce(sum(l.amount), 0) into by_sa from public.point_ledger l
  join public.profiles p on p.id = l.actor_id and p.is_super_admin
  where l.kind in ('admin_issue', 'admin_remove', 'stock_issue', 'stock_remove', 'type_issue');
  select coalesce(sum(balance), 0), coalesce(sum(stock), 0) into balances, stocks from public.point_accounts;
  select coalesce(sum(amount), 0) into held from public.point_codes where kind = 'gift' and status = 'open';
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
    'balanced', issued = balances + stocks + held and jsonb_array_length(bad) = 0,
    'issued', issued, 'created_by_super_admin', by_sa,
    'balances', balances, 'stock', stocks, 'held_in_codes', held,
    'mismatched_members', bad,
    'checked_at', now());
end;
$$;

-- ---------------------------------------------------------------------
-- 8. One balance: membership type points go into the points balance
-- ---------------------------------------------------------------------

-- Adds what the member's current type is worth above what was ever added
-- before. The SA (or the SQL Editor, with nobody logged in) creates those
-- points; an admin gives them from their top-up stock, and the change is
-- refused when the stock is too small. Returns the points added.
create or replace function public._pt_credit_type(member uuid) returns bigint
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := auth.uid();
  p public.profiles;
  worth bigint;
  done bigint;
  due bigint;
  st bigint;
  note text;
begin
  select * into p from public.profiles where id = member;
  if not found or p.status <> 'approved' then
    return 0;
  end if;
  select points into worth from public.membership_types where type = p.membership_type;
  perform 1 from public.point_accounts where member_id in (member, me) order by member_id for update;
  select type_credited into done from public.point_accounts where member_id = member;
  if worth is null or done is null then
    return 0;
  end if;
  due := greatest(0, worth - done);
  if due = 0 then
    return 0;
  end if;
  note := 'Membership: ' || initcap(p.membership_type::text);
  if me is null or public.is_super_admin() then
    perform public._pt_post(member, due, 'type_issue', null, null, note);
  elsif public.is_admin() then
    select stock into st from public.point_accounts where member_id = me;
    if coalesce(st, 0) < due then
      raise exception '% membership adds % points to this member''s balance, from your top-up stock. You hold % points. Ask the Super Admin for more, or ask the Super Admin to make this change.',
        initcap(p.membership_type::text), due, coalesce(st, 0);
    end if;
    perform public._pt_post_stock(me, -due, 'topup_out', member, null, note);
    perform public._pt_post(member, due, 'type_in', me, null, note);
  else
    raise exception 'Only admins can change membership types';
  end if;
  perform set_config('anchorclub.pt_post', '1', true);
  update public.point_accounts set type_credited = done + due where member_id = member;
  perform set_config('anchorclub.pt_post', '', true);
  return due;
end;
$$;

-- Changing a member's type adds its points (above what was added before).
-- Nobody changes their own type: it would move points to themselves.
create or replace function public.set_member_type(target uuid, new_type public.membership_type)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then
    raise exception 'Only admins can change membership types';
  end if;
  if new_type is null then
    raise exception 'Membership type is required';
  end if;
  if not exists (select 1 from public.profiles where id = target) then
    raise exception 'Member not found';
  end if;
  if target = auth.uid() then
    raise exception 'Another admin must change your own membership type';
  end if;
  update public.profiles set membership_type = new_type where id = target;
  perform public._pt_credit_type(target);
end;
$$;
revoke execute on function public.set_member_type(uuid, public.membership_type) from public, anon;
grant execute on function public.set_member_type(uuid, public.membership_type) to authenticated;

-- What each type is worth decides how many points are added, so only the SA changes it.
create or replace function public.set_membership_points(target_type public.membership_type, new_points bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_super_admin() then
    raise exception 'Only the Super Admin can change membership points';
  end if;
  if target_type is null or new_points is null then
    raise exception 'Type and points are required';
  end if;
  update public.membership_types
  set points = new_points, updated_at = now(),
      updated_by_email = (select email from public.profiles where id = auth.uid())
  where type = target_type and points is distinct from new_points;
end;
$$;
revoke execute on function public.set_membership_points(public.membership_type, bigint) from public, anon;
grant execute on function public.set_membership_points(public.membership_type, bigint) to authenticated;

-- ---------------------------------------------------------------------
-- 7. Access
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public._pt_post_stock(uuid, bigint, text, uuid, uuid, text)', 'public._pt_stock_holder_ok(uuid)',
    'public._pt_credit_type(uuid)',
    'public._pt_guard_balance()', 'public._pt_guard_delete()']
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;

  foreach f in array array[
    'public.points_create_stock_request(bigint, text, uuid)', 'public.points_preview(text)',
    'public.points_topup_pay(text, text, uuid)',
    'public.points_admin_adjust(uuid, bigint, text, text, uuid)',
    'public.points_sa_stock(uuid, bigint, text, text, uuid)',
    'public.points_admin_set_settings(jsonb)', 'public.points_my()', 'public.points_admin_accounts()',
    'public.points_admin_audit()']
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

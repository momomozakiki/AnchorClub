-- The way back from migrations/019_club_rewards.sql: Supabase -> SQL Editor, paste, Run.
-- Rewards, partner offers, their switches and permissions are gone for everybody, and giving points takes any typed reason again.
-- KEPT, in closed tables that nobody can read from the website or the app: rewards, partners, swaps and reasons, so running 019
-- again brings them back. Points already used stay used, their history lines stay, and the points check still counts them.
-- KEPT too: the repair of points_admin_set_settings, so "Pause all transfers" goes on working.
-- A member who still holds a reward can't show it any more: cancel those first at the counter if the points should go back.
-- The website and the phone app need nothing: they hide what isn't there.
-- To only stop new swaps, don't run this: turn off Club rewards or Partner offers under Settings > Features.
-- Run this BEFORE the undo of 018 or 017, if those are to go too.

drop function if exists public.point_reasons_list();
drop function if exists public.point_reason_save(bigint, text, bigint, boolean);
drop function if exists public.rewards_list();
drop function if exists public.rewards_me();
drop function if exists public.reward_swap(uuid, integer, text, uuid);
drop function if exists public.reward_use_now(uuid);
drop function if exists public.reward_code_look(text);
drop function if exists public.reward_code_use(text);
drop function if exists public.reward_cancel(uuid, text);
drop function if exists public.reward_claims_recent(text);
drop function if exists public.rewards_manage();
drop function if exists public.partner_save(uuid, jsonb);
drop function if exists public.reward_save(uuid, integer, jsonb);
drop function if exists public._rw_log(text, jsonb);
drop function if exists public._rw_partner_ok(uuid);
drop function if exists public._rw_partner_name(uuid);
drop function if exists public._rw_taken(uuid, uuid);
drop function if exists public._rw_use_by(public.rewards);
drop function if exists public._rw_new_code();
drop function if exists public._rw_code(text);
drop function if exists public._rw_view(public.reward_claims);
drop function if exists public._rw_counter();
drop function if exists public._rw_is_mine(uuid);
drop function if exists public._rw_why_not(public.reward_claims);
drop function if exists public._rw_use(public.reward_claims);
drop function if exists public._rw_not_your_own(public.reward_claims);
drop function if exists public._rw_int(text, integer, integer);
drop function if exists public._rw_today();

delete from public.permission_keys where key in ('points.reasons', 'rewards.use', 'partner_offers.use', 'rewards.manage', 'rewards.confirm');
delete from public.features where key in ('club_rewards', 'partner_offers');

-- As in 018.
create or replace function public._perm_lock(r text, k text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then true                                       -- the Developer has everything
    when k in ('news.read', 'offers.use') then true                      -- what members join for
    when k in ('points.create', 'permissions.manage') then r = 'super_admin'
    when k = 'points.request_stock' and r in ('super_admin', 'member') then false
    when r = 'member' and k not in ('points.send', 'companies.use') then false  -- members never get admin features
    else null
  end;
$$;

create or replace function public._perm_lock_reason(r text, k text) returns text
language sql immutable set search_path = public as $$
  select case
    when r = 'developer' then 'The Developer always has every permission.'
    when k in ('news.read', 'offers.use') then 'Everyone can read News and use My offers.'
    when k = 'points.create' then 'Only the Developer and Super Admins create points.'
    when k = 'permissions.manage' then 'Only the Developer and Super Admins open the Permissions page.'
    when k = 'points.request_stock' and r = 'super_admin' then 'Super Admins create points instead.'
    when r = 'member' and k = 'points.request_stock' then 'Only admins hold top-up stock.'
    when r = 'member' and k not in ('points.send', 'companies.use') then 'Members never get admin features.'
    else null
  end;
$$;

-- As in 014.
drop function if exists public.points_topup_pay(text, text, uuid, text);
create or replace function public.points_topup_pay(code text, pin text, idem_key uuid)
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
begin
  if not (sa or public.has_perm('points.topup')) then
    return public._pt_err('not_admin', 'You don''t have permission to top up.');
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
$function$;

drop function if exists public._pt_reason(text);
drop function if exists public._pt_bad_reason();
revoke all on function public.points_topup_pay(text, text, uuid) from public, anon;
grant execute on function public.points_topup_pay(text, text, uuid) to authenticated;

notify pgrst, 'reload schema';

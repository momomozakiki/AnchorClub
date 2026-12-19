-- =====================================================================
-- AnchorClub — go-live steps for 013 (Super Admin and top-ups)
-- Run in Supabase -> SQL Editor AFTER supabase/migrations/013_super_admin_topups.sql.
-- Safe to run again: the second run changes nothing.
-- =====================================================================

-- 1. The Super Admin: the member with Earth Card ID No. 00000001.
update public.profiles set is_super_admin = true
where member_no = 1 and is_admin and status = 'approved' and not is_super_admin;

-- 2. One balance: every approved member gets their membership type's points
--    added to their balance once (owner's decision, Dec 19 2026). Each one is a
--    "Membership: <Type>" line in their points history. Running this again adds
--    nothing, because each member's record of points added is already full.
select p.member_no, p.name, p.membership_type::text as type, public._pt_credit_type(p.id) as points_added
from public.profiles p
where p.status = 'approved'
order by p.member_no;

-- 3. Check: everything adds up.
select count(*) filter (where is_super_admin) as super_admins,
       (select sum(balance) from public.point_accounts) as total_balance,
       (select sum(amount) from public.point_ledger where kind = 'type_issue') as type_points_created
from public.profiles;

-- Go-live step 2 of 2: the Developer, the Super Admins, Earth Card IDs 0 and 1, and each member's
-- membership points. Run in the Supabase SQL Editor after migrations 013 and 014 (and step 1, if
-- you run it). Safe to run twice: a second run changes nothing.
--
-- Earth Card ID No. 00000001 (the developer) becomes the Developer and a Super Admin, with ID 00000000.
-- Earth Card ID No. 00000004 becomes a Super Admin, with ID 00000001.
-- As Super Admins they have no element and get no membership points: both start at 0 (the owner's choice,
-- Dec 19 2026). Every other approved member gets their type's points once.
-- The next sign-up gets the number after the highest one in use (00000002 if step 1 ran).
do $$
declare
  dev uuid;
  sa uuid;
begin
  if not exists (select 1 from public.profiles where is_developer) then
    select id into dev from public.profiles where member_no = 1 and is_admin and status = 'approved';
    select id into sa from public.profiles where member_no = 4 and is_admin and status = 'approved';
    if dev is null or sa is null then
      raise exception 'Earth Card ID No. 00000001 and 00000004 must both be approved admins. Nothing was changed.';
    end if;
    update public.profiles set is_super_admin = true where id in (dev, sa);
    update public.profiles set is_developer = true where id = dev;
    perform set_config('anchorclub.renumber', 'on', true);
    update public.profiles set member_no = 0 where id = dev;
    update public.profiles set member_no = 1 where id = sa;
    perform set_config('anchorclub.renumber', '', true);
    perform setval('public.earth_card_no_seq', greatest(1, (select max(member_no) from public.profiles)), true);
  end if;
end $$;

-- One balance: every approved member gets their membership type's points once (a second run adds 0).
select lpad(p.member_no::text, 8, '0') as card_id, p.name, p.membership_type::text as type,
       public._pt_credit_type(p.id) as points_added
from public.profiles p where p.status = 'approved' order by p.member_no;

-- Check.
select lpad(member_no::text, 8, '0') as card_id, name, public._role_of(id) as role,
       (select balance from public.point_accounts a where a.member_id = p.id) as balance
from public.profiles p order by member_no;

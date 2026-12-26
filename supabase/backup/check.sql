-- Does everything add up? Every line must say OK. It only reads.
select 'every member has a login, and every login a member' as what, case when (select count(*) from public.profiles) = (select count(*) from auth.users)
  and not exists (select 1 from public.profiles p where not exists (select 1 from auth.users u where u.id = p.id)) then 'OK, ' || (select count(*) from auth.users) || ' members' else 'LOOK AGAIN' end as result
union all select 'every balance is the sum of its movements', case when not exists (
    select 1 from public.point_accounts a where a.balance <> coalesce((select sum(l.amount) from public.point_ledger l where l.member_id = a.member_id), 0))
  then 'OK, ' || (select coalesce(sum(balance), 0) from public.point_accounts) || ' points' else 'LOOK AGAIN' end;

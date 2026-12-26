-- Singapore move, step 2: did step 1 load everything? It only reads, and shows no member's details.
-- Run it on the NEW project (anchorclub-sg). Every row should say OK.
with checks(n, what, ok) as (values
  (1, 'all 18 tables are there, each with row rules on',
    (select count(*) = 18 and bool_and(relrowsecurity) from pg_class
     where relnamespace = 'public'::regnamespace and relkind = 'r')),
  (2, 'database step 016 (display name, card design) is in',
    (select count(*) = 2 from information_schema.columns
     where table_schema = 'public' and table_name = 'profiles' and column_name in ('display_name', 'card_design'))),
  (3, 'a sign-up makes a member (link to the login table)',
    exists (select 1 from pg_trigger where tgname = 'on_auth_user_created' and tgrelid = 'auth.users'::regclass and tgenabled = 'O')),
  (4, '28 permissions are listed', (select count(*) = 28 from public.permission_keys)),
  (5, 'the website and app may read what they need',
    has_table_privilege('authenticated', 'public.profiles', 'select')
    and has_table_privilege('authenticated', 'public.promo_codes', 'select, insert, update, delete')
    and has_table_privilege('authenticated', 'public.promo_redemptions', 'select')
    and has_table_privilege('anon', 'public.site_settings', 'select')),
  (6, 'the password-reset function may do its work',
    has_table_privilege('service_role', 'public.profiles', 'select')
    and has_column_privilege('service_role', 'public.profiles', 'must_change_password', 'update')
    and has_table_privilege('service_role', 'public.member_changes', 'insert')
    and has_function_privilege('service_role', 'public.record_password_reset(uuid)', 'execute')),
  (7, 'visitors who are not logged in cannot read members or points',
    not has_table_privilege('anon', 'public.profiles', 'select')
    and not has_table_privilege('anon', 'public.point_accounts', 'select')
    and not has_table_privilege('anon', 'public.promo_codes', 'select')),
  (8, 'members cannot change roles, status or points directly',
    not has_column_privilege('authenticated', 'public.profiles', 'is_admin', 'update')
    and not has_column_privilege('authenticated', 'public.profiles', 'status', 'update')
    and not has_table_privilege('authenticated', 'public.point_accounts', 'update')
    and not has_table_privilege('authenticated', 'public.point_ledger', 'insert')),
  (9, 'every login has a member, and every member a login',
    (select count(*) from auth.users) = (select count(*) from public.profiles)
    and not exists (select 1 from auth.users u left join public.profiles p on p.id = u.id where p.id is null)),
  (10, 'every points balance equals its own history',
    not exists (select 1 from public.point_accounts a
      where a.balance <> coalesce((select sum(l.amount) from public.point_ledger l
        where l.member_id = a.member_id and l.account = 'points'), 0)))
)
select n, what, case when ok then 'OK' else 'NOT OK' end as result from checks
union all select 11, 'members now (0 before the copy)', (select count(*)::text from public.profiles)
order by 1;

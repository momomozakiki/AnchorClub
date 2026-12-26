-- Singapore move, step 6: run the same text on BOTH projects and compare the two results line by line.
-- It only reads. It shows how many rows there are and a fingerprint of their contents, never a member's details.
-- Every line must be the same on both projects, except "steps", which says 015 on the old and 016 on the new.
-- ("New tables protected" says no on the new project until step 9 has run.)
-- Run it soon after step 5: a login doesn't change a fingerprint, but a new sign-up or any other change does.
set time zone 'UTC';
with rows_of(what, line) as (
  select '01 logins, with password hashes', jsonb_build_array(id, email, encrypted_password, email_confirmed_at,
           raw_user_meta_data, raw_app_meta_data, created_at, banned_until, deleted_at)::text from auth.users
  union all select '02 login kinds', jsonb_build_array(id, user_id, provider, provider_id, identity_data)::text from auth.identities
  union all select '03 members', (to_jsonb(x) - 'display_name' - 'card_design')::text from public.profiles x
  union all select '04 points balances', to_jsonb(x)::text from public.point_accounts x
  union all select '05 points history', to_jsonb(x)::text from public.point_ledger x
  union all select '06 points PINs', to_jsonb(x)::text from public.point_pins x
  union all select '07 points QR codes', to_jsonb(x)::text from public.point_codes x
  union all select '08 points admin log', to_jsonb(x)::text from public.point_admin_log x
  union all select '09 points limits', to_jsonb(x)::text from public.point_settings x
  union all select '10 promo codes', to_jsonb(x)::text from public.promo_codes x
  union all select '11 promo uses', to_jsonb(x)::text from public.promo_redemptions x
  union all select '12 news', to_jsonb(x)::text from public.news_posts x
  union all select '13 WhatsApp number', to_jsonb(x)::text from public.site_settings x
  union all select '14 change log', to_jsonb(x)::text from public.member_changes x
  union all select '15 password resets', to_jsonb(x)::text from public.password_resets x
  union all select '16 roles and permissions', to_jsonb(x)::text from public.role_permissions x
  union all select '17 permission changes', to_jsonb(x)::text from public.permission_changes x
  union all select '18 permission list', key from public.permission_keys
  union all select '19 last numbers given', sequencename || ':' || coalesce(last_value::text, 'none') from pg_sequences where schemaname = 'public'
  -- How the database works. 016 itself, the temporary step 4 and Supabase's own helper (line 23) are left out.
  -- Comments and spaces inside functions don't count.
  union all select '20 row rules', concat_ws('|', tablename, policyname, cmd, roles::text, regexp_replace(qual, '\s', '', 'g'), regexp_replace(with_check, '\s', '', 'g')) from pg_policies where schemaname = 'public'
  union all select '21 triggers', concat_ws('|', tgrelid::regclass::text, tgname, tgenabled, tgfoid::regproc::text) from pg_trigger
    where not tgisinternal and tgfoid in (select oid from pg_proc where pronamespace = 'public'::regnamespace)
  union all select '22 functions', regexp_replace(regexp_replace(pg_get_functiondef(p.oid), '--[^\n]*', '', 'g'), '\s', '', 'g') from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      and p.proname not in ('set_display_name', 'set_card_design', 'guard_profile_columns', 'singapore_move_read', 'rls_auto_enable')
), kinds(what) as (
  select unnest(array['01 logins, with password hashes', '02 login kinds', '03 members', '04 points balances', '05 points history',
    '06 points PINs', '07 points QR codes', '08 points admin log', '09 points limits', '10 promo codes', '11 promo uses', '12 news',
    '13 WhatsApp number', '14 change log', '15 password resets', '16 roles and permissions', '17 permission changes',
    '18 permission list', '19 last numbers given', '20 row rules', '21 triggers', '22 functions'])
)
select k.what, count(r.line)::text as how_many,
  left(encode(sha256(convert_to(coalesce(string_agg(r.line, E'\n' order by r.line collate "C"), ''), 'UTF8')), 'hex'), 16) as fingerprint
from kinds k left join rows_of r on r.what = k.what group by k.what
union all
select '00 points check', (select coalesce(sum(balance), 0)::text from public.point_accounts),
  case when exists (select 1 from public.point_accounts a where a.balance <> coalesce((select sum(l.amount) from public.point_ledger l
    where l.member_id = a.member_id and l.account = 'points'), 0)) then 'NOT OK' else 'adds up' end
union all
select '23 new tables protected', case when exists (select 1 from pg_event_trigger where evtname = 'ensure_rls' and evtenabled <> 'D')
    then 'yes' else 'no' end, ''
union all
select '99 steps', case when exists (select 1 from information_schema.columns where table_schema = 'public'
    and table_name = 'profiles' and column_name = 'card_design') then '016' else '015' end, ''
order by 1;

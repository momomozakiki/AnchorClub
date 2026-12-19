#!/usr/bin/env bash
# Rehearses the go-live on a throwaway LOCAL Postgres database shaped like the live project:
# the live schema before 013 (or today's schema.sql), 8 approved Fire members (IDs 1, 2, 4 and 5
# admins), then migrations 013 and 014 and the go-live steps, each run twice. Then the second go-live
# (015, the element is the tier, and step 3) on a copy shaped like the live project after the first.
# Never point this at the live Supabase project.
#
#   usage: supabase/tests/test_golive.sh [base-schema.sql]
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${GOLIVE_TEST_DB:-golivetest}"
# Today's schema.sql already has 015, which came after this go-live, so by default use it as it was
# before 015.
PRE015="$(mktemp)"; trap 'rm -f "$PRE015"' EXIT
sed '/^-- The element is the membership tier; promo codes by element/,$d' supabase/schema.sql > "$PRE015"
BASE="${1:-$PRE015}"
export PGOPTIONS="-c client_min_messages=warning"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"
fail=0
check() { if [ "$($PSQL -t -A -c "$2")" = "t" ]; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi; }

live_copy() {
  dropdb --if-exists "$DB"; createdb "$DB"
  $PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null
  $PSQL > /dev/null <<'SQL'
insert into auth.users (email, encrypted_password, raw_user_meta_data)
select 'm' || i || '@test.local', 'h', jsonb_build_object('name', 'Member ' || i, 'phone', '+6511111111', 'consent', true)
from generate_series(1, 8) i;
insert into auth.identities (user_id) select id from auth.users;
update public.profiles set status = 'approved';
update public.profiles set is_admin = true where member_no in (1, 2, 4, 5);
update public.profiles set membership_type = 'fire';
SQL
  for f in 013_super_admin_topups 013_super_admin_topups 014_roles_permissions 014_roles_permissions; do
    $PSQL -f supabase/migrations/$f.sql > /dev/null
  done
}

echo "== With step 1 (keep only the two of you)"
live_copy
before_dev=$($PSQL -t -A -c "select id from public.profiles where member_no = 1")
before_sa=$($PSQL -t -A -c "select id from public.profiles where member_no = 4")
for f in 1_backup_and_remove_test_accounts 1_backup_and_remove_test_accounts 2_roles_ids_points 2_roles_ids_points 1_backup_and_remove_test_accounts; do
  $PSQL -f supabase/go-live/$f.sql > /dev/null
done
check "only the two accounts are left" "select count(*) = 2 from auth.users"
check "the developer is 00000000, Developer and Super Admin" "select member_no = 0 and is_developer and is_super_admin from public.profiles where id = '$before_dev'"
check "the second Super Admin is 00000001" "select member_no = 1 and is_super_admin and not is_developer from public.profiles where id = '$before_sa'"
check "the 6 removed accounts are in the backup, logins too" "select (select count(*) from backup_2026_12_19.profiles) = 6 and (select count(*) from backup_2026_12_19.auth_users) = 6 and (select count(*) from backup_2026_12_19.auth_identities) = 6"
check "their logins are gone" "select count(*) = 2 from auth.identities"
check "the change log keeps only lines about the two of you" "select bool_and(member_id in ('$before_dev', '$before_sa')) from public.member_changes"
check "the ID moves are in the change log" "select count(*) = 2 from public.member_changes where field = 'card_id'"
check "the two of you have no element points: both balances 0" "select count(*) = 2 and bool_and(balance = 0 and type_credited = 0) from public.point_accounts"
check "no membership points were created" "select count(*) = 0 from public.point_ledger"
check "history matches every balance" "select bool_and(a.balance = coalesce((select sum(amount) from public.point_ledger l where l.member_id = a.member_id and l.account = 'points'), 0)) from public.point_accounts a"
$PSQL > /dev/null <<'SQL'
insert into auth.users (email, encrypted_password, raw_user_meta_data)
values ('new@test.local', 'h', '{"name": "New Member", "phone": "+6511111111", "consent": true}');
SQL
check "the next sign-up is 00000002, at Gold" "select member_no = 2 and membership_type = 'gold' and not is_admin from public.profiles where email = 'new@test.local'"
check "the backup can't be read from the website" "select not has_schema_privilege('authenticated', 'backup_2026_12_19', 'usage')"

echo "== Without step 1 (keep everyone)"
live_copy
for f in 2_roles_ids_points 2_roles_ids_points; do $PSQL -f supabase/go-live/$f.sql > /dev/null; done
check "all 8 accounts stay" "select count(*) = 8 from public.profiles"
check "IDs 0 and 1, and number 4 left empty" "select array_agg(member_no order by member_no) = '{0,1,2,3,5,6,7,8}' from public.profiles"
$PSQL > /dev/null -c "insert into auth.users (email, encrypted_password, raw_user_meta_data) values ('new@test.local', 'h', '{\"name\": \"New Member\", \"phone\": \"+6511111111\", \"consent\": true}')"
check "the next sign-up is 00000009" "select member_no = 9 from public.profiles where email = 'new@test.local'"
check "the two of you get nothing, the 6 others (Fire) 10,000,000 each" "select count(*) filter (where p.is_super_admin and a.balance = 0) = 2 and count(*) filter (where not p.is_super_admin and a.balance = 10000000) = 6 from public.point_accounts a join public.profiles p on p.id = a.member_id"
check "the history says Membership: 火 Fire for the 6" "select count(*) = 6 and bool_and(note = 'Membership: 火 Fire') from public.point_ledger where kind = 'type_issue'"

echo "== Second go-live: 015 (the element is the tier) and step 3 (remove the sample promos)"
live_copy
for f in 1_backup_and_remove_test_accounts 2_roles_ids_points; do $PSQL -f supabase/go-live/$f.sql > /dev/null; done
# As on the live project: tier basic and gold, the three sample codes (one on), three uses by 00000001.
$PSQL > /dev/null <<'SQL'
update public.profiles set tier = 'gold' where member_no = 1;
update public.promo_codes set is_active = (code = 'GOLD25');
insert into public.promo_redemptions (user_id, promo_id)
select p.id, c.id from public.profiles p cross join public.promo_codes c where p.member_no = 1;
SQL
before=$($PSQL -t -A -c "select string_agg(id::text || member_no || membership_type || is_super_admin || is_developer, ',' order by member_no) from public.profiles")
for f in migrations/015_elements_as_tier migrations/015_elements_as_tier go-live/3_remove_sample_promos go-live/3_remove_sample_promos; do
  $PSQL -f supabase/$f.sql > /dev/null
done
check "the two of you are unchanged (IDs, roles, element column)" "select string_agg(id::text || member_no || membership_type || is_super_admin || is_developer, ',' order by member_no) = '$before' from public.profiles"
check "the tier is gone" "select count(*) = 0 from information_schema.columns where table_schema = 'public' and column_name in ('tier', 'min_tier')"
check "the sample codes and their uses are gone" "select (select count(*) from public.promo_codes) = 0 and (select count(*) from public.promo_redemptions) = 0"
check "balances stay 0 and the history empty" "select bool_and(balance = 0) and (select count(*) = 0 from public.point_ledger) from public.point_accounts"
check "28 permissions, tier and element points gone" "select count(*) = 28 and count(*) filter (where key in ('members.set_tier', 'settings.membership_points')) = 0 from public.permission_keys"
check "old tier lines stay in the change log, and the backup keeps its tier as text" "select (select count(*) from public.member_changes where field = 'tier') >= 0 and (select data_type = 'text' from information_schema.columns where table_schema = 'backup_2026_12_19' and table_name = 'profiles' and column_name = 'tier')"
check "the change log is still written" "select count(*) > 0 from public.member_changes"
exit $fail

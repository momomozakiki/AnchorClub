#!/usr/bin/env bash
# Rehearses the go-live on a throwaway LOCAL Postgres database shaped like the live project:
# today's schema before 013, 8 approved members (4 of them admins, all Fire), then 013 and the go-live
# steps, each run twice. Never point this at the live Supabase project.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${GOLIVE_TEST_DB:-golivetest}"
BASE="${1:-supabase/schema.sql}"
export PGOPTIONS="-c client_min_messages=warning"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"
dropdb --if-exists "$DB"; createdb "$DB"
$PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null
$PSQL > /dev/null <<'SQL'
insert into auth.users (email, encrypted_password, raw_user_meta_data)
select 'm' || i || '@test.local', 'h', jsonb_build_object('name', 'Member ' || i, 'phone', '+6511111111', 'consent', true)
from generate_series(1, 8) i;
update public.profiles set status = 'approved';
update public.profiles set is_admin = true where member_no in (1, 2, 4, 5);
SQL
$PSQL -f supabase/migrations/013_super_admin_topups.sql > /dev/null
$PSQL -f supabase/go-live/013_go_live.sql > /dev/null
$PSQL -f supabase/migrations/013_super_admin_topups.sql > /dev/null
$PSQL -f supabase/go-live/013_go_live.sql > /dev/null
fail=0
check() { if [ "$($PSQL -t -A -c "$2")" = "t" ]; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi; }
check "member 1 is the only Super Admin" "select count(*) = 1 and bool_and(member_no = 1) from public.profiles where is_super_admin"
check "each of the 8 members has 1,000,000 points, once" "select count(*) = 8 and bool_and(balance = 1000000 and type_credited = 1000000) from public.point_accounts"
check "one Membership: Fire line each in their history" "select count(*) = 8 and bool_and(note = 'Membership: Fire') from public.point_ledger where kind = 'type_issue'"
check "running the go-live twice added nothing more" "select sum(balance) = 8000000 from public.point_accounts"
check "history matches every balance" "select bool_and(a.balance = coalesce((select sum(amount) from public.point_ledger l where l.member_id = a.member_id and l.account = 'points'), 0)) from public.point_accounts a"
exit $fail

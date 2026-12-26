#!/usr/bin/env bash
# Runs the member card tests (016) on a throwaway LOCAL Postgres database.
# Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto (UTF8), Python 3 with psycopg (pip install "psycopg[binary]")
#   usage: supabase/tests/run_member_card_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${MEMBER_CARD_TEST_DB:-cardtest}"
export PGOPTIONS="-c client_min_messages=warning"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"

# Install schema.sql as it was before 016 and add a member, then run 016 twice on top, the way the
# live project gets it (it must be safe to re-run).
BASE="$(mktemp)"; trap 'rm -f "$BASE"' EXIT
sed '/^-- Member card: display name and card design (same as/,$d' supabase/schema.sql > "$BASE"
dropdb --if-exists "$DB"
createdb "$DB"
$PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null
# Supabase gives new functions to every API role; do the same, so the test proves 016 takes that back.
$PSQL -c "alter default privileges in schema public grant execute on functions to anon, authenticated, service_role" > /dev/null
$PSQL > /dev/null <<'SQL'
-- Supabase's default right to read; the row rules still decide which rows.
grant select on public.profiles to authenticated;
insert into auth.users (email, encrypted_password, raw_user_meta_data)
values ('old@test.local', 'h', '{"name":"Old Member","phone":"+6511111111","consent":true}');
SQL
$PSQL -f supabase/migrations/016_member_card.sql > /dev/null
$PSQL -f supabase/migrations/016_member_card.sql > /dev/null
if [ "$($PSQL -At -c "select card_design || ':' || coalesce(display_name, 'null') from public.profiles where email = 'old@test.local'")" != "deep_sky:null" ]; then
  echo "FAIL a member from before 016 did not get deep_sky"; exit 1
fi
echo "PASS a member from before 016 gets deep_sky and no display name"
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_member_card.py

# A new install, then the same tests. Without 021, which writes display names down and allows 10 a day: run_safety_tests.sh has those.
sed '/^-- Safety fixes (same as/,$d' supabase/schema.sql > "$BASE"
dropdb "$DB"
createdb "$DB"
$PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null
$PSQL -c "grant select on public.profiles to authenticated" > /dev/null
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_member_card.py

#!/usr/bin/env bash
# Runs the points transfer tests (009), the Super Admin / top-up tests (013), the
# roles and permissions tests (014) and the element-as-tier tests (015)
# on a throwaway LOCAL Postgres database. Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto, Python 3 with psycopg (pip install "psycopg[binary]")
#   usage: supabase/tests/run_points_tests.sh [base-schema.sql]
#   With a base schema (e.g. schema.sql from before 013), it is installed first and 013, 014 and 015
#   are then run on top, the way the live project gets them. Without one, today's schema.sql as it was
#   before 015 is used (013 and 014 can't run again once 015 has removed the tier).
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${POINTS_TEST_DB:-actest}"
PRE015="$(mktemp)"; trap 'rm -f "$PRE015"' EXIT
sed '/^-- The element is the membership tier; promo codes by element/,$d' supabase/schema.sql > "$PRE015"
BASE="${1:-$PRE015}"
export PGOPTIONS="-c client_min_messages=warning"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"

fresh() {
  dropdb --if-exists "$DB"
  createdb "$DB"
  $PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null
  # The migration must also be safe to run twice.
  $PSQL -f supabase/migrations/013_super_admin_topups.sql > /dev/null
  $PSQL -f supabase/migrations/013_super_admin_topups.sql > /dev/null
  # 014 (roles and permissions) goes on top, also twice.
  $PSQL -f supabase/migrations/014_roles_permissions.sql > /dev/null
  $PSQL -f supabase/migrations/014_roles_permissions.sql > /dev/null
  # 015 (the element is the tier) too, unless the test runs it itself ("fresh no015").
  if [ "${1:-}" != "no015" ]; then
    $PSQL -f supabase/migrations/015_elements_as_tier.sql > /dev/null
    $PSQL -f supabase/migrations/015_elements_as_tier.sql > /dev/null
  fi
}

fresh
# 009 must refuse to run again once 013 is in (it would bring back admin-made points).
if $PSQL -f supabase/migrations/009_points_transfers.sql > /dev/null 2>&1; then
  echo "FAIL 009 ran again after 013"; exit 1
fi
echo "PASS 009 refuses to run again after 013"
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_points.py
fresh
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_topups.py
# test_permissions.py gives the API roles Supabase's default rights, runs 014 again to show it takes
# them back, then runs 015 (twice) itself.
fresh no015
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_permissions.py
python3 supabase/tests/check_app_calls.py

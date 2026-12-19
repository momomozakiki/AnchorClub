#!/usr/bin/env bash
# Runs the points transfer tests (009), the Super Admin / top-up tests (013) and the
# roles and permissions tests (014)
# on a throwaway LOCAL Postgres database. Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto, Python 3 with psycopg (pip install "psycopg[binary]")
#   usage: supabase/tests/run_points_tests.sh [base-schema.sql]
#   With a base schema (e.g. schema.sql from before 013), it is installed first and 013 is
#   then run on top, the way the live project gets it. Without one, today's schema.sql is used.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${POINTS_TEST_DB:-actest}"
BASE="${1:-supabase/schema.sql}"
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
fresh
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_permissions.py
python3 supabase/tests/check_app_calls.py

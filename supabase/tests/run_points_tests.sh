#!/usr/bin/env bash
# Runs the points transfer tests on a throwaway LOCAL Postgres database.
# Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto, Python 3 with psycopg (pip install "psycopg[binary]")
#   usage: supabase/tests/run_points_tests.sh      (run as a user that can create databases)
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${POINTS_TEST_DB:-actest}"
export PGOPTIONS="-c client_min_messages=warning"

dropdb --if-exists "$DB"
createdb "$DB"
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/supabase_stub.sql -f supabase/schema.sql > /dev/null
# The migration must also be safe to run twice.
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/migrations/009_points_transfers.sql > /dev/null
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/migrations/009_points_transfers.sql > /dev/null
POINTS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_points.py
python3 supabase/tests/check_app_calls.py

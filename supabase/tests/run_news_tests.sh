#!/usr/bin/env bash
# Runs the News rules tests on throwaway LOCAL Postgres databases.
# Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto, Python 3 with psycopg (pip install "psycopg[binary]")
#   usage: supabase/tests/run_news_tests.sh      (run as a user that can create databases)
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${NEWS_TEST_DB:-newstest}"
export PGOPTIONS="-c client_min_messages=warning"

# 1. A new install: the whole schema.sql, then the migration again (it must be safe to re-run).
dropdb --if-exists "$DB"
createdb "$DB"
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/supabase_stub.sql -f supabase/schema.sql > /dev/null
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/migrations/010_news.sql > /dev/null
NEWS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_news.py

# 2. The live site's case: a database that has every step up to 009, then 010 run twice.
if [ -n "${NEWS_BASE_SCHEMA:-}" ]; then
  dropdb --if-exists "$DB"
  createdb "$DB"
  psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/supabase_stub.sql -f "$NEWS_BASE_SCHEMA" > /dev/null
  psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/migrations/010_news.sql > /dev/null
  psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/migrations/010_news.sql > /dev/null
  NEWS_TEST_DSN="dbname=$DB" python3 supabase/tests/test_news.py
fi

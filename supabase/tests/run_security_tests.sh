#!/usr/bin/env bash
# Runs the security hardening tests (011) on a throwaway LOCAL Postgres database.
# Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto (no Python needed)
#   usage: supabase/tests/run_security_tests.sh      (run as a user that can create databases)
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${SECURITY_TEST_DB:-sectest}"
export PGOPTIONS="-c client_min_messages=notice"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"

dropdb --if-exists "$DB"
createdb "$DB"
# 011 ran on the live project before 015 (the element is the tier), so install schema.sql as it was
# before 015, run 011 on it, then 015, the way the live project got them.
PRE015="$(mktemp)"; trap 'rm -f "$PRE015"' EXIT
sed '/^-- The element is the membership tier; promo codes by element/,$d' supabase/schema.sql > "$PRE015"
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/tests/supabase_stub.sql -f "$PRE015" > /dev/null

# The live project's tables were created with Supabase's default rights (everything for anon and
# authenticated). Give the test database the same, so the test proves 011 takes them away.
PGOPTIONS="-c client_min_messages=warning" $PSQL > /dev/null <<'SQL'
grant select, insert, delete, references, trigger, truncate on public.profiles to anon, authenticated;
grant all on public.promo_codes, public.promo_redemptions to anon, authenticated;
grant execute on function public.handle_new_user(), public.log_member_change(), public.stamp_news_post(),
  public.guard_member_no(), public.is_admin(), public.my_tier() to public, anon, authenticated;
SQL

# The migration must be safe to run twice.
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/011_security_hardening.sql > /dev/null
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/011_security_hardening.sql > /dev/null
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/015_elements_as_tier.sql > /dev/null
$PSQL -f supabase/tests/test_security.sql 2>&1 | sed "s/^psql:[^ ]* NOTICE:  //" | grep -v -e "^$" -e "^0000" 

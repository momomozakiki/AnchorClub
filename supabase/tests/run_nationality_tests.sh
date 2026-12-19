#!/usr/bin/env bash
# Runs the nationality tests (012) on a throwaway LOCAL Postgres database.
# Never point this at the live Supabase project.
#
#   needs: PostgreSQL 14+ with pgcrypto
#   usage: supabase/tests/run_nationality_tests.sh [base-schema.sql]
#   With a base schema (e.g. schema.sql from before 012), it is installed first and 012 is
#   then run on top, the way the live project gets it. Without one, today's schema.sql is used.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${NATIONALITY_TEST_DB:-nattest}"
# Today's schema.sql already has 015 (the element is the tier), which came after 011 and 012 on the
# live project, so by default install schema.sql as it was before 015 and run 015 at the end.
PRE015="$(mktemp)"; trap 'rm -f "$PRE015"' EXIT
sed '/^-- The element is the membership tier; promo codes by element/,$d' supabase/schema.sql > "$PRE015"
BASE="${1:-$PRE015}"
export PGOPTIONS="-c client_min_messages=notice"
PSQL="psql -q -X -v ON_ERROR_STOP=1 -d $DB"

dropdb --if-exists "$DB"
createdb "$DB"
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/tests/supabase_stub.sql -f "$BASE" > /dev/null

# The live project's tables were created with Supabase's default rights; give the test database the
# same and run 011 again, as run_security_tests.sh does, so the rights match the live project.
PGOPTIONS="-c client_min_messages=warning" $PSQL > /dev/null <<'SQL'
grant select, insert, delete, references, trigger, truncate on public.profiles to anon, authenticated;
grant all on public.promo_codes, public.promo_redemptions to anon, authenticated;
SQL
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/011_security_hardening.sql > /dev/null

# Two members who joined before 012: Ada (admin) and Bob.
PGOPTIONS="-c client_min_messages=warning" $PSQL > /dev/null <<'SQL'
insert into auth.users (id, email, encrypted_password, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@test.local', 'h', '{"name":"Ada Admin","phone":"+6511111111","consent":true}'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@test.local',   'h', '{"name":"Bob Member","phone":"+6522222222","consent":true}');
update public.profiles set status = 'approved';
update public.profiles set is_admin = true where email = 'admin@test.local';
SQL

# The migration must be safe to run twice.
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/012_nationality.sql > /dev/null
PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/012_nationality.sql > /dev/null
if [ -z "${1:-}" ]; then
  PGOPTIONS="-c client_min_messages=warning" $PSQL -f supabase/migrations/015_elements_as_tier.sql > /dev/null
fi
$PSQL -f supabase/tests/test_nationality.sql 2>&1 | sed "s/^psql:[^ ]* NOTICE:  //" | grep -v -e "^$" -e "^0000"

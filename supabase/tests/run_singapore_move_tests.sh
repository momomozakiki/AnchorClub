#!/usr/bin/env bash
# Rehearses the Singapore move (docs/singapore-move.md) between two throwaway projects on this computer, built from
# Supabase's own programs: its Postgres, its login service and the API program it uses. Never touches a real project.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_singapore_move_tests.sh
# The passwords and the key below are for these throwaway containers only.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PGPASSWORD=localtest JWT_KEY=throwaway-key-for-local-tests-only-32-chars
export PGOPTIONS="-c client_min_messages=warning"
clean() {
  for p in old new; do docker rm -f ac_${p}_db ac_${p}_auth ac_${p}_rest > /dev/null 2>&1 || true; done
  docker network rm ac_move > /dev/null 2>&1 || true
}
clean; trap 'clean; rm -f "$PRE016" "$PRE017"' EXIT
PRE016="$(mktemp)" PRE017="$(mktemp)"
sql() { local port=$1; shift; psql -h 127.0.0.1 -p "$port" -d postgres -q -X -v ON_ERROR_STOP=1 "$@"; }
wait_for() { for _ in $(seq 60); do if "$@" > /dev/null 2>&1; then return; fi; sleep 1; done; echo "Not ready: $*"; exit 1; }

docker network create ac_move > /dev/null
start() { # name, database port, login port
  docker run -d --name "ac_$1_db" --network ac_move -p "127.0.0.1:$2:5432" -e POSTGRES_PASSWORD=$PGPASSWORD supabase/postgres:17.6.1.054 > /dev/null
  wait_for sql "$2" -U postgres -c 'select 1'
  sql "$2" -U supabase_admin -c "alter role authenticator password 'localtest'" -c "alter role supabase_auth_admin password 'localtest'"
  docker run -d --name "ac_$1_auth" --network ac_move -p "127.0.0.1:$3:9999" -e GOTRUE_API_HOST=0.0.0.0 -e GOTRUE_API_PORT=9999 \
    -e API_EXTERNAL_URL=http://localhost -e GOTRUE_SITE_URL=http://localhost -e GOTRUE_DB_DRIVER=postgres \
    -e GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:localtest@ac_$1_db:5432/postgres" -e GOTRUE_JWT_SECRET=$JWT_KEY \
    -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated -e GOTRUE_JWT_ADMIN_ROLES=service_role \
    -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=true -e GOTRUE_PASSWORD_MIN_LENGTH=8 supabase/gotrue:v2.200.0 > /dev/null
  wait_for curl -fsS "http://127.0.0.1:$3/health"
}
api() { # name, API port
  docker run -d --name "ac_$1_rest" --network ac_move -p "127.0.0.1:$2:3000" -e PGRST_DB_URI="postgres://authenticator:localtest@ac_$1_db:5432/postgres" \
    -e PGRST_DB_SCHEMAS=public -e PGRST_DB_ANON_ROLE=anon -e PGRST_JWT_SECRET=$JWT_KEY postgrest/postgrest:v16.8 > /dev/null
  wait_for curl -fsS "http://127.0.0.1:$2/site_settings"
}
start old 55431 59991 & start new 55432 59992 & wait

# The old project: made before 2026 (Supabase opened new tables by itself), at step 015.
sed '/^-- Member card: display name and card design (same as/,$d' supabase/schema.sql > "$PRE016"
sql 55431 -U postgres -c "alter default privileges in schema public grant all on tables to anon, authenticated, service_role" \
  -c "alter default privileges in schema public grant all on sequences to anon, authenticated, service_role" \
  -c "alter default privileges in schema public grant execute on functions to anon, authenticated, service_role"
sql 55431 -U postgres -1 -f "$PRE016"
# The new project: made since 2026 (it doesn't), at step 016 as on the day of the move, as the role the SQL Editor uses.
sed '/^-- Feature switches (same as/,$d' supabase/schema.sql > "$PRE017"
sql 55432 -U postgres -c "alter default privileges for role postgres in schema public revoke select, insert, update, delete on tables from anon, authenticated, service_role" \
  -c "alter default privileges for role postgres in schema public revoke usage, select on sequences from anon, authenticated, service_role"
sql 55432 -U postgres -1 -f "$PRE017"
api old 53001 & api new 53002 & wait
GATEWAY="$(docker network inspect ac_move -f '{{(index .IPAM.Config 0).Gateway}}')" python3 supabase/tests/test_singapore_move.py

#!/usr/bin/env bash
# Tests the feature switches (migrations/017_feature_switches.sql) on one throwaway project on this computer, built from
# Supabase's own programs: its Postgres, its login service and the API program it uses. Never touches a real project.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_feature_tests.sh
# The password and the key below are for these throwaway containers only.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PGPASSWORD=localtest JWT_KEY=throwaway-key-for-local-tests-only-32-chars PGOPTIONS="-c client_min_messages=warning"
clean() { docker rm -f ac_feat_db ac_feat_auth ac_feat_rest > /dev/null 2>&1 || true; docker network rm ac_feat > /dev/null 2>&1 || true; }
PRE017="$(mktemp)"
clean; trap 'clean; rm -f "$PRE017"' EXIT
sql() { psql -h 127.0.0.1 -p 55433 -d "${DB:-postgres}" -q -X -v ON_ERROR_STOP=1 "$@"; }
wait_for() { for _ in $(seq 60); do if "$@" > /dev/null 2>&1; then return; fi; sleep 1; done; echo "Not ready: $*"; exit 1; }

docker network create ac_feat > /dev/null
docker run -d --name ac_feat_db --network ac_feat -p 127.0.0.1:55433:5432 -e POSTGRES_PASSWORD=$PGPASSWORD supabase/postgres:17.6.1.054 > /dev/null
wait_for sql -U postgres -c 'select 1'
sql -U supabase_admin -c "alter role authenticator password 'localtest'" -c "alter role supabase_auth_admin password 'localtest'"
docker run -d --name ac_feat_auth --network ac_feat -p 127.0.0.1:59993:9999 -e GOTRUE_API_HOST=0.0.0.0 -e GOTRUE_API_PORT=9999 \
  -e API_EXTERNAL_URL=http://localhost -e GOTRUE_SITE_URL=http://localhost -e GOTRUE_DB_DRIVER=postgres \
  -e GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:localtest@ac_feat_db:5432/postgres" -e GOTRUE_JWT_SECRET=$JWT_KEY \
  -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated -e GOTRUE_JWT_ADMIN_ROLES=service_role \
  -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=true -e GOTRUE_PASSWORD_MIN_LENGTH=8 supabase/gotrue:v2.200.0 > /dev/null
wait_for curl -fsS http://127.0.0.1:59993/health

# Like the Singapore project: made since 2026, at step 016. The tests then run 017 themselves.
sql -U postgres -c "alter default privileges for role postgres in schema public revoke select, insert, update, delete on tables from anon, authenticated, service_role" \
  -c "alter default privileges for role postgres in schema public revoke usage, select on sequences from anon, authenticated, service_role"
sed '/^-- Feature switches (same as/,/^-- Make the Supabase API see/d' supabase/schema.sql > "$PRE017"
sql -U postgres -1 -f "$PRE017"
docker run -d --name ac_feat_rest --network ac_feat -p 127.0.0.1:53003:3000 -e PGRST_DB_URI="postgres://authenticator:localtest@ac_feat_db:5432/postgres" \
  -e PGRST_DB_SCHEMAS=public -e PGRST_DB_ANON_ROLE=anon -e PGRST_JWT_SECRET=$JWT_KEY postgrest/postgrest:v16.8 > /dev/null
wait_for curl -fsS http://127.0.0.1:53003/site_settings
python3 supabase/tests/test_feature_switches.py

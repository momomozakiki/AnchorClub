# Sourced by run_feature_tests.sh, run_company_tests.sh, run_reward_tests.sh and run_introduction_tests.sh: one throwaway project on this computer, built from
# Supabase's own programs: its Postgres, its login service and the API program it uses. Never touches a real project.
#   start_project <name> <database port> <login port> <API port> <first line of schema.sql to leave out, or nothing>
# The password and the key below are for these throwaway containers only.
export PGPASSWORD=localtest JWT_KEY=throwaway-key-for-local-tests-only-32-chars PGOPTIONS="-c client_min_messages=warning"
stop_project() { docker rm -f "$1_db" "$1_auth" "$1_rest" "$1_store" > /dev/null 2>&1 || true; docker network rm "$1" > /dev/null 2>&1 || true; }
sql() { psql -h 127.0.0.1 -p "$DB_PORT" -d "${DB:-postgres}" -q -X -v ON_ERROR_STOP=1 "$@"; }
wait_for() { for _ in $(seq 60); do if "$@" > /dev/null 2>&1; then return; fi; sleep 1; done; echo "Not ready: $*"; exit 1; }

start_project() {
  local n=$1 schema; export DB_PORT=$2 AUTH_PORT=$3 REST_PORT=$4
  schema="$(mktemp)"
  stop_project "$n"
  docker network create "$n" > /dev/null
  docker run -d --name "${n}_db" --network "$n" -p "127.0.0.1:$DB_PORT:5432" -e POSTGRES_PASSWORD=$PGPASSWORD supabase/postgres:17.6.1.054 > /dev/null
  wait_for sql -U postgres -c 'select 1'
  sql -U supabase_admin -c "alter role authenticator password 'localtest'" -c "alter role supabase_auth_admin password 'localtest'"
  docker run -d --name "${n}_auth" --network "$n" -p "127.0.0.1:$AUTH_PORT:9999" -e GOTRUE_API_HOST=0.0.0.0 -e GOTRUE_API_PORT=9999 \
    -e API_EXTERNAL_URL=http://localhost -e GOTRUE_SITE_URL=http://localhost -e GOTRUE_DB_DRIVER=postgres \
    -e GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:localtest@${n}_db:5432/postgres" -e GOTRUE_JWT_SECRET=$JWT_KEY \
    -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated -e GOTRUE_JWT_ADMIN_ROLES=service_role \
    -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=true -e GOTRUE_PASSWORD_MIN_LENGTH=8 supabase/gotrue:v2.200.0 > /dev/null
  wait_for curl -fsS "http://127.0.0.1:$AUTH_PORT/health"

  # New tables are closed to the API until a step opens them, as in a new Supabase project: this finds a missing grant.
  # The live project gives them open (read on 26 December 2026): OPEN_DEFAULTS=1 does the same and finds a missing revoke.
  if [ -z "${OPEN_DEFAULTS:-}" ]; then
    sql -U postgres -c "alter default privileges for role postgres in schema public revoke select, insert, update, delete on tables from anon, authenticated, service_role" \
      -c "alter default privileges for role postgres in schema public revoke usage, select on sequences from anon, authenticated, service_role"
  fi
  if [ -n "${5:-}" ]; then sed "/^$5/,\$d" supabase/schema.sql > "$schema"; else cp supabase/schema.sql "$schema"; fi
  sql -U postgres -1 -f "$schema" > /dev/null
  rm -f "$schema"
  docker run -d --name "${n}_rest" --network "$n" -p "127.0.0.1:$REST_PORT:3000" -e PGRST_DB_URI="postgres://authenticator:localtest@${n}_db:5432/postgres" \
    -e PGRST_DB_SCHEMAS=public -e PGRST_DB_ANON_ROLE=anon -e PGRST_JWT_SECRET=$JWT_KEY postgrest/postgrest:v16.8 > /dev/null
  wait_for curl -fsS "http://127.0.0.1:$REST_PORT/site_settings"
}

# Supabase's own live signals, for start_project <name>. Needs RT_PORT. Its tenant is "realtime-dev", so ask with Host: realtime-dev.localhost.
stop_realtime() { docker rm -f "$1_rt" > /dev/null 2>&1 || true; }
start_realtime() {
  local n=$1
  stop_realtime "$n"
  sql -U supabase_admin -c "create schema if not exists _realtime" -c "alter schema _realtime owner to supabase_admin"
  docker run -d --name "${n}_rt" --network "$n" -p "127.0.0.1:$RT_PORT:4000" -e PORT=4000 -e DB_HOST="${n}_db" -e DB_PORT=5432 -e DB_USER=supabase_admin -e DB_PASSWORD=$PGPASSWORD \
    -e DB_NAME=postgres -e DB_AFTER_CONNECT_QUERY='SET search_path TO _realtime' -e DB_ENC_KEY=supabaserealtime -e API_JWT_SECRET=$JWT_KEY -e METRICS_JWT_SECRET=$JWT_KEY \
    -e SECRET_KEY_BASE=throwaway-throwaway-throwaway-throwaway-throwaway-throwaway-1234567890 -e ERL_AFLAGS='-proto_dist inet_tcp' -e DNS_NODES="''" -e RLIMIT_NOFILE=10000 \
    -e APP_NAME=realtime -e SEED_SELF_HOST=true -e RUN_JANITOR=true supabase/realtime:v2.86.3 > /dev/null
  wait_for curl -fsS -H "Host: realtime-dev.localhost" "http://127.0.0.1:$RT_PORT/api/tenants/realtime-dev/health" -H "Authorization: Bearer $(jwt anon)"
  for _ in $(seq 30); do [ "$(sql -U postgres -At -c "select to_regclass('realtime.messages') is not null and to_regprocedure('realtime.send(jsonb,text,text,boolean)') is not null")" = t ] && return; sleep 1; done
  echo "Live signals: tables not ready"; exit 1
}
# Supabase's own storage, for start_project <name>. Needs STORE_PORT. A step that uses it is run after this (or once more).
start_storage() {
  local n=$1
  sql -U supabase_admin -c "alter role supabase_storage_admin password 'localtest'"
  docker run -d --name "${n}_store" --network "$n" -p "127.0.0.1:$STORE_PORT:5000" -e SERVER_HOST=0.0.0.0 -e DATABASE_URL="postgres://supabase_storage_admin:localtest@${n}_db:5432/postgres" \
    -e PGRST_JWT_SECRET=$JWT_KEY -e AUTH_JWT_SECRET=$JWT_KEY -e ANON_KEY="$(jwt anon)" -e SERVICE_KEY="$(jwt service_role)" -e POSTGREST_URL="http://${n}_rest:3000" \
    -e STORAGE_BACKEND=file -e FILE_STORAGE_BACKEND_PATH=/var/lib/storage -e STORAGE_FILE_BACKEND_PATH=/var/lib/storage -e TENANT_ID=stub -e REGION=stub -e GLOBAL_S3_BUCKET=stub \
    -e FILE_SIZE_LIMIT=52428800 -e ENABLE_IMAGE_TRANSFORMATION=false -e DB_INSTALL_ROLES=false supabase/storage-api:v1.33.0 > /dev/null
  wait_for curl -fsS "http://127.0.0.1:$STORE_PORT/status"
}
# A long-lived key for a role, as Supabase's old-style keys: jwt anon, jwt service_role
jwt() { python3 - "$1" "$JWT_KEY" <<'PY'
import base64, hashlib, hmac, json, sys
b = lambda x: base64.urlsafe_b64encode(x).decode().rstrip("=")
h = b(b'{"alg":"HS256","typ":"JWT"}') + "." + b(json.dumps({"role": sys.argv[1], "exp": 4102444800}).encode())
print(h + "." + b(hmac.new(sys.argv[2].encode(), h.encode(), hashlib.sha256).digest()))
PY
}

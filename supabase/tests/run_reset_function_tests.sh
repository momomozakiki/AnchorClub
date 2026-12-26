#!/usr/bin/env bash
# Tests the admin-reset-password Edge Function in Supabase's own program for them, against one throwaway project on this computer.
#
#   needs: Docker on Linux, psql, Node and Python 3, and the internet once (the function loads supabase-js). Takes about 30 seconds.
#   usage: supabase/tests/run_reset_function_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
clean() { docker rm -f ac_fn_run > /dev/null 2>&1 || true; [ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; stop_project ac_fn; }
trap clean EXIT
docker rm -f ac_fn_run > /dev/null 2>&1 || true
start_project ac_fn 55440 59989 53010 "${CUT:-}"
export FN_PORT=53011 GATE_PORT=53012
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
# The function itself, unchanged. Your own certificate for the internet, if this computer needs one: CA_FILE=<file>.
docker run -d --name ac_fn_run --network host -v "$PWD/supabase/functions/admin-reset-password:/fn:ro" \
  ${CA_FILE:+-v "$CA_FILE:/etc/ssl/certs/ca-certificates.crt:ro" -e DENO_TLS_CA_STORE=system} \
  -e SUPABASE_URL="http://127.0.0.1:$GATE_PORT" -e SUPABASE_ANON_KEY="$(jwt anon)" -e SUPABASE_SERVICE_ROLE_KEY="$(jwt service_role)" \
  supabase/edge-runtime:v1.71.2 start --ip 127.0.0.1 --port $FN_PORT --main-service /fn > /dev/null
wait_for curl -fsS -X OPTIONS "http://127.0.0.1:$FN_PORT/"
python3 supabase/tests/test_reset_function.py || { docker logs ac_fn_run 2>&1 | tail -20; exit 1; }

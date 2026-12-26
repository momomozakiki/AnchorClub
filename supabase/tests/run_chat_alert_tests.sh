#!/usr/bin/env bash
# Tests alerts for chat (migrations/025_chat_alerts.sql and functions/chat-alert) on one throwaway project on this computer: a message goes
# in, Supabase's own tool in the database knocks at the function, and the function talks to a made-up Google in the test.
#
#   needs: Docker on Linux, psql, Node, openssl and Python 3. Takes about a minute.
#   usage: supabase/tests/run_chat_alert_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
T="$(mktemp -d)"
clean() { docker rm -f ac_alert_fn > /dev/null 2>&1 || true; [ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; rm -rf "$T"; [ -n "${KEEP:-}" ] || stop_project ac_alert; }
trap clean EXIT
docker rm -f ac_alert_fn > /dev/null 2>&1 || true
# At step 024. The tests then run 025 themselves.
start_project ac_alert 55445 59984 53024 '-- Alerts for chat (same as'
export FN_PORT=53025 GATE_PORT=53026 GOOGLE_PORT=53027 KEY_DIR="$T"
# The database lives in a container: from there this computer is the network's gateway.
export FN_FROM_DB; FN_FROM_DB="http://$(docker network inspect ac_alert -f '{{(index .IPAM.Config 0).Gateway}}'):$FN_PORT/"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$T/key.pem" 2> /dev/null && openssl pkey -in "$T/key.pem" -pubout -out "$T/pub.pem"
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
# The function itself, unchanged, with the key that is in the file named here, or none.
start_function() {
  docker rm -f ac_alert_fn > /dev/null 2>&1 || true
  docker run -d --name ac_alert_fn --network host -v "$PWD/supabase/functions/chat-alert:/fn:ro" -e SUPABASE_URL="http://127.0.0.1:$GATE_PORT" \
    -e SUPABASE_SERVICE_ROLE_KEY="$(jwt service_role)" -e FCM_URL="http://127.0.0.1:$GOOGLE_PORT" ${1:+-e FCM_SERVICE_ACCOUNT="$(cat "$1")"} \
    supabase/edge-runtime:v1.71.2 start --ip 0.0.0.0 --port $FN_PORT --main-service /fn > /dev/null
  wait_for curl -fsS -X OPTIONS "http://127.0.0.1:$FN_PORT/"
}
export -f start_function wait_for jwt
python3 supabase/tests/test_chat_alerts.py || { docker logs ac_alert_fn 2>&1 | tail -20; exit 1; }

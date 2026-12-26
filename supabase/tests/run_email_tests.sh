#!/usr/bin/env bash
# "Confirm email", as it will be once the club has a sender of its own (docs/own-address.md): the website's own code, Supabase's own login
# service with the setting on and the club's email, and a mailbox that is a folder on this computer. No email leaves it.
#
#   needs: Docker on Linux, psql, Python 3, Node and bun. Takes about 20 seconds.
#   usage: supabase/tests/run_email_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
T="$(mktemp -d)"; export MAILBOX="$T/box"; mkdir -p "$MAILBOX"
trap 'kill ${GATE:-} ${MAIL:-} ${FILES:-} 2> /dev/null || true; rm -rf "$T"; stop_project ac_mail' EXIT
export GATE_PORT=53032 MAIL_PORT=53033 FILES_PORT=53034
start_project ac_mail 55447 59982 53031 ''
python3 - <<'PY'
import sys; sys.path.insert(0, "supabase/tests")
from local_project import Person
Person("boss@demo.test", "Boss Two", "is_admin is_super_admin")
PY
HOST="$(docker network inspect ac_mail -f '{{(index .IPAM.Config 0).Gateway}}')"
python3 supabase/tests/mailbox.py $MAIL_PORT "$MAILBOX" & MAIL=$!
python3 -m http.server $FILES_PORT --directory docs/email > /dev/null 2>&1 & FILES=$!
docker rm -f ac_mail_auth > /dev/null
docker run -d --name ac_mail_auth --network ac_mail -p "127.0.0.1:$AUTH_PORT:9999" -e GOTRUE_API_HOST=0.0.0.0 -e GOTRUE_API_PORT=9999 \
  -e API_EXTERNAL_URL=http://localhost -e GOTRUE_SITE_URL=https://anchorclub.example/ -e GOTRUE_DB_DRIVER=postgres \
  -e GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:localtest@ac_mail_db:5432/postgres" -e GOTRUE_JWT_SECRET=$JWT_KEY \
  -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated -e GOTRUE_JWT_ADMIN_ROLES=service_role \
  -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=false -e GOTRUE_PASSWORD_MIN_LENGTH=8 -e GOTRUE_SMTP_MAX_FREQUENCY=1s -e GOTRUE_RATE_LIMIT_EMAIL_SENT=1000 \
  -e GOTRUE_SMTP_HOST="$HOST" -e GOTRUE_SMTP_PORT=$MAIL_PORT -e GOTRUE_SMTP_ADMIN_EMAIL=club@anchorclub.example -e GOTRUE_SMTP_SENDER_NAME=AnchorClub \
  -e GOTRUE_MAILER_TEMPLATES_CONFIRMATION="http://$HOST:$FILES_PORT/confirm-your-email.html" -e GOTRUE_MAILER_SUBJECTS_CONFIRMATION="Confirm your email" supabase/gotrue:v2.200.0 > /dev/null
wait_for curl -fsS "http://127.0.0.1:$AUTH_PORT/health"
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
bun supabase/tests/website_email.ts || { docker logs ac_mail_auth 2>&1 | tail -15; exit 1; }

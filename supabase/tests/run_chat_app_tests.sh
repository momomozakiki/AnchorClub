#!/usr/bin/env bash
# The phone app's own chat code, and the website's staff pages for chat, against one throwaway project on this computer, with Supabase's own live signals
# and its own storage for photos and documents.
#
#   needs: Docker on Linux, psql, Python 3, Node, bun and flutter. Takes about 30 seconds.
#   usage: supabase/tests/run_chat_app_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
command -v flutter > /dev/null || { echo "NOT TESTED: flutter isn't on this computer's path"; exit 1; }
. supabase/tests/local_project.sh
trap '[ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; stop_realtime ac_capp; stop_project ac_capp' EXIT
export RT_PORT=53018 RT_HOST=realtime-dev.localhost GATE_PORT=53019 STORE_PORT=53021
stop_realtime ac_capp
start_project ac_capp 55443 59986 53020 "${CUT:-}"
start_realtime ac_capp
start_storage ac_capp
# The rules for live signals and for the files' place need tables, which came with these programs just now. So the chat steps run once more.
for f in supabase/migrations/02[3-9]_*.sql supabase/migrations/03*.sql; do [ ! -f "$f" ] || sql -U postgres -1 -f "$f" > /dev/null; done
python3 - <<'PY'
import sys; sys.path.insert(0, "supabase/tests")
from local_project import Person
for a in (("gallen@demo.test", "Gallen Tan", "is_admin"), ("amy@demo.test", "Amy Four"), ("bob@demo.test", "Bob Five"), ("boss@demo.test", "Boss Two", "is_admin is_super_admin")): Person(*a)
PY
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
export ANON; ANON="$(jwt anon)"
(cd mobile && flutter test test/live_chat_test.dart)
PW=Test-pass-1234 bun supabase/tests/website_chat.ts   # the website's staff pages handle the report that the app sent

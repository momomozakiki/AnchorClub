#!/usr/bin/env bash
# The finished Android app on a made-up phone (an emulator that is already running), against one throwaway project on this computer, with
# Supabase's own programs. Never touches a real project. Started by .github/workflows/try-app.yml.
#
#   needs: Docker on Linux, psql, Python 3, Node, adb, one running emulator, and an APK that was built for http://10.0.2.2:53019
#          (the emulator's name for this computer) with the key that  run_phone_try.sh key  prints.
#   usage: supabase/tests/run_phone_try.sh <the APK> <folder for the pictures>
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
if [ "$1" = key ]; then jwt anon; exit; fi
trap '[ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; stop_realtime ac_try; stop_project ac_try' EXIT
export RT_PORT=53018 RT_HOST=realtime-dev.localhost GATE_PORT=53019 STORE_PORT=53021
stop_realtime ac_try
start_project ac_try 55443 59986 53020 ""
start_realtime ac_try
start_storage ac_try
# The rules for live signals and for the files' place need tables, which came with these programs just now. So the chat steps run once more.
for f in supabase/migrations/02[3-9]_*.sql supabase/migrations/03*.sql; do sql -U postgres -1 -f "$f" > /dev/null; done
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
python3 -u supabase/tests/phone_try.py "$@"

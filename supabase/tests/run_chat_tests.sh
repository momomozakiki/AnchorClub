#!/usr/bin/env bash
# Tests chat on the server (migrations/023_chat.sql and later) on one throwaway project on this computer, with Supabase's own live signals.
#
#   needs: Docker on Linux, psql, Python 3 and Node. Takes about a minute.
#   usage: supabase/tests/run_chat_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || { stop_realtime ac_chat; stop_project ac_chat; }' EXIT
# At step 022, with live signals as in a real project. The tests then run 023 themselves.
export RT_PORT=53014
stop_realtime ac_chat
start_project ac_chat 55441 59988 53015 '-- Chat on the server (same as'
start_realtime ac_chat
ANON="$(jwt anon)" python3 supabase/tests/test_chat.py

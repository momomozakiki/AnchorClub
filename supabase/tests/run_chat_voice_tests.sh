#!/usr/bin/env bash
# Tests voice messages in chat (migrations/029_chat_voice.sql) on one throwaway project on this computer, with Supabase's own storage.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_voice_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_voice' EXIT
export STORE_PORT=54966
# At step 028. The tests then run 029 themselves.
start_project ac_voice 55466 59966 53066 '-- Voice messages in chat (same as'
start_storage ac_voice
# The storage came just now, and its place for files is made by 028.
sql -U postgres -1 -f supabase/migrations/028_chat_files.sql > /dev/null
python3 supabase/tests/test_chat_voice.py

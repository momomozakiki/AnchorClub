#!/usr/bin/env bash
# Tests members who write to each other (migrations/033_chat_members.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_members_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_members' EXIT
# At step 032. The tests then run 033 themselves.
start_project ac_members 55469 59969 53069 '-- Members write to each other (same as'
python3 supabase/tests/test_chat_members.py

#!/usr/bin/env bash
# Tests the club chat and one to one (migrations/030_chat_direct.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_direct_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_direct' EXIT
# At step 029. The tests then run 030 themselves.
start_project ac_direct 55467 59967 53067 '-- Club chat and one to one (same as'
python3 supabase/tests/test_chat_direct.py

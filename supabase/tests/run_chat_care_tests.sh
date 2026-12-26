#!/usr/bin/env bash
# Tests care and control for chat (migrations/024_chat_care.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_care_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_care' EXIT
# At step 023. The tests then run 024 themselves.
start_project ac_care 55444 59985 53022 '-- Care and control for chat (same as'
python3 supabase/tests/test_chat_care.py

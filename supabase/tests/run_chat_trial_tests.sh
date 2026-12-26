#!/usr/bin/env bash
# Tests the trial group of chat (migrations/027_chat_trial.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_trial_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_trial' EXIT
# At step 026. The tests then run 027 themselves.
start_project ac_trial 55464 59964 53064 '-- A trial group for chat (same as'
python3 supabase/tests/test_chat_trial.py

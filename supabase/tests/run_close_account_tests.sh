#!/usr/bin/env bash
# Tests asking for an account to be deleted (migrations/032_close_account.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_close_account_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_close' EXIT
# At step 031. The tests then run 032 themselves.
start_project ac_close 55469 59969 53069 "-- Asking for an account to be deleted (same as"
python3 supabase/tests/test_close_account.py

#!/usr/bin/env bash
# Tests the phone app's newest version (migrations/026_phone_app.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_phone_app_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_app' EXIT
# At step 025. The tests then run 026 themselves.
start_project ac_app 55461 59961 53061 "-- The phone app's newest version (same as"
python3 supabase/tests/test_phone_app.py

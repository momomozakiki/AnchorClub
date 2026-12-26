#!/usr/bin/env bash
# Tests the safety fixes (migrations/021_safety_fixes.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 30 seconds.
#   usage: supabase/tests/run_safety_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_safe' EXIT
# At step 020. The tests then run 021 themselves.
start_project ac_safe 55438 59998 53008 '-- Safety fixes (same as'
python3 supabase/tests/test_safety.py

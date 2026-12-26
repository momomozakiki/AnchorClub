#!/usr/bin/env bash
# Tests introductions and deal records (migrations/020_introductions_deals.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 30 seconds.
#   usage: supabase/tests/run_introduction_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_int' EXIT
# At step 019. The tests then run 020 themselves.
start_project ac_int 55436 59996 53006 '-- Introductions between members, and deal records (same as'
python3 supabase/tests/test_introductions.py

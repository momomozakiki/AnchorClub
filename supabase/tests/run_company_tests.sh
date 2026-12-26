#!/usr/bin/env bash
# Tests member companies (migrations/018_member_companies.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_company_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_comp' EXIT
# At step 017. The tests then run 018 themselves.
start_project ac_comp 55434 59994 53004 '-- Member companies and their services (same as'
python3 supabase/tests/test_companies.py

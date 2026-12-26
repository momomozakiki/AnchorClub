#!/usr/bin/env bash
# Tests the feature switches (migrations/017_feature_switches.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 20 seconds.
#   usage: supabase/tests/run_feature_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_feat' EXIT
# At step 016. The tests then run 017 themselves.
start_project ac_feat 55433 59993 53003 '-- Feature switches (same as'
python3 supabase/tests/test_feature_switches.py

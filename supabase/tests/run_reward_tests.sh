#!/usr/bin/env bash
# Tests club rewards, partner offers and reasons (migrations/019_club_rewards.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 30 seconds.
#   usage: supabase/tests/run_reward_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_rew' EXIT
# At step 018. The tests then run 019 themselves.
start_project ac_rew 55435 59995 53005 '-- Club rewards, partner offers and the reasons for giving points (same as'
python3 supabase/tests/test_rewards.py

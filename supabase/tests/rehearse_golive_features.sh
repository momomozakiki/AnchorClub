#!/usr/bin/env bash
# Rehearses going live with steps 017 to 020 on one throwaway project on this computer, which starts at step 016 as the live
# one does: each step with its own check, the accounts and points before and after, then every way back in reverse, then all
# four steps again. docs/go-live-features.md has the order for the real thing.
#
#   needs: Docker on Linux, psql and Python 3. Takes about 30 seconds.
#   usage: supabase/tests/rehearse_golive_features.sh
#   AFTER_STEP: a command to run after every step, for example to try an older website or app against it.
#               It gets the step in $TAG and the ports in $AUTH_PORT and $REST_PORT.
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap 'stop_project ac_live' EXIT
start_project ac_live 55437 59997 53007 '-- Feature switches (same as'
python3 supabase/tests/rehearse_golive_features.py

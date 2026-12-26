#!/usr/bin/env bash
# Tests the two-step login for staff (migrations/022_two_step_login.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql, Python 3, Node, and bun with the packages of the website (npm ci). Takes about 30 seconds.
#   usage: supabase/tests/run_two_step_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; stop_project ac_two' EXIT
# At step 021. The tests then run 022 themselves.
start_project ac_two 55439 59999 53009 '-- Two-step login for staff (same as'
python3 supabase/tests/test_two_step.py

# Then the website's own code, with everybody as at the start, and the phone app's when flutter is there.
fresh() { sql -U postgres -c "delete from auth.mfa_factors" -c "delete from public.staff_recovery_codes" -c "delete from public.staff_two_step" \
  -c "update public.two_step_settings set required = false where id" -c "update public.profiles set status = 'approved', is_admin = false where email = 'amy@demo.test'" > /dev/null; }
export GATE_PORT=53013
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
fresh
PW=Test-pass-1234 bun supabase/tests/website_two_step.ts
if command -v flutter > /dev/null; then fresh; (cd mobile && flutter test test/live_two_step_test.dart); else echo "phone app: NOT TESTED, flutter isn't on this computer's path"; fi

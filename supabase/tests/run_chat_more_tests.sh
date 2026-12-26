#!/usr/bin/env bash
# Tests editing, names and the pinned message (migrations/031_chat_more.sql) on one throwaway project on this computer.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_more_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_more' EXIT
# At step 030. The tests then run 031 themselves.
start_project ac_more 55468 59968 53068 '-- Editing, names and the pinned message (same as'
python3 supabase/tests/test_chat_more.py

#!/usr/bin/env bash
# Tests photos and documents in chat (migrations/028_chat_files.sql) on one throwaway project on this computer, with Supabase's own storage.
#
#   needs: Docker on Linux, psql and Python 3. Takes about half a minute.
#   usage: supabase/tests/run_chat_file_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
trap '[ -n "${KEEP:-}" ] || stop_project ac_files' EXIT
export STORE_PORT=54965
# At step 027. The tests then run 028 themselves.
start_project ac_files 55465 59965 53065 '-- Photos and documents in chat (same as'
start_storage ac_files
python3 supabase/tests/test_chat_files.py

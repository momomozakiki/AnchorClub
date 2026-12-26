#!/usr/bin/env bash
# Proves that a backup can be put back: fills one throwaway project, saves it with supabase/backup/save.sh, removes it, puts the file into a
# second, new one with put_back.sh, and then logs in there as the same people.
#   needs: Docker on Linux, psql and Python 3. Takes about 40 seconds.
#   usage: supabase/tests/run_backup_tests.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
work="$(mktemp -d)"
trap 'stop_project ac_bk1; stop_project ac_bk2; rm -rf "$work"' EXIT
start_project ac_bk1 55462 59962 53062
python3 supabase/tests/test_backup.py fill "$work/before.json"
supabase/backup/save.sh "host=127.0.0.1 port=55462 user=postgres dbname=postgres" "$work/club.sql"
if supabase/backup/save.sh "host=127.0.0.1 port=55462 user=postgres dbname=postgres" "$work/club.sql"; then echo "FAIL a backup is never written over"; exit 1; else echo "PASS a backup is never written over"; fi
stop_project ac_bk1
start_project ac_bk2 55463 59963 53063
to="host=127.0.0.1 port=55463 user=postgres dbname=postgres"
head -c 30000 "$work/club.sql" > "$work/half.sql"
if supabase/backup/put_back.sh "$to" "$work/half.sql" > /dev/null 2>&1 && [ "$(sql -U postgres -Atc 'select count(*) from auth.users')" != 0 ]; then echo "FAIL half a file is refused"; exit 1; fi
echo "PASS half a file brings nothing"
supabase/backup/put_back.sh "$to" "$work/club.sql"
if supabase/backup/put_back.sh "$to" "$work/club.sql"; then echo "FAIL a project with members is refused"; exit 1; else echo "PASS a project with members is refused"; fi
python3 supabase/tests/test_backup.py compare "$work/before.json"

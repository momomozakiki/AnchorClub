#!/usr/bin/env bash
# Puts a file of save.sh into a NEW, EMPTY project, in one go: all of it or nothing. It refuses a project that has members.
#   needs: psql.   usage: PGPASSWORD=... supabase/backup/put_back.sh "host=... port=5432 user=postgres dbname=postgres" <file>
# First run supabase/schema.sql there, of the same version of the club's code as the file. Then this. Then the check it prints must say OK.
set -euo pipefail
[ $# = 2 ] && [ -r "$2" ] || { sed -n 2,4p "$0"; exit 1; }
here="$(cd "$(dirname "$0")" && pwd)"
[ "$(psql "$1" -XAtc 'select count(*) from auth.users')" = 0 ] || { echo "This project has members already. Nothing was changed."; exit 1; }
# The new project filled some tables itself (settings, switches, permissions). They come from the file.
{
  echo 'begin; set local session_replication_role = replica;'
  psql "$1" -XAtc "select 'delete from public.' || quote_ident(relname) || ';' from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'"
  grep -v '^SET transaction_timeout' "$2"
  echo 'commit;'
} | psql "$1" -Xq -v ON_ERROR_STOP=1 > /dev/null
psql "$1" -X -f "$here/check.sql"

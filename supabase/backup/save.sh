#!/usr/bin/env bash
# Saves everything the club has (members, logins, points, companies, chat's lists and settings) from a database into one file. It only reads.
# The file holds members' details: keep it like a key, never in the repository. How to use it: docs/first-member-app.md, "A backup of your own".
#   needs: pg_dump 17, or Docker (then it uses the one of Supabase's own Postgres).
#   usage: PGPASSWORD=... supabase/backup/save.sh "host=... port=5432 user=postgres dbname=postgres" <new file>
set -euo pipefail
[ $# = 2 ] || { sed -n 2,6p "$0"; exit 1; }
[ ! -e "$2" ] || { echo "$2 is there already. Nothing was saved."; exit 1; }
umask 077
dump=(pg_dump); case "$(pg_dump --version 2> /dev/null)" in *' '17.*|*' '18.*) ;; *) dump=(docker run --rm --network host -e PGPASSWORD supabase/postgres:17.6.1.054 pg_dump) ;; esac
# Only what the club's steps don't make themselves: the rows. The two tables left out belong to Supabase's own login program.
"${dump[@]}" "$1" --data-only --no-owner --schema public --schema auth --exclude-table auth.schema_migrations --exclude-table auth.audit_log_entries > "$2.part"
tail -5 "$2.part" | grep -q 'dump complete' || { echo "The copy is not complete."; exit 1; }
mv "$2.part" "$2"
echo "Saved in $2: $(wc -c < "$2") bytes."

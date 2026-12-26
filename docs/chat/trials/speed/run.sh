#!/usr/bin/env bash
# How long do the server's chat steps take? Makes its own throwaway Postgres in a temporary folder and removes it at the end.
# It never connects to anything else. Needs Postgres 14+ with pgcrypto and pgbench, Linux or WSL, about 1 GB of disk, 3 minutes.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; repo="$(cd "$here/../../../.." && pwd)"
bin="${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | tail -1)}"; d=$(mktemp -d /tmp/chat-speed.XXXXXX); run=()
if [ "$(id -u)" = 0 ]; then chown postgres "$d"; run=(runuser -u postgres --); fi          # Postgres refuses to run as root
unset PGPASSWORD PGSERVICE PGHOSTADDR DATABASE_URL
export PGHOST="$d" PGPORT=5599 PGUSER=postgres PGDATABASE=postgres PGOPTIONS="-c client_min_messages=warning"
cd /tmp
trap '"${run[@]}" "$bin/pg_ctl" -D "$d/data" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$d"' EXIT
"${run[@]}" "$bin/initdb" -D "$d/data" -U postgres -A trust >/dev/null
"${run[@]}" "$bin/pg_ctl" -D "$d/data" -w -l "$d/log" -o "-p $PGPORT -k $d -c listen_addresses= -c shared_buffers=256MB" start >/dev/null
sql() { "$bin/psql" -qX -v ON_ERROR_STOP=1 "$@" >/dev/null; }
sql -f "$repo/supabase/tests/supabase_stub.sql" -f "$repo/supabase/schema.sql" -f "$here/tables.sql" -f "$here/load.sql"
echo "messages remembered: $("$bin/psql" -Atc "select count(*) from public.chat_facts"), waiting: $("$bin/psql" -Atc "select count(*) from public.chat_waiting")"
echo "one remembered message: $("$bin/psql" -Atc "select round(pg_total_relation_size('public.chat_facts')::numeric/(select count(*) from public.chat_facts))") bytes with its indexes"
for b in push pull_100_of_2000 pull_nothing_new ack; do for c in 1 20; do
  mkdir -p "$d/l"; (cd "$d/l" && "$bin/pgbench" -n -c $c -j 4 -T 8 -l --log-prefix=t -f "$here/bench/$b.sql" >/dev/null 2>"$d/err") || { cat "$d/err"; exit 1; }
  sort -n -k3 <(cat "$d"/l/t*) | awk -v b=$b -v c=$c '{a[NR]=$3} END{printf "%s, %d at once: middle %.1f ms, slowest 5%% %.1f ms\n", b, c, a[int(NR*.5)+1]/1000, a[int(NR*.95)+1]/1000}'
  rm -rf "$d/l"
done; done

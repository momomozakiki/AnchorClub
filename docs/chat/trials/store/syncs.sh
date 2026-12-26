#!/usr/bin/env bash
# Does SQLite really push each save to the disk? Linux only, needs strace.
set -euo pipefail
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
for s in normal full; do
  n=$(strace -f -e trace=fsync,fdatasync python3 -c "
import sqlite3,os
c=sqlite3.connect('$d/$s.db',isolation_level=None); c.execute('pragma journal_mode=wal'); c.execute('pragma synchronous=$s'); c.execute('create table m(id int)')
for i in range(100): c.execute('insert into m values(1)')
os._exit(0)" 2>&1 | grep -c sync || true)
  echo "synchronous=$s: $n disk syncs for 100 saves"
done

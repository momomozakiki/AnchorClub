#!/usr/bin/env bash
# Rehearses going live with steps 026 to 032 on one throwaway project on this computer, which starts at step 025 as the live one does:
# each step with its own check, all data before and after, the website that is live now against every state, then every way back in reverse,
# then all seven steps again. docs/go-live-chat-files.md has the order for the real thing.
#
#   needs: Docker on Linux, psql, Node, bun, Python 3, and npm's packages. Takes about 50 seconds.
#   usage: supabase/tests/rehearse_golive_chat_files.sh [the commit whose website was live then; 3db4cab without it]
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
export SITE; SITE="$(mktemp -d)"
trap '[ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; rm -rf "$SITE"; stop_realtime ac_gochat; stop_project ac_gochat' EXIT
git archive "${1:-3db4cab}" src package.json tsconfig.json tsconfig.app.json tsconfig.node.json | tar -x -C "$SITE"
ln -s "$PWD/node_modules" "$SITE/node_modules"
export RT_PORT=53071 GATE_PORT=53072 STORE_PORT=53073
stop_realtime ac_gochat
start_project ac_gochat 55470 59970 53070 "-- The phone app's newest version (same as"
start_realtime ac_gochat
start_storage ac_gochat
# The rules for live signals need tables that came with these programs just now. The live project has them for long.
for n in 023_chat 024_chat_care 025_chat_alerts; do sql -U postgres -1 -f "supabase/migrations/$n.sql" > /dev/null; done
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
python3 supabase/tests/rehearse_golive_chat_files.py

#!/usr/bin/env bash
# Rehearses going live with steps 021 to 025 on one throwaway project on this computer, which starts at step 020 as the live one does:
# each step with its own check, all data before and after, the website that is live now against every state, then every way back in reverse,
# then all five steps again. docs/go-live-stages.md has the order for the real thing.
#
#   needs: Docker on Linux, psql, Node, bun, Python 3, and npm's packages. Takes about 50 seconds.
#   usage: supabase/tests/rehearse_golive_stages.sh [the commit whose website is live; origin/main without it]
set -euo pipefail
cd "$(dirname "$0")/../.."
. supabase/tests/local_project.sh
export SITE; SITE="$(mktemp -d)"
trap '[ -z "${GATE:-}" ] || kill "$GATE" 2> /dev/null || true; rm -rf "$SITE"; stop_realtime ac_stages; stop_project ac_stages' EXIT
git archive "${1:-origin/main}" src package.json tsconfig.json tsconfig.app.json tsconfig.node.json | tar -x -C "$SITE"
ln -s "$PWD/node_modules" "$SITE/node_modules"
export RT_PORT=53028 GATE_PORT=53029
stop_realtime ac_stages
start_project ac_stages 55446 59983 53030 '-- Safety fixes (same as'
start_realtime ac_stages
node supabase/tests/gateway.mjs $GATE_PORT > /dev/null & GATE=$!
wait_for curl -fsS "http://127.0.0.1:$GATE_PORT/auth/v1/health"
python3 supabase/tests/rehearse_golive_stages.py

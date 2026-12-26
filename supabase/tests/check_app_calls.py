"""Checks that every database call the Flutter app makes names a real function
and passes exactly that function's parameters (a typo would only show up on
a phone otherwise). Later migrations replace earlier versions of a function."""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
points = (root / "mobile/lib/src/points_api.dart").read_text()
companies = (root / "mobile/lib/src/companies_api.dart").read_text()
rewards = (root / "mobile/lib/src/rewards_api.dart").read_text()

sigs = {}
for f in sorted((root / "supabase/migrations").glob("*.sql")):
    sql = f.read_text()
    for m in re.finditer(r"drop function if exists public\.(\w+)\s*\(", sql):
        sigs.pop(m.group(1), None)
    for m in re.finditer(r"create (?:or replace )?function public\.(\w+)\s*\(([^)]*)\)", sql):
        sigs[m.group(1)] = sorted(p.strip().split()[0] for p in m.group(2).split(",") if p.strip())

bad = 0
# points_api.dart calls client.rpc('name', params: {...}); companies_api.dart and rewards_api.dart go through _ask('name', {...}).
calls = [c for name, dart in (("rpc", points), ("_ask", companies), ("_ask", rewards))
         for c in re.findall(name + r"\('(\w+)'(?:,\s*(?:params:\s*)?\{([^}]*)\})?\)", dart)]
for fn, body in calls:
    keys = sorted(re.findall(r"'(\w+)':", body or ""))
    if sigs.get(fn) != keys:
        bad += 1
        print(f"MISMATCH {fn}: app sends {keys}, database expects {sigs.get(fn)}")
print(f"{len(calls)} app calls checked, {bad} mismatched")
sys.exit(1 if bad or len(calls) < 20 else 0)

"""Checks that every database call the Flutter app makes names a real function
and passes exactly that function's parameters (a typo would only show up on
a phone otherwise)."""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sql = (root / "supabase/migrations/009_points_transfers.sql").read_text()
dart = (root / "mobile/lib/src/points_api.dart").read_text()

sigs = {}
for m in re.finditer(r"create or replace function public\.(points_\w+)\s*\(([^)]*)\)", sql):
    sigs[m.group(1)] = sorted(p.strip().split()[0] for p in m.group(2).split(",") if p.strip())

bad = 0
calls = re.findall(r"rpc\('(\w+)'(?:,\s*(?:params:\s*)?\{([^}]*)\})?\)", dart)
for fn, body in calls:
    keys = sorted(re.findall(r"'(\w+)':", body or ""))
    if sigs.get(fn) != keys:
        bad += 1
        print(f"MISMATCH {fn}: app sends {keys}, database expects {sigs.get(fn)}")
print(f"{len(calls)} app calls checked, {bad} mismatched")
sys.exit(1 if bad or not calls else 0)

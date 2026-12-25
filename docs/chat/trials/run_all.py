"""Runs the trials and writes each one's output to results/.
  python run_all.py          quick, about 3 minutes, writes nothing, shows the output
  python run_all.py full     the numbers in ../checks.md, about 25 minutes, writes results/*.txt
Needs Python 3.9 or newer and nothing to install. Voice also needs ffmpeg, disk syncs strace, speed a local Postgres: they are
skipped, and said so, when those are missing."""
import os, shutil, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__)); full = 'full' in sys.argv[1:]; py = sys.executable
linux = sys.platform.startswith('linux'); pg = linux and shutil.which('psql') and shutil.which('bash')
jobs = [
    ('store',          [py, 'store/world.py', '5000' if full else '100'], True),
    ('store_rules_off', [py, 'store/world.py', '1000' if full else '30', 'rules'], True),
    ('upgrade',        [py, 'store/upgrade.py'], True),
    ('disk_syncs',     ['bash', 'store/syncs.sh'], linux and shutil.which('strace')),
    ('voice',          [py, 'voice/cuts.py'], shutil.which('ffmpeg')),
    ('passing_on',     [py, 'passing-on/pass_on.py', '10000' if full else '300'], True),
    ('server_words',   [py, 'passing-on/server_words.py', '100000' if full else '1000'], True),
    ('files_a_year',   [py, 'files/usage.py'], True),
    ('files_ways',     [py, 'files/ways.py'], True),
    ('speed',          ['bash', 'speed/run.sh'], pg),
]
def finish(name, p, t):
    out = p.communicate()[0]; ok = p.returncode == 0
    print(f"\n=== {name}{'' if ok else ' FAILED'}, {time.time() - t:.0f} s\n{out}", flush=True)
    if full and ok:
        with open(os.path.join(here, 'results', name + '.txt'), 'w', encoding='utf-8', newline='\n') as h: h.write(out)
    return ok
bad = []
for name, cmd, can in jobs:
    if not can: print(f'\n=== {name} skipped, a tool it needs is not on this computer'); continue
    if not finish(name, subprocess.Popen(cmd, cwd=here, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding='utf-8'), time.time()): bad.append(name)
print('\nAll done.' if not bad else f'\nFailed: {bad}'); sys.exit(bool(bad))

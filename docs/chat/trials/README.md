# Trials of the chat plan

Small programs that test the **rules** in [../../chat.md](../../chat.md), not an app. None of this is part of the website, the phone app, the build or the
project's own tests. Don't copy code from here into the app: names are short and sizes are tiny on purpose.

```
python docs/chat/trials/run_all.py          about 3 minutes, shows the output
python docs/chat/trials/run_all.py full     about 25 minutes, writes results/*.txt again
```

Python 3.9 or newer is enough, with nothing to install. It has been run on Linux only, last from a fresh copy of this branch on 25 December 2026; Windows and Mac
should work but haven't been tried. Three parts need more and are skipped when it is missing. On Windows, run
those in WSL.

| Program | Question | Needs | Result |
|---|---|---|---|
| `store/world.py`, `store/phone.py` | Is anything lost or doubled when the app dies, the phone is full or the database is damaged? | | [store](results/store.txt) |
| `store/world.py 1000 rules` | What goes wrong without each rule? | | [store_rules_off](results/store_rules_off.txt) |
| `store/upgrade.py` | Can an upgrade be stopped at any step? | | [upgrade](results/upgrade.txt) |
| `store/syncs.sh` | Does SQLite push every save to the disk? | Linux, `strace` | [disk_syncs](results/disk_syncs.txt) |
| `voice/cuts.py` | How big is a voice message, and does a cut-off one play? | `ffmpeg` | [voice](results/voice.txt) |
| `passing-on/pass_on.py` | Does every message arrive once, and only to the right people? | | [passing_on](results/passing_on.txt) |
| `passing-on/server_words.py` | The other way, words on the server. Not the design | | [server_words](results/server_words.txt) |
| `files/usage.py` | How much is stored and moved in a year? | | [files_a_year](results/files_a_year.txt) |
| `files/ways.py` | Ten ways people send files: how many copies? | | [files_ways](results/files_ways.txt) |
| `speed/run.sh` | How long do the server's steps take? | Linux, Postgres 14 or newer | [speed](results/speed.txt) |

`speed/run.sh` makes its own Postgres in a temporary folder and removes it. **Never run `speed/tables.sql` or `speed/load.sql` on a real project.**

The stories use fixed random numbers, so everyone gets the same ones. Times in ms depend on the computer.

## What the trials assume

- **Store:** 3 phones, 2 chats, 25 to 70 acts, each step has a 6% chance that the app dies. One sound frame is 10 bytes and 2 minutes is 12 frames. The
  server is simulated and always reachable. The app dies between steps, and the disk keeps what was written. A real power cut isn't simulated.
- **Passing on:** 4 people, 5 phones, one group, up to 90 days away, 10 to 20% of requests or answers lost.
- **A year of files:** 200 members, 12 groups of 50, 600 files a month; 80% photos of 150 to 350 KB, 20% documents, middle size 0.8 MB; half of the sends
  repeat a file. 40% of members open the app 8 times a day, 35% twice, 15% every 3 days, 8% every 2 weeks, 2% never. All are guesses: change them in
  `club()` when the club has real numbers.
- **Voice:** a made sound with the rhythm of speech, not a voice. Someone has to listen before 32 kbps is final.
- **Speed:** 2,000 made-up members, 200 groups of 50, 1,000,000 remembered messages, on a 4-core Linux computer, no network. Supabase's free server is smaller.

## Not tested at all

A real phone. The app's code. Live Supabase: signals, storage, alerts. A real power cut. How the voice sounds. The locked (encrypted) database's speed.
Whether the phone's earpiece and screen behave as planned.

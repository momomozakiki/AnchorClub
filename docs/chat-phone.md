# Chat's store on the phone (stage 13)

**What it is:** where a member's chats live. The server forgets words once the phone has them, so the phone must never lose or double one.
**Built and tested on 26 December 2026.** It has no screen yet: that is [stage 14](chat-screens.md). The rule numbers (P1, R12) are those of [chat.md](chat.md).

## What is where

```
<app's own folder>/chat/<account id>/
  chat.db      the messages, groups and people         ─┐
  journal.db   what came in and what I did since the copy ├─ encrypted, one key for each account
  copy.db      yesterday's safety copy                  ─┘
  open         an empty mark: the app didn't close properly, so look closely at the next start
the key        in the phone's own key store (Android Keystore, iPhone Keychain). It never leaves the phone
```

| File in `mobile/lib/src/chat/` | Does |
|---|---|
| `chat_store.dart` | The database: saving, sending, deleting, the journal, the copy, versions |
| `chat_box.dart` | The folder and the key |
| `chat_sync.dart` | Carries messages between the store and the server, one round at a time |
| `chat_api.dart` | The calls and the live signal |

## How nothing gets lost

```
 a page comes in ──► journal ──► database (all of it or nothing) ──► "I have it" to the server ──► the server drops the words
 I press Send    ──► journal ──► database: message and its place in the line ──► sent, with the same id for life
```

Each line in the journal has a number, and the database notes in the same transaction which line it has done. So after a kill the app knows exactly what is
left to do, and after damage it puts back the copy and does every line since.

## Logic and flow check

| Found while building | Done |
|---|---|
| Playing "my own acts" again at every start, as the plan said, would send a message once more that was refused twice | The database notes the journal's line number. Only what it hasn't done is played |
| Two messages written in the same thousandth of a second, or after the clock was set back, could change places | A new one always stands after the last |
| A message exactly 24 hours old was neither sent nor asked about, for ever | Found by the random stories. Both sides now use the same border |
| A key store that doesn't answer looks like "no key" | No answer: chat waits. No key: the old chats are set aside, never deleted |
| A kind of message that a newer app sends (roadmap, item 37) | It is kept whole. The next version of the app finds the photo's details in it |
| A server put back from its own backup would give a number a second time and stop everything | Both messages are kept |
| "Do not send" at the very moment it goes out | It is taken back from everybody as soon as its number is known |
| One message the server stumbles over would hold up all others | After three tries it says "Not sent" |

## Decisions, with the reason

| Decided | Why |
|---|---|
| `sqlite3` with SQLite3 Multiple Ciphers | Kept up to date, free (MIT), and it encrypts the side files too. SQLCipher's old package is no longer made |
| The journal is a second small database, not a text file | It has to be encrypted and survive a kill in the middle of a line. SQLite does both already |
| Files and voice have no tables yet | They come with stages 18 and 19 as the next version of the database. An upgrade from version 1 is tested, killed at every step |
| Saving waits for the disk each time (`synchronous = FULL`) | With less, a power cut can lose a message the server has dropped already |
| One round of talking at a time; a look every 60 seconds while the app is open | The signal can get lost. The server also needs a sign of life within 3 minutes to ring at all |
| After a lost connection: 1, 2, 4 up to 30 seconds and a random part | A whole club doesn't come back at the same moment |
| Refused messages aren't tried again by themselves | The plan. The words stay, with the reason and a button |

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Each rule by its own test; the files as they lie on the disk at every step of an act are opened again, as after a kill; damage to the files; a full phone; a lost key; an upgrade | `mobile/test/chat_store_test.dart`, on the real encrypted SQLite | 37 of 37 |
| In it, 150 random stories: three phones, hundreds of kills and lost answers, deletes, leaving and joining | the same file | All end right |
| The same code against Supabase's own programs, live signals too | `supabase/tests/run_chat_app_tests.sh` | Pass. From one phone to the other: 36 ms on one computer |

**Not tested:** a real phone. There, the kill, the key store after an Android update, and a power cut must be tried once ([For the owner](roadmap.md#for-the-owner)).
**For the iPhone app (stage 23):** the folder must be left out of iCloud backups, and be readable while the phone is locked.

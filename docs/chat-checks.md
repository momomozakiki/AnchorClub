# Chat: how the plan was checked

Read this only to change a rule in [chat.md](chat.md). Rule numbers (D, P, R, F) are the ones there. 25 December 2026. All tests used
throwaway scripts that aren't in this repository. **Not tested:** a real phone, live Supabase, any app code.

## 1. What the new plan changed from the second version

| Before | Now | Why |
|---|---|---|
| Words on phones, but "keep them on the server" advised | Phones only is the design; the other way is section 7 | The owner said "Same for chat" |
| "Write the file first, then its row" was all it said about saving | P1 to P8, a check at start, a journal and a daily safety copy | The server drops a message once the phone has it, so the phone must not lose it |
| No voice | Voice messages, 2 minutes | The owner asked |
| Reported file gone after 30 days, even with the report open | Kept until the report is closed, moved up after 14 days | A voice message has no words, so the file is the only proof |
| Two tables for removed and blocked files | One, with a number for each removal | See gap 1 |

## 2. Gaps the check found in the new plan, all fixed in it

1. A photo an admin removed "may be shared again" was removed again each time a phone caught up. Removals now have numbers (P6).
2. When the same photo waited in two chats, the server kept one of them for the full 14 days. The phone now answers for every message (P3).
3. If the first waiting copy was gone, the phone gave up though another was there (P7).
4. A person could erase a file that was still waiting to be sent (P4).
5. After a full removal, a phone that came later was told to fetch the file and kept waiting for it (R5).
6. Deleting a message before its file had come left the file on the server for 14 days (P3).
7. A message deleted "for me" came back after a damaged database was rebuilt. My own acts are now in the journal (P1).
8. Moving a recording into the folder at Send, and a crash right then, lost it from its chat. It is now copied (section 8).
9. After a rebuild, "this sound is already in the folder" was taken as "already sent", and a recording was dropped. Its id decides now.
10. The same after a crash between Send and the database: the check at start now finishes the Send.
11. Read by eye: a logged-out phone can't be reached by a full removal; someone not approved must still get removals; an uninstalled app means
    lost chats; deleting a message not sent yet must cancel it. All are now said in the plan.

## 3. The phone's store: real SQLite and real files

Random stories with 3 phones, 2 chats, up to 70 acts: write, photo, record, cancel, delete, erase, full removal, sync, daily copy. The app is
killed at random at 28 marked points between the steps. Extra sets add a full phone, a full database, and random damage to the
database file. **20,000 of 20,000 ended right:** no message, file or recording lost or doubled, no record without a file, no file without a record,
nothing deleted that came back, nothing left on the server.

Each rule switched off, 1,000 stories each:

| Rule off | Went wrong | What happened |
|---|---|---|
| Check at start | 98% | Half files, broken recordings |
| File before record (P1) | 95% | Message without its picture |
| Journal, with damage | 90% | Messages gone for good |
| Tell the server only after saving (P3) | 59% | Messages gone for good |
| Cut a recording to whole frames | 59% | Broken recordings |
| Can't erase what waits to be sent (P4) | 49% | Couldn't be sent |
| One transaction per act (P2) | 16% | Sent, but still offered as unsent |
| My own deletes in the journal, with damage | 16% | Deleted messages came back |
| Removals numbered (P6) | 14% | Files stuck on the server |
| Copy the recording, don't move it | 13% | Voice message in no chat |
| Removal empties the waiting box (R5) | 11% | A removed file came back |
| "Not needed" (P3) | 9% | Files stuck on the server |
| Finish a pressed Send at start | 9% | Message lost |
| Answer for every message (P3) | 8% | Files stuck on the server |
| Mark before erasing (P5) | 6% | Erased file came back |
| The recording's id decides | 0.8% | Voice message lost |

**Saving for good:** 100 saves gave 107 disk syncs with `synchronous=FULL` and 6 with `NORMAL`. SQLite's page says that with NORMAL
transactions "might rollback following a power failure". Cost on the test computer: 0.12 ms against 0.01 ms a save.
**Upgrade:** killed after each statement: 10 of 10 right with the version number in the same transaction, 2 of 8 without.

## 4. Voice

Made with a speech-like test sound, 24 kHz, one channel.

| | 1 minute | 2 minutes |
|---|---|---|
| 24 kbps | 0.19 MB | 0.38 MB |
| **32 kbps, the choice** | 0.25 MB | 0.50 MB |
| 48 kbps | 0.37 MB | 0.74 MB |

Cut at 200 random places, as a crash would: `.m4a` opened 0 times, `.aac` cut to whole frames played without an error 200 times.
How 32 kbps **sounds** with real voices needs an ear and real phones; 48 kbps is the way out if it isn't clear.
With messages of 40 seconds: one to a group of 50 is 8 MB of downloads, so the free plan's 5 GB a month covers about 600 of them, shared with
photos. A member who gets 20 a day stores about 1.2 GB a year, and nothing is cleaned up by itself (D5).

## 5. Passing on

10,000 random stories, 4 people and 5 phones, with lost requests and answers, crashes, up to 90 days away, edits, deletes and rejoining: all ended
right. Switched off one at a time: only people in the chat may fetch 61% wrong, tell the server after saving 41%, look in the folder first 33%, delete
marks 31%, check the print 24%.

## 6. One copy per person, waiting time, cost and speed

A made-up club: 200 members, 12 groups of 50, 600 files a month for a year, half of the sends repeating a file. These are assumptions.

| | Copy at every send | Once on the server | On each phone (D3) |
|---|---|---|---|
| Server after a year | 4.4 GB | 1.7 GB | about 0.16 GB, only waiting |
| Average phone | 1.1 GB | small, needs a connection | 0.7 GB |
| Downloads a month | 18 GB | depends | 11.5 GB |

Saved on the phone: 14% with few repeats, 36% with half, 55% with many; 83% for one poster in six groups; nothing for 20 new photos.
People who miss a file that waits 3, 7, 14 or 30 days: 9.4%, 4.3%, 1.8%, 0.5%. With no waiting copy at all, 41% of files never arrive in 30 days.
Free plan: about 260 files a month in groups of 50. Pro (US$25): about 13,000.

Trial database with 995,500 messages, one user, and the slowest 5% with 20 at once: send to a group of 50 1.1 and 14 ms; pull 100 of 2,000
3.3 and 33 ms; pull with nothing new 0.4 and 3 ms; ack 0.2 and 2 ms. Supabase's free server is smaller. Singapore to Ireland is about 175 ms a
trip (published figure).

## 7. The other way: words on the server for 12 months

Not the design. Files would stay on phones. It helps when a phone is lost, on a second phone and on the website, and an admin can check a report
directly. It costs about 300 MB a million messages, and the club's server then holds a year of chats. If the owner ever picks it, catching up needs these
rules (100,000 random stories; without them 45% ended wrong):

- `chat_sync(chat, stay, after)` returns `start_no`; the phone drops everything before it.
- It answers `reset` when `after` is empty, `stay` differs, `after` is ahead of the server, or more than 300 changes wait.
- Ignore a change to a message older than the part that is loaded.
- After loading an older page, catch up again from that page's own change number.

## 8. Sources

- SQLite: [write-ahead log](https://www.sqlite.org/wal.html), [how a database gets damaged](https://www.sqlite.org/howtocorrupt.html),
  [files inside or outside](https://www.sqlite.org/intern-v-extern-blob.html) (faster outside above about 100 KB; a 2011 test on a PC)
- drift: [encryption](https://drift.simonbinder.eu/docs/platforms/encryption/) (it now points to SQLite3MultipleCiphers),
  [testing upgrades](https://drift.simonbinder.eu/migrations/tests/)
- Voice: [Android formats](https://developer.android.com/media/platform/supported-formats),
  [Android, sharing the microphone](https://developer.android.com/media/platform/sharing-audio-input),
  [record](https://pub.dev/packages/record), [just_audio](https://pub.dev/packages/just_audio),
  [Apple, interruptions](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions). The loss of sound from before a call is one
  developer's [report in Apple's forum](https://developer.apple.com/forums/thread/781778), not Apple's own statement
- Supabase: [deleting stored files](https://supabase.com/docs/guides/storage/management/delete-objects), and its pages on limits, broadcast and authorization

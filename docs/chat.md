# Chat: concept, logic and flow (for agents)

**Status: planned, not built.** Second version, 25 December 2026. Nothing in this file exists in the code or the database
unless it is listed under "Reuse these". The owner said "Only plan first", so build nothing until they ask for it.

Marks used below: **[decided]** the owner said it. **[suggested]** a proposal the owner hasn't answered. Ask before
building on a suggested point.

Look, layout, colours and where Chat sits in the menu belong to the owner's own app design. That theme wins. This file
covers features, data, states, flow, security and speed. The older clickable design is only a picture of the first flow;
where it differs from this file, this file is right. The owner's private plan: [plan](https://claude.ai/artifact/K88g1QkEVQ5sDeSAH4mH7k).
Read next: `docs/roles-permissions.md` and `docs/points-transfers.md`.

## 1. Concept

Group chat for approved members, like WhatsApp. Admins open the groups. **Each person's phone is the home of their
messages, images and documents.** The server passes a message on and drops its words once every phone has it. A phone keeps
one copy of each file, in the app's own folder, and every chat on that phone points to that copy.

## 2. Decisions

| # | Decision | State |
|---|---|---|
| D1 | Admins open groups; members don't | [decided] |
| D2 | Members can't message each other one to one at first | [decided] |
| D3 | Admins read only chats they are in, plus reported messages | [decided] |
| D4 | No image or document is kept on the server. It is kept on each person's phone, in the app's own folder. "Same for chat" | [decided], replaces "12 months on the server" |
| D5 | One copy of a file per person. Sending on points to that copy, never a new one | [decided] |
| D6 | A person's delete removes the pointer, not the file. Files are never deleted automatically | [decided] |
| D7 | An admin can fully remove any image or document, harmful or not | [decided] |
| D8 | Phone app first. The website can't be a safe home for chats (section 9) | [suggested], was "website first" |
| D9 | Messages wait on the server until every phone has them: words 30 days at most, files 14 days | [suggested] |
| D10 | The server keeps facts without words for 12 months: message id, sender, time, fingerprint | [suggested] |
| D11 | A report puts a copy of the reported words on the server until 90 days after it is closed | [suggested], an exception to D4 |
| D12 | An admin removes files they can already see, plus reported ones, not files in chats they can't read | [suggested] |

D1 and D2 are permissions, so the owner can change them on the Permissions page.

**The writer's advice, waiting for the owner:** keep files on phones (D4 to D7), but keep message *words* on the server for
12 months. Section 14 has the reasons and what would change.

## 3. Words used here

- **Chat**: `kind` is `group`, `club` (one member and the staff) or `direct`.
- **Owner**, **helper**: who runs a group, and a member the owner picked to help. **Staff**: from `_role_of()`.
- **Event**: anything passed on: a message, an edit, a delete, a system line. **no**: its number in its chat, 1, 2, 3.
- **Waiting box**: events and sealed files that some phone hasn't fetched yet.
- **Print**: a file's SHA-256 fingerprint. The same bytes always give the same print.
- **My files**: the app's own folder on the phone, one copy per print.

## 4. Permissions (5 new, 28 become 33, new group `chat`)

| Key | Label | Super Admin | Admin | Member | Member cell |
|---|---|---|---|---|---|
| `chat.use` | Use chat | on | on | on | free |
| `chat.open_groups` | Open groups and choose who is in them | on | on | off | free |
| `chat.direct` | Message a member one to one | on | on | off | free |
| `chat.moderate` | Handle reports, remove messages and files, stop someone chatting | on | on | off | locked off |
| `chat.settings` | Chat settings, and pause all chat | on | off | off | locked off |

The Developer always has all of them. Traps when adding them, checked against the code on 25 December:

- `permission_keys.grp` has a CHECK listing five groups: add `chat`.
- `role_permissions` needs a row for each new key and role, or `_has_perm_as()` answers false.
- `_perm_lock()` locks every member cell except `points.send`; `_perm_lock_reason()` explains it. Let the three free cells through.
- `src/domain/permissions.ts` mirrors keys, locks and groups; `tests/permissions.test.ts` compares it with the SQL.
- `mobile/lib/src/points_api.dart` has a fallback list in `Perms`.

## 5. Data

**On the server** (next database step; 015 is the latest today)

| Table | Holds | Gone when |
|---|---|---|
| `chats` | kind, name, owner, who may write, `last_no`, `closed_at` | 30 days after closing |
| `chat_people` | who is in, helper, `stay` (new id at each join), `from_no`, `read_no`, muted, how they left | with the chat |
| `chat_phones` | one row per installed app: person, `last_seen`, alert address | log out, or 90 days unseen |
| `chat_got` | per phone and chat: `got_no`, everything up to here is saved | with the phone |
| `chat_waiting` | the event itself: `chat_id`, `no`, `id`, kind, sender, words, target, reply target, file details, `salt` | every phone has it, or 30 days |
| `chat_files_waiting` | the sealed file's path, size, and which phones still need it | every phone has it, or 14 days |
| `chat_facts` | `id`, `chat_id`, `no`, sender, time, fingerprint of the words, file print, `gone_no`. **No words**. About 217 bytes a message | 12 months |
| `chat_file_removals`, `chat_blocked_files` | prints an admin removed, and prints that may not be shared again | kept |
| `chat_reports` | the reported words, the reason, the outcome | 90 days after closing |
| `chat_stops`, `chat_settings`, `chat_log`, `chat_rate` | who is stopped, settings, who did what, sending speed | log: 12 months |

Row level security on, **no** rights for `anon` or `authenticated` on any of them. Every change goes through a
`security definer` function with `set search_path = ''` and an explicit `revoke ... from public, anon`. Answers use the
points shape `{ok, error, message, ...}`.

**On the phone** (one SQLite database plus one folder)

| Table | Holds |
|---|---|
| `messages` | everything this phone received or sent, per account |
| `files` | one row per **print** (unique): path, size, type, date |
| `file_links` | chat, message, print, and the name used there. This is the pointer |
| `source_prints` | print of the original picture -> print of the version sent, so picking it again makes no new copy |
| `outbox`, `marks` | messages not sent yet; `after` per chat and `gone_after` |

**SQLite holds the messages, pointers and file details; the full image or document is a file in the app folder.** Reason: SQLite's
own test found files over about 100 KB faster to read from a separate file than from inside the database (a 2011 test on a PC, so
a guide only), and Android's guide says to use a file for anything several times larger than 4 KB. The database also stays small. Write the file first, then
its row, so a crash never leaves a row that points to nothing.
[suggested] Keep a very small preview, under about 10 KB, inside SQLite, so a chat scrolls without opening the full files. Measure
it on a real phone.
SQLite doesn't lock itself. Use an encrypted build of it, with the key in the phone's key store.

## 6. Passing on: the rules

Main calls: `chat_push(chat, id, kind, ...)`, `chat_pull(phone)` for **all chats in one call**, `chat_ack(phone, [chat, no])`.

```
sender:   waiting (clock) -> sent -> received by all -> seen
              refused: "Not sent" + the reason, words kept, no automatic retry
receiver: signal or alert -> pull -> save on the phone -> ack -> server drops it when the last phone has acked
```

Each rule was switched off in a random simulation (section 13); the note says what broke.

1. **The same id is saved once.** The client makes the UUID. A repeat gets the first answer. Check this before anything else.
2. **Ids are remembered after the words are gone** (`chat_facts`). Else a late repeat is passed on again as a new message.
3. **Numbers come from the server**, one per event, with the chat row locked. Phone clocks are never used.
4. **Ack only after the phone has saved it.** Else a crash loses a message nobody has any more.
5. **Delete marks outlive the words.** A phone pulls every mark newer than its own `gone_after`, also after months away and
   also when its person left the chat. A mark is an id, never words.
6. **A delete also empties the waiting box:** the waiting words, their edits, and the waiting file, by message number.
7. **Away longer than the limit:** the phone shows one line, "Some messages are missing: you were away more than 30 days".
   Never hide the gap.
8. **A phone unseen for a long time doesn't lose the last 30 days.** The limit counts from each message, not from the phone.
9. **Rejoining:** new `stay`, `from_no = last_no`. Answers asked for with an old `stay` are thrown away.
10. **Unread** is counted on the phone: `no > read_no`, not mine, not deleted. `read_no` is on the server, only goes up, and
    is capped at `last_no`, so an altered app can't break it.
11. **Received and seen** come from `got_no` and `read_no`. In groups they load when asked for, never live.
12. **A reply carries only the id** of the message it answers. The phone shows its own copy, or "Earlier message". So nobody
    can fake a quote, and nobody sees words from before they joined.
13. **A waiting message older than 24 hours** isn't sent by itself. The app asks first.

**Live signal:** one private channel per person, `inbox:<their id>`, carrying only `{chat, no}`. It is sent only to people
who are in the chat at that moment and were here in the last 3 minutes. Never put words in it: Supabase Realtime stores
database broadcasts for up to 72 hours. A channel per chat was dropped: Supabase checks access only at joining and at login
renewal, so someone just removed would keep hearing it for up to an hour, and a person in many chats would need many joins
(100 joins a second and 100 channels a connection are the limits). One lost signal does no harm; the next pull catches up.

## 7. Flows

**F1 Open a group.** `chat.open_groups` -> name, picture, who may write, people by hand or by element -> one transaction. By
element adds today's members once. It skips anyone who left that group by themselves, and says so when it would pass the
limit of 50.

**F2 Join.** Sees from now on. The server has nothing older to give.

**F3 Send.** Check in this order: known id, approved and `must_change_password` off, `chat.use`, in the chat, chat open, not
paused, not stopped (except club), who may write, length 1 to 2,000, speed. Then number it, put it in the box, signal.

**F4 Receive.** Section 6. My other phone receives my own messages the same way.

**F5 Delete.**
- *For me:* the pointer goes from my chat. The file stays in My files.
- *For everyone* (own messages, up to 12 months): the words and the pointer go from that chat on every phone, at its next
  contact. **The file stays in the folder of everyone who already has it, and in chats it was sent on to.** Say so before
  the sender confirms: "People who already have the file keep it."
- For 7 days the phone keeps the deleted words hidden, only so they can still be reported.

**F6 Report.** The reporter's phone sends the message, up to 5 before and after that this person could see, and each one's
`salt`. The server works out the fingerprints and marks each line "matches what was sent" or "can't be confirmed"; gaps in
`no` show what was left out. A reported file is handed over sealed and waits until the report is closed, 30 days at most.
The reported person isn't told who reported. Staff see "a member reported this"; only a Super Admin can open the name, and
that is logged. The reporter is told "handled" or "nothing wrong".
- A report about an admin goes only to Super Admins; about a Super Admin, only to the Developer. Check the reported
  person's role **now and at the time**, and never show a report to the person it is about.
- Every look asks the database again, so an admin who loses the role in the middle can open nothing more. What is already on
  their screen can't be taken back. The report stays open for the others. Two admins closing it: the second is told who did.
- Report a person without a message is allowed, so a member can complain about an admin who reads the club chat.

**F7 Removed or leaves.** No more events from that moment. What the phone already has stays on it, as in any app that keeps
chats on the phone. Waiting messages to that chat are dropped, with the reason. Removing by mistake: "Undo" within 24 hours
puts the person back with the same `from_no`. For those 24 hours their phones still count in the waiting box, so nothing is
missing when they return.

**F8 Owner leaves, loses the role, or closes the account.** Hand over first. Otherwise the group passes to another admin in
it, else to a Super Admin, who sees from then on. A system line says so.

**F9 Not approved any more.** Nothing goes in or out, at once, but they stay in the groups for 7 days, hidden, and their phones still count in
the waiting box. Approved again within 7 days: everything is as it was. This saves the club from one wrong tap.

**F10 Account closed.** Membership, phones and waiting events go. Others see "Former member" and keep what they received. If
the person asks for erasure, a Super Admin can send one "remove everything from this person" event to all phones.

**F11 Close a group.** Nobody can write. Phones keep their history. A Super Admin can reopen it for 30 days.

**F12 Pause all chat.** Refuses new messages except from Super Admins. Pulls still work, so nothing gets stuck.

**F13 Log out.** Logging out **must not erase the only copy**. Ask: "Keep chats on this phone, locked" (the default) or
"Remove them from this phone". Kept chats open only for the same account. Stop alerts on this phone.

**F14 New, lost or second phone.** A new phone starts empty, from now on, and the person's other phone shows "A new phone was
added". At most 2 phones a person at first. "Log out everywhere" ends the other logins. History moves only if there is a
backup, which isn't designed yet (section 15).

## 8. My files: images and documents

One rule: **the print is the file.** Same print, same copy.

**Send.** Pick -> if `source_prints` or the folder knows it, use that copy -> else make the version to send (photo: longest
side 1,600 px, location removed) and save it in the folder -> seal it with a fresh key -> upload -> `chat_push` with print,
size, type, name and key. The person's original in the phone gallery is never touched. A photo that is already small and has
no location data is **not** changed again, or its print would change and a second copy would appear.

**Receive.** Look in the folder for the print **just before** downloading (two chats can ask at the same moment). There: add a
pointer, download nothing, tell the server "have it". Not there: download, open, work out the print, compare. Wrong print,
or a print on the blocked list: throw it away. Save, add the pointer, ack.

**Send on.** A new message with the same print. No second copy on the sender's phone, and none on a phone that already has it.
The sender's app **always** uploads, because the server has no copy, and never learns whether the receiver had the file.
That would tell people what others hold.

**Different bytes are different files.** Two phones shrinking the same photo, a screenshot, or an edited document with the same
name each make their own file. Show the date beside equal names. Don't guess that two pictures are "the same".

**Delete.** F5: pointers only. My files lists every file with where it is used, or "not in any chat". [suggested] A separate
button, "Erase from this phone", for a full phone; it says which chats will then show "File not on this phone".

**Ask again.** If a file isn't on the phone (new phone, too late, erased), the app can ask the sender's phone to send it to
this person again. It works only while both are in the chat and the sender still has it.

**Full removal by an admin (D7).** Confirm with a reason, and choose "may be shared again" or "never again". Then: waiting copies
go at once; every phone that got it removes it from the app's folder at its next contact and shows "Removed by the club";
"never again" adds the print to the blocked list, and phones and server refuse it. It is logged: who, when, why, which
print. **What it can't do:** reach a phone that stays offline, an app that was changed, or a copy saved outside the app. A
file changed by one byte has a new print.

**Limits** [suggested]: photo 1 MB after shrinking, document 10 MB, 30 files a day per person. Types: JPEG, PNG, WebP, PDF, Word,
Excel, PowerPoint, text. Refuse programs, web pages, SVG, archives and Office files with macros. Photos download by
themselves; documents over 2 MB wait for Wi-Fi or a tap.

**The folder on each phone** (from Google's and Apple's documentation)

| | Android | iPhone |
|---|---|---|
| Where | app-specific **internal** storage | `Library/Application Support` |
| Can other apps read it | no | no |
| Shows in the gallery | not by itself; "Save to phone" makes a copy outside | same |
| App uninstalled | **files are removed** | not stated on the page read; treat as removed |
| Phone's own backup | Google's cloud backup allows 25 MB an app, then skips it | included in iCloud backup if the person uses it |

Don't use a cache folder: both systems may empty it. Turn off Android's automatic backup for the sealed database, because its
key stays in the old phone and the restored copy couldn't be opened.

## 9. The website

A browser can't own a lasting folder. Safari and Firefox don't let a site use a folder on the device; Safari removes a
site's stored data after 7 days of browser use without a visit; any browser may clear it when space is short. So with D4 the
website gets no chat history. [suggested] It says "Chat is in the phone app" and offers the staff pages that need no
messages: open groups, people, reports, settings.

This means chat can't start until members can install the phone app. `mobile/` has Android and iPhone folders but only
points today, and it isn't in a store.

## 10. Security, attack by attack

| Attack | Guard | Test that proves it |
|---|---|---|
| Someone outside a group asks for its messages or files by id | Every call checks `chat_people` now; tables have no rights | Outsider, visitor and approved non-member get nothing from every function and table |
| Removed member | The signal goes only to today's people; pull and download refuse at once | Remove during an open connection: no later signal, event or file |
| Added later asks for older numbers | `no > from_no` in every read | Ask with `after = 0`: nothing older |
| Stolen or shared phone | Local database sealed with a key in the phone's key store; app lock; "Log out everywhere"; no words in alerts | Copy the app's files to another phone: unreadable |
| Altered app: false sender, number, time, name, read mark | The server sets all of them and caps `read_no` | Send false values: ignored or refused |
| Altered app: the file isn't what it says | The receiver checks the print after opening | A swapped file is thrown away |
| Reading by guessing | UUIDs; the same answer for "doesn't exist" and "not yours" | The two answers are equal |
| Finding members by Earth Card ID (they run in order) | A helper adds by exact ID only, 10 tries an hour, logged | The 11th try is refused |
| Admin misuse | D3 holds in SQL, not only on screen; every report opened and file removed is logged; reports about staff go upwards | An admin outside a group gets nothing; an admin can't see a report about themselves |
| Admin resets a member's password and logs in as them | They get **no** old chats, since those are on the phone; the member's phone shows "A new phone was added"; chat stays shut until a new password is set | Log in on a second phone after a reset: empty, and the first phone is told |
| Posing as staff | A Staff mark from `_role_of()` only; name changes shown as a line in the chat and logged | A member named like an admin has no mark |
| Points scams | Fixed line in the club chat: the club never asks for a password, PIN or code. Chat can't move points | Text check |
| Spam | Own limit: 20 a minute, 300 an hour, 10 reports a day; the club can stop a person or pause chat | The 21st is refused, and points still work |
| Bad links | Plain text only, http and https only, the full address shown, "Open this site?" first, no previews | Script, HTML and `javascript:` stay text |
| False report | Fingerprints and gaps in `no` (F6) | Changed words show "can't be confirmed" |
| Database functions called directly | `revoke` from `public` and `anon`; fixed `search_path`; a test lists every chat function and its rights | The list in `run_security_tests.sh` fails on a new open one |
| Somebody else's public channel uses up the live quota | Realtime setting "Allow public access" **off** | Joining a public channel is refused |

**Weak points in today's code that chat would lean on** (found 25 December, not changed)

1. `_pt_rate_hit()` counts all actions in one counter. If chat used it, a busy chatter couldn't pay with points. Chat needs
   its own `chat_rate`. (The first version of this file told you to reuse it: don't.)
2. `sb.auth.signOut()` on the website logs the person out on **every** device; the phone app's default is only itself. Pass
   `scope: 'local'` for Log out, and add "Log out everywhere".
3. Members can change their own name at any time and it isn't logged (`log_member_change()` doesn't watch `name`).
4. An admin sees the temporary password after a reset, and no function checks `must_change_password`.
5. No security headers on GitHub Pages, and every project page of one GitHub account shares one address, so also the login
   kept in the browser. A domain of its own fixes both.
6. The phone app keeps the login with the library's default storage and doesn't turn off Android's backup. Move it to the
   phone's key store before chat.

Still open from the December security check: two-step login for admins. Chat makes it matter more.

**Say it honestly:** while a message waits, whoever runs the database can read it. Don't call chat "encrypted" or "private".

## 11. Speed

Measured on a throwaway local database with today's roles code, 2,000 members, 200 groups and 995,500 messages. Shown: 1 user,
and 20 at once. Supabase's free server is smaller than the test computer, so expect slower.

| Call | Median, 1 user | Slowest 5% with 20 at once |
|---|---|---|
| Send one message to a group of 50, signals included | 1.1 ms | 14 ms |
| Pull 100 messages when 2,000 wait | 3.3 ms | 33 ms |
| Pull with nothing new | 0.4 ms | 3 ms |
| Ack | 0.2 ms | 2 ms |

So the database isn't the slow part. **Distance is:** a published figure puts Singapore to Ireland at about 175 ms each time the
phone asks, before the mobile network. Rules that follow:

- Open a chat from the phone's own database, with **no** network trip.
- One trip per action: one pull for all chats, one push, acks in one bundle. Today's website needs 3 trips in a row before
  its first page (`getUser`, `profiles`, `my_permissions`); don't add chat to that line.
- After a lost connection: wait 1, 2, 4 up to 30 seconds, each with a random part, so all phones don't return at once.
- A signal while a pull is running sets "pull again"; never two pulls at the same time.
- Draw only the messages on the screen. Load 50, then more when scrolling.
- Indexes: `chat_waiting (chat_id, no)`, `chat_facts (id)`, `chat_people (person_id)`, `chat_got (chat_id, got_no)`.

| Target to test on a mid-range phone, 4G | Goal |
|---|---|
| Open a chat already on the phone | under 0.3 s |
| Own message appears | at once, under 0.1 s |
| "Sent" from Malaysia | under 0.5 s with Singapore, under 1 s with Ireland (estimates) |
| Another open phone shows it | under 1 s with Singapore, under 2 s with Ireland (estimates) |
| Back online, 100 waiting messages shown | under 2 s |

**Where speed and security pull apart**

| Question | Wins | Why |
|---|---|---|
| Put the words in the live signal, saving a trip | Security | They would stay 72 hours on the server, against D4 |
| Tell the sender "they already have it", saving an upload | Security | It shows what someone holds |
| Remember who may see a chat between calls | Security | A removed person must stop at once; the check costs about 1 ms |
| Keep chats on the phone after log out | Speed, sealed | They are the only copy |

## 12. Stages and what proves each

| Stage | Contains | Must pass |
|---|---|---|
| 1 Groups, words only, phone app | F1 to F14 without files | Section 6 rules one by one; section 10; 20 senders at once give 20 numbers in a row; the step runs twice safely; all existing tests pass |
| 2 Alerts, then My files | Alerts without words; section 8; full removal | One copy per print after 6 chats bring the same file; a removed file goes from an online phone; an offline one drops it at its next contact |
| 3 Club chat, one to one, edit, mentions, one pinned message | Club chat: the member is told that all staff receive it | A blocked person can't write; with the box unticked the database refuses |

Alerts need a Google Firebase account, and iPhones an Apple developer account. Stores ask chat apps for a way to report and to
block, and terms accepted before posting (Google); Apple also asks for a filter and a published contact.

Database tests run on a throwaway local Postgres like `supabase/tests/run_points_tests.sh`. Live signals, files and alerts need a
separate Supabase test project with made-up members.

## 13. What was simulated

Throwaway scripts, not in this repository. They test the rules, not an app.

**Passing on.** 10,000 random stories with 4 people and 5 phones: lost requests and answers, crashes, repeats, phones away up to 90
days, edits, deletes, removals, rejoining. With all rules on, all 10,000 ended right: no message lost without a warning, none
twice, no deleted words left, no file to an outsider, nothing left on the server. Rules switched off, one at a time:

| Rule off | Stories that went wrong |
|---|---|
| Only people in the chat may fetch | 61% |
| Ack after saving | 41% |
| Look in the folder just before downloading | 33%, two copies |
| Delete marks outlive the words | 31% |
| Check the print after downloading | 24% |

**One copy per person.** A made-up club: 200 members, 12 groups of 50, 600 files a month for a year, 80% photos of about 250 KB, 20%
documents (half of them under 0.8 MB), half of the sends repeating a file. These numbers are assumptions.

| | A copy at every send | Kept once on the server | On each phone (D4) |
|---|---|---|---|
| On the server after a year | 4.4 GB | 1.7 GB | about 0.16 GB waiting, not growing |
| On an average phone | 1.1 GB | small, but needs a connection | 0.7 GB |
| Downloads a month | 18 GB | depends on viewing | 11.5 GB |

The saving on the phone follows the repeats: 14% with few (mostly new photos), 36% with half, 55% when notices are sent on a lot.
For one poster sent to six groups it is 83%; for 20 new photos it is nothing.

**How long a file waits.** Of the people who still use the app but only fetch when they open it, 9.4% miss a file after 3 days, 4.3% after 7,
1.8% after 14, 0.5% after 30. Someone who stopped using the app holds every file to the limit. So: 14 days, plus "Ask again".
**No waiting copy at all**, both phones online at the same moment: 41% of files never arrive in 30 days, and 9% arrive on the first day.

**Cost.** The free plan's 5 GB of downloads a month covers about 260 files in groups of 50; Pro (US$25) has 250 GB, about 13,000.

## 14. If the owner keeps words on the server

Advice: files on phones, words on the server for 12 months.

| | Words on phones only (D4) | Words on the server, 12 months |
|---|---|---|
| Privacy | Better: the server holds words only while they wait | The club's server holds a year of chats |
| Cost | Nothing to speak of | About 313 bytes a message: a million is about 300 MB |
| Speed | Opens at once from the phone | The same in the app, which also keeps a copy; one trip on the website |
| Reliability | Lost phone or uninstalled app: history gone, for good, without a backup | Log in on any phone and it is there |
| Website, second phone | No history | Works |
| Reports | The reporter's phone must supply the words | The server has them |
| Work to build | More: sealed database, waiting box, phones list, backup | Less |

What changes if they choose it: `chat_messages` keeps the words; the phone still keeps its copy. Catching up then needs these rules,
which failed or passed in 100,000 random stories (the first version of this file ended right in only 55% of them):

- `chat_sync(chat, stay, after)` returns `start_no`, the first message this person may see. The phone drops everything before it.
  Rows deleted by age carry no change, so without this they stay on phones for ever.
- It answers `reset` when `after` is empty, the `stay` differs, `after` is ahead of the server (a restored backup), or more
  than 300 changes are waiting. The phone then drops its copy of that chat and starts from the latest 50.
- Ignore a change to a message older than the part that is loaded, or a hole appears.
- `chat_older` returns its own change number; after adding that page, catch up again from there. Use a page only if it was asked
  from the present oldest message.

## 15. Still open (ask the owner)

1. Words on the server for 12 months, or on phones only (section 14).
2. Phone app first (D8). It needs a way to install the app, on Android and on iPhone.
3. The suggested points D9 to D12, "Erase from this phone", and the file limits.
4. Backup of chats and files to the person's own Google Drive or iCloud. Not designed.
5. End-to-end encryption. Not designed. It would hide waiting messages from whoever runs the server, but makes a lost
   phone and a second phone harder.
6. In the club chat every staff phone keeps the member's messages, also after that person stops being staff. Decide before stage 3.
7. Which Supabase project chat goes live on, and in which region. A project's region can't be changed. Move **before** chat starts.
8. For the client's adviser, not settled here: Singapore's PDPA (section 25) and Malaysia's PDPA 2010 (section 10) both say
   personal data isn't kept longer than its purpose needs. With D4 the club's server holds little, which helps. "Never
   delete" on **staff** phones, and what to do with illegal content, still need advice.

**Moving to another Supabase project later:** pause chat, let the waiting box empty, then move. Accounts keep their ids. Realtime
settings, Edge Functions, keys and storage files don't come along. "Restore to a new project" keeps the same region, and starts
scheduled jobs at once, so the old and new project would both run them. A phone app has the project's address built in, so plan
an "Update the app" message.

## 16. Reuse these (they exist today)

| Need | File |
|---|---|
| Roles and `has_perm()` | `supabase/migrations/014_roles_permissions.sql`, `015_elements_as_tier.sql` |
| The pattern of one-time keys and row locks (not the rate counter) | `supabase/migrations/009_points_transfers.sql` |
| Plain names without invisible characters | `profiles_name_plain` in `011_security_hardening.sql`; use the same check on group names |
| Links in plain text | `linkParts()` in `src/domain/news.ts` |
| Phone app: calls behind one interface with a fake for tests | `mobile/lib/src/points_api.dart`, `mobile/test/fake_api.dart` |
| Local database tests | `supabase/tests/` (`supabase_stub.sql` needs a stand-in for `realtime.send`) |

Members can read only their own row in `profiles`, so other people's names must come from the chat functions: name, element, Earth
Card ID and the Staff mark. Never a phone number or email.

## 17. How to work on this

- Work on the chat's own branch. Never merge to `main` without the owner's yes: a push to `main` publishes the site.
- Put `[skip ci]` in commit messages on the branch.
- Plan and check first. If something here looks wrong, say so before building it.
- When something is built, change its status here in the same pull request.

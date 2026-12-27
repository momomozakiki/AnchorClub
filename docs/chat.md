# Chat: the plan (for agents)

**Status: being built,** on the owner's word of 26 December 2026. Third version, 25 December 2026, written new from the owner's decisions. What exists is said in
the stage's own page: [chat-server.md](chat-server.md) (stage 12), [chat-phone.md](chat-phone.md) (stage 13), [chat-screens.md](chat-screens.md) (stage 14), [chat-care.md](chat-care.md) (stage 15), [chat-alerts.md](chat-alerts.md) (stage 16). Everything else here is the plan. **The order of building is in [roadmap.md](roadmap.md)**, not here.

**[decided]** the owner said it. **[suggested]** not answered yet: ask before building on it. The look, the layout and
where Chat sits in the menu are decided too (D14): follow [design/chat/mockup.html](design/chat/mockup.html). If the mockup and a rule here disagree,
the rule wins. The mockup still shows registered names; D15 was changed after it.

This file is all you need to build. The folder [chat/](chat/README.md) has the rest, one file per question: why something was decided,
what was tested and how to run it again, weak points in today's code, the backup for later, other chat apps, sources.

## 1. The idea in five lines

1. Group chat for approved members. Admins open the groups.
2. **Each phone is the home of its own messages, images, documents and voice messages.** The server only passes them on.
3. On the phone, SQLite holds the messages and the details; the full file is in the app's own folder.
4. One copy of a file per phone. Every chat points to it. A person's delete removes the pointer, never the file.
5. An admin can fully remove a file from every phone.

## 2. Decisions

| # | Decision | State |
|---|---|---|
| D1 | Admins open groups; members don't. Members write to each other one to one since step 033 ([chat-menu.md](chat-menu.md)); it began without | [decided] |
| D2 | Admins read only chats they are in, plus reported messages | [decided] |
| D3 | No message, image or document is kept on the server. Each phone keeps them in the app's own folder ("Same for chat") | [decided] |
| D4 | One copy of a file, however many chats use it; sending on refers to it | [decided] |
| D5 | A person's delete removes only the pointer. Files are never deleted automatically | [decided] |
| D6 | An admin can fully remove any image or document, harmful or not. Voice messages follow the same rule | [decided] |
| D7 | Voice messages, **2 minutes at most**. At 2 minutes recording stops, keeps what was said, and waits for Send or Cancel | [decided] |
| D8 | **A lost phone means lost chats** in the first version. A backup to the member's own Google Drive is for later (section 13) | [decided] |
| D9 | Voice and video calls stay out | [decided] |
| D10 | Phone app first. A website can't keep a lasting folder (section 9) | [decided] |
| D11 | Waiting on the server: words 30 days at most, files 14 days, then dropped | [decided] |
| D12 | The server keeps facts without words for 12 months: message id, sender, time, fingerprints | [decided] |
| D13 | A report puts a copy of the reported message on the server until it is handled (F6). The one exception to D3 | [decided] |
| D14 | The design is the clickable mockup. Bottom bar: **Chat**, Scan, Home, Offers, Me. Chat takes the place of Top up, and **Top up becomes a Home tile** in place of Offers. Change both in the same release, because the bar is a member's only way to Top up today | [decided] |
| D15 | Chat shows the **display name** (step 016), or the registered name if there is none. **A tap on a person shows the registered name too**, with the Earth Card ID and the Staff mark. Points screens keep the registered name | [decided] |

## 3. Words used here

- **Event**: anything passed on: a message, an edit, a delete, a system line. **no**: its number in its chat: 1, 2, 3.
- **Waiting box**: events and sealed files that some phone hasn't fetched yet.
- **Print**: a file's SHA-256 fingerprint. Same bytes, same print. **Pointer**: a `file_links` row.
- **Owner**, **helper**: who runs a group, and a member the owner picked to help. No flow or screen uses the helper yet: leave it out of the first
  version [suggested]. **Staff**: from `_role_of()`.
- **Club chat**: one member and the staff. Built after groups, see [roadmap.md](roadmap.md).

## 4. Permissions: 5 new, new group `chat`

`chat.use` belongs to a feature `chat`, so chat gets its own [on/off switch](feature-switches.md#adding-a-switch-for-a-new-feature).

| Key | What it allows | Super Admin | Admin | Member |
|---|---|---|---|---|
| `chat.use` | Use chat, files and voice included | on | on | on |
| `chat.open_groups` | Open groups and choose who is in them | on | on | off |
| `chat.direct` | Message a member one to one | on | on | off |
| `chat.members` (step 033) | See the members in chat, and write to one of them | on | on | on |
| `chat.moderate` | Reports, removing messages and files, stopping someone | on | on | off, locked |
| `chat.settings` | Chat settings, and pause all chat | on | off | off, locked |

The Developer has all. Traps, checked in the code on 25 December: `permission_keys.grp` has a CHECK listing five groups;
`role_permissions` needs a row per new key and role; `_perm_lock()` and `_perm_lock_reason()` lock every member cell except
`points.send`; `src/domain/permissions.ts` mirrors all of it and `tests/permissions.test.ts` compares; `Perms` in
`mobile/lib/src/points_api.dart` has a fallback list.

## 5. Data on the phone

```
<app's own storage>/chat/<account id>/
  chat.db            messages, pointers, file details (encrypted build of SQLite)
  files/<print>.<ext>  one copy of each image, document and voice message
  voice/<message id>.aac recordings not sent yet
  tmp/               half downloads; the only folder the app may empty by itself
  copy.db, journal   safety copy of chat.db, and the events since that copy (both encrypted)
```

`<ext>` comes from a fixed list by type, never from the sender: iPhones choose the player by the file's ending.
Not the cache folder: both systems may empty it.

```sql
create table meta(k text primary key, v any) without rowid;             -- phone id, removed_after, last safety copy
create table chats(id text primary key, name text, stay text, state text not null,
  after_no integer not null default 0, gone_after integer not null default 0, read_no integer not null default 0);
create table people(id text primary key, name text, registered_name text, element text, card_id text, staff integer not null default 0) without rowid;
create table messages(id text primary key, chat_id text not null references chats(id), no integer, sender text not null,
  kind text not null check(kind in('text','file','voice','system')), body text, reply_to text, at integer not null,
  state text not null check(state in('waiting','sent','got','refused')), why text, salt blob,
  gone_at integer, file_gone integer not null default 0, played_at integer, unique(chat_id, no)) without rowid;
create table files(print text primary key, size integer not null, type text, seconds integer, w integer, h integer,
  state text not null check(state in('here','waiting','missing','erasing','removing','removed')),
  never_again integer not null default 0, saved_at integer, preview blob) without rowid;
create table file_links(message_id text primary key references messages(id) on delete cascade,
  print text not null references files(print), name text) without rowid;                -- the pointer
create index file_links_print on file_links(print);
create table source_prints(source text primary key, print text not null) without rowid; -- original photo -> version sent
create table voice_drafts(id text primary key, chat_id text not null, reply_to text,
  state text not null check(state in('recording','ready','cancelled'))) without rowid;
create table outbox(id text primary key references messages(id), created_at integer not null,
  tries integer not null default 0, next_try integer) without rowid;
create table to_ack(chat_id text, no integer, primary key(chat_id, no)) without rowid;  -- "here" or "not needed", not told yet
```

`files.print` is the primary key: that is what makes a second copy impossible. A preview is under about 10 KB [suggested].

**Settings at every open:** `journal_mode=WAL`, **`synchronous=FULL`**, `foreign_keys=ON`, `secure_delete=ON`. Full matters here: with
NORMAL a saved message can vanish after a power cut, and the server has already dropped it. Never copy `chat.db` with a file
copy; use `VACUUM INTO`. Only the app itself writes, one pull at a time; an alert handler shows "New message" and never opens the database.
On iPhone keep the folder's protection at "until first unlock", or a pull with the screen locked can't write.

### The order of saving (tested with a kill at every step)

- **P1 File, then journal, then database.** Write to `tmp/`, check the print, sync, rename into `files/`. Write one line in `journal`: a page that
  came in, or my own Send or Delete. Then the database.
- **P2 One transaction per act.** Send: file record, message, pointer and outbox line together, and the unsent recording's row goes. Receive: a
  page's removals, messages, delete marks and `after_no` together.
- **P3 Tell the server only after the transaction is saved.** When a file becomes `here`, in any way, tell it for **every** message on this
  phone that points to it. When I delete a message whose file hasn't come yet, tell it "not needed".
- **P4 A file waiting to be sent can't be erased.** If the club removed it, the message is refused: "Removed by the club".
- **P5 Erase and remove in three steps:** mark `erasing` or `removing`, delete the file, mark `missing` or `removed`.
- **P6 Removals are numbered and come first.** Apply each number once, before the messages of the same page. A file shared again after a
  removal that allowed it then stays.
- **P7 To fetch a file, try every message that brought it,** newest first. One waiting copy may be gone while another is there.
- **P8 A deleted message keeps its row** (id, `gone_at`), so an event that comes twice can't bring it back.

### Check at start, in this order

1. Play my own Send and Delete lines in the journal that the database doesn't have. The person pressed the button, so it counts.
2. Empty `tmp/`. Finish `erasing`, `removing` and cancelled recordings.
3. Record says `here`, no file: `missing`, offer "Ask again". Wrong size: set the file aside as damaged, don't delete it.
4. Whole file without a record: check its print and give it one, so it shows in My files. A print marked `removed` is never taken back.
5. Unsent recordings: section 8.

### When something goes wrong

| Case | What happens |
|---|---|
| Phone nearly full | Under 200 MB free: stop downloading files, words still arrive. Say "Phone is full" and open My files |
| Database can't write | Nothing is told to the server, so nothing is lost. Show the chats, say why, try again later |
| Database damaged (`quick_check` after a bad close, or an error) | Put back `copy.db`, play the whole `journal` in order, then the check at start |
| Safety copy | At most once a day, when the app opens: `VACUUM INTO` a new file, rename, then empty the journal. No space: keep the old copy and the journal |
| New database version | Copy first. One step per version, each in one transaction together with `PRAGMA user_version`. Never drop and make again. An older app refuses to open a newer database. Test from every old version |

## 6. Data on the server

**Built in step 023:** [chat-server.md](chat-server.md), with what was changed and why. `chat_files_waiting` and `chat_removed_files` come with stage 18, `chat_reports`
and `chat_stops` with stage 15.

| Table | Holds | Gone when |
|---|---|---|
| `chats`, `chat_people` | group, owner, who may write, `last_no`; who is in, `stay` (new at each join), `from_no`, `read_no` | 30 days after closing |
| `chat_phones`, `chat_got` | each installed app and its alert address; per phone and chat, everything up to `got_no` is saved | log out, or 90 days unseen |
| `chat_waiting` | the event itself, with words, file details and the key of its sealed file | every phone has it, or 30 days |
| `chat_files_waiting` | sealed file's path, size, kind, and which phones still need it | every phone has it, or 14 days |
| `chat_facts` | id, chat, no, sender, time, kind, fingerprint of the words, print, `gone_no`. **No words** | 12 months; delete marks stay as long as the chat |
| `chat_removed_files` | number, print, never again or not, reason, who | kept |
| `chat_reports` | F6 | F6 |
| `chat_stops`, `chat_settings`, `chat_log`, `chat_rate` | who is stopped, settings, who did what, sending speed | log: 12 months |

Row level security on and **no** rights for `anon` or `authenticated`. Every change goes through a `security definer` function with
`set search_path = ''` and `revoke ... from public, anon`. Answers use the points shape `{ok, error, message, ...}`.
A waiting file is refused at once when its row goes; the stored object is deleted by a scheduled Edge Function through the Storage API,
because deleting it with SQL leaves the file behind. An upload that no message uses goes after a day.

## 7. Passing on

`chat_push(chat, id, kind, ...)`, `chat_pull(phone, my numbers)` for all chats in one call, `chat_ack(phone, [chat, no])`,
`chat_file_ack` (here, or not needed), `chat_file_ask(message id)` (section 9).

```
sender:   waiting -> sent -> received by all -> seen     or  "Not sent" + the reason, words kept, no automatic retry
receiver: signal -> pull -> save -> ack -> the server drops it when the last phone has acked
```

- **R1 The same id is saved once.** The phone makes the UUID. Check it before anything else; a repeat gets the first answer.
- **R2 Ids are remembered after the words are gone** (`chat_facts`), or a late repeat becomes a new message.
- **R3 The server gives the numbers,** with the chat row locked. Phone clocks are never used.
- **R4 Delete marks outlive the words.** Each phone pulls every mark newer than its `gone_after`, also after months away or after leaving.
- **R5 A delete also empties the waiting box:** words, edits and waiting file, by message number. A full removal does it for every
  message with that print, so a phone that comes later isn't told to fetch it.
- **R6 A gap is shown:** "Some messages are missing: you were away more than 30 days". The limit counts from each message.
  A phone unseen for 90 days starts again from its own numbers, never from zero.
- **R7 Only people in the chat now, and only `no > from_no`.** Joining again gives a new `stay`; old answers are thrown away.
- **R8 Look in the folder just before downloading.** Two chats can bring the same file at once.
- **R9 Check the print after opening a download.** Wrong or "never again": throw it away.
- **R10 A reply carries only the id** it answers. The phone shows its own copy, or "Earlier message".
- **R11 Unread is counted on the phone.** `read_no` only goes up and is capped at `last_no`. Received and seen load when asked for, never live.
- **R12 A message waiting to go out for more than 24 hours** asks before it is sent.

**Live signal:** one private channel per person, `inbox:<id>`, only `{chat, no}`, only to people in the chat now who were here in the last 3
minutes. Never words: Supabase stores these broadcasts for up to 72 hours. A lost signal does no harm; the next pull catches up.

## 8. Voice messages

A voice message is a file, so D3 to D6, P1 to P8 and F5 to F7 hold for it unchanged. What is special:

- **Format:** AAC-LC, one channel, 24 kHz, about 32 kbps, plain `.aac` (ADTS). One minute is about 250 KB, 2 minutes about 500 KB. Android and
  iPhone both record and play it. Not `.m4a` while recording: a cut-off `.m4a` doesn't open at all, a cut-off `.aac` plays to its last whole
  frame. Not Opus: iPhones save it in a container other phones may not play.
- **Flutter** [suggested; ask before adding packages]: `record` gives the sound as a stream, which the app writes itself; `just_audio` plays.
- **Microphone:** ask at the first tap on the microphone, never at start. Refused: say so once, with a button to the phone's settings. All
  the rest of chat keeps working, and listening needs no permission.
- **Recording:** write the draft's row first, then the sound. Stop any playing sound. Keep the screen on. Show the time and the level.
  Under 1 second: nothing is made, show "Tap and speak". Only silence: say "No sound was recorded".
- **At 2 minutes** (counted in frames, not by a clock): stop, keep it, wait for Send or Cancel. A warning at the last 10 seconds.
- **A call, another app taking the microphone, the screen locked, the app left or no space:** stop and keep it as unsent. **Never go on in the same
  recording:** iPhones can lose what was said before the call, and Android gives silence to an app that isn't on the screen.
- **One id for life:** the recording gets its message id when it starts. So a crash during Send can't send it twice, and "already sent" means a
  message with that id exists, nothing else.
- **After a crash:** cut it to its last whole frame and offer it in its chat: play, Send or Cancel. Never sent by itself unless Send was pressed.
  A recording whose chat isn't known any more (rebuilt database) is offered in My files. One unsent recording per chat; recording again asks first.
- **Send:** cut to whole frames, work out print and length, **copy** it into `files/` (P1, P2), and remove the recording only after the database has
  the message. Moving it instead lost it in 13% of the test runs. **Cancel** marks it, removes it, then its row. That isn't against D5: it was
  never a chat file.
- **Playing:** from the folder, so no connection is needed. Speaker, or the earpiece when held to the ear, with the screen dark. One sound at a time; a
  call pauses it; it remembers the place; 1x, 1.5x, 2x. Leaving the app pauses it at first: playing on in the background is later.
- **Played mark:** a dot until I have played it, on **my phone only**. The sender sees "seen", as for any message, not "played".
- **Downloads by itself,** also on mobile data. Limits [suggested]: 60 a day per person, 1 MB on the server.
- **What the server can check:** kind, size and stated length. The receiving phone counts the frames and shows the real length.
- **A reported voice message has no words to read.** An admin has to listen to it in the report. Before closing, the admin writes one line in
  their own words on what was heard. It plays only inside the report and isn't kept in the admin's folder. No automatic writing-out of
  speech: that would send the voice to another company.

## 9. My files, and the website

**Send a photo or document:** pick, then use the copy that is `here` if `source_prints` or the folder knows it; else make the version to
send (photo: longest side 1,600 px, location removed) and save it. A photo already small and without location is left as it is, or its
print would change. Then seal with a fresh key, upload, push. The original in the phone's gallery is never touched.

**Send on:** a new message with the same print, and no new copy on any phone that has it. The app always uploads and never learns whether the
receiver had it already, because that would tell people what others hold. If the file isn't `here`: "Ask again first".

**Different bytes are different files:** a screenshot, an edited document, or the same photo shrunk on two phones. Show dates beside equal names.

**My files** lists every file with where it is used, or "not in any chat". [suggested] "Erase from this phone", for a full phone: the
person's own choice, it says which chats will show "File not on this phone".

**Ask again:** the next pull tells the sender's app, which uploads it once more for this person only. It works while both are in the chat, the
sender still has the file, and the message is under 12 months old and not deleted.

**Limits** [suggested]: photo 1 MB, document 10 MB, 30 a day. JPEG, PNG, WebP, PDF, Word, Excel, PowerPoint, text. No programs, web
pages, SVG, archives or macros. Documents over 2 MB wait for Wi-Fi or a tap.

**Website:** Safari removes a site's stored data after 7 days without a visit, and Safari and Firefox give a site no folder. So under D3 it
says "Chat is in the phone app" and has only the staff pages: groups, people, reports, settings.

## 10. Flows

**F1 Open a group.** `chat.open_groups` -> name, a colour (a picture comes with photos), who may write, people by hand or by element. Adding by element is once, skips anyone who
left that group, and stops at 50 people. All in one transaction.

**F2 Join.** Sees from now on; the server has nothing older.

**F3 Send.** Check in this order: known id; approved, password changed; `chat.use`; in the chat, chat open, not paused, not stopped; who may
write; length 1 to 2,000; kind, size and "never again" list; speed. Then number, box, signal.

**F4 Receive.** Sections 5 and 7. My second phone receives my own messages the same way.

**F5 Delete.** *For me:* the message and its pointer go from my chat; one not sent yet is cancelled. *For everyone* (own messages, up to 12
months; staff with `chat.moderate` for messages they can see or that were reported): words and pointer go from that chat on every phone at
its next contact. **The file stays with everyone who has it.** Say so before the sender confirms. The phone keeps the message and its
pointer hidden for 7 days so it can still be reported, then wipes them; the next safety copy forgets them too.

**F6 Report.** The reporter's phone sends the message, up to 5 before and after it, their `salt`s, and the reported file or voice message.
Words are compared with the fingerprint, files with the print: "matches what was sent" or "can't be confirmed". The file goes from the server when
the report is closed, the words 90 days after that. A report open for 14 days goes up to a Super Admin.
The reported person isn't told who. Staff see "a member reported this"; only a Super Admin can open the name, and that is logged. A report always shows the registered name of the person
reported, beside the display name.
A report about an admin goes only to Super Admins, about a Super Admin only to the Developer: check the role now **and** then, on every look.

**F7 Full removal by an admin (D6).** Files the admin can see, or reported ones. Give a reason, choose "may be shared again" or "never again".
Waiting copies are refused at once; every phone removes the file at its next contact and shows "Removed by the club". Logged. **It can't
reach** a phone that stays offline or logged out, a changed app, a copy saved outside the app, or the same thing with one byte changed.

**F8 Leave or removed.** Nothing more arrives, and removals and delete marks still do. What the phone has stays. Messages waiting to go out are
refused with the reason. "Undo" within 24 hours keeps the same `from_no`, and their phones count in the waiting box until then.

**F9 Owner leaves or loses the role.** Hand over first; else another admin in the group, else a Super Admin. A system line says so.

**F10 Not approved any more.** Nothing in or out, at once, except removals and delete marks. For 7 days their place and waiting messages are
kept, so one wrong tap costs nothing.

**F11 Account closed.** Membership, phones and waiting events go; others see "Former member" and keep what they received. On a request for
erasure a Super Admin sends one "remove everything from this person" event.

**F12 Close a group, pause all chat.** Nobody writes; pulls still work. A closed group can be opened again for 30 days.

**F13 Log out.** This may be the only copy, so ask: "Keep chats on this phone, locked" (default) or "Remove them". Kept chats open only for
the same account. Unsent recordings are kept too.

**F14 New, lost or second phone.** A new phone starts empty and my other phone shows "A new phone was added". At most 2 phones. **A lost phone, or the
app removed, means lost chats** (D8). An app isn't told before it is removed, so warn earlier, in these places:

- the first time chat opens, with one button "I understand", and always in chat settings: "Your chats are kept only on this phone. If you lose it,
  change it or remove the app, they are gone, and the club can't bring them back."
- at sign-in on a second phone: "Your old chats stay on your other phone. Save what you need before you stop using it."
- at log out with "Remove them" (F13). "Save to phone" on a photo or document keeps a copy outside the app.

## 11. Security and speed

**Guards that must have a test**

| Attack | Guard |
|---|---|
| Outsider asks by id, or guesses | R7 in every function; UUIDs; the same answer for "doesn't exist" and "not yours" |
| Removed member with an open connection | Signal goes to today's people only; pull and download refuse at once |
| Altered app: false sender, number, time, role, length, file | The server sets them; the receiver checks the print and counts the sound's frames |
| Stolen or copied phone data | Database key in the phone's key store, app lock, no words in alerts, "Log out everywhere". Files rely on the phone's own lock |
| Admin resets a password and logs in as the member | A new phone gets no old chats; the member's phone is told; chat is shut until a new password is set |
| Admin misuse | D2 holds in SQL, not only on screen; reports opened, voices played in them and files removed are logged |
| Posing as staff, points scams | Staff mark only from `_role_of()`; registered name one tap away (D15); every display name change logged; a fixed line: the club never asks for a password or PIN |
| Spam | `chat_rate`: 20 a minute, 300 an hour, 10 reports a day; stop a person; pause all |
| Bad links and files | Plain text, http and https only, full address shown, no previews; section 9 types |
| Functions called directly, public live channels | `revoke` and a test that lists every chat function; Realtime "Allow public access" off |

**Fix first, weak points in today's code** (found 25 December, not changed; details in [chat/weak-points.md](chat/weak-points.md)): `_pt_rate_hit()` is one
counter for all actions, so chat would block points; the website's `sb.auth.signOut()` logs out every device; no name change is logged, and since 016 members
can change their display name at any time; no database function checks `must_change_password`, and the phone app never asks for a new password;
GitHub Pages has no security headers and a shared address; the phone app keeps its login in default storage with Android backup on.

**Say it honestly:** while a message waits, whoever runs the database can read it. Don't call chat "encrypted" or "private".

**Speed.** The database takes 1 to 2 ms; the distance to Ireland costs about 175 ms a trip. So: open chats from the phone with no trip; one pull for
all chats, one push, acks in one bundle; after a lost connection wait 1, 2, 4 up to 30 seconds plus a random part; never two pulls at once; draw only what is
on the screen; load 50 at a time. Goals on a mid-range phone: open a chat under 0.3 s, own message at once, "sent" under 1 s, 100
waiting messages under 2 s, a voice message starts playing under 0.3 s.

## 12. What must pass, and what to reuse

**The order, and which flow is built when, is only in [roadmap.md](roadmap.md#chat-flows-and-rules-by-stage).**

| Part | Contains | Must pass |
|---|---|---|
| Groups and words, phone app | Sections 5 to 7 without files; the words part of F1 to F14 | Every P and R rule for words by its own test, with a kill at every step on a real phone; upgrade from version 1; section 11 |
| Alerts | "New message", never words | A closed app shows it. A tap opens the chat |
| Files, then voice messages | Sections 8 and 9, F7, the file part of the other flows | Every P and R rule for files by its own test. Six chats bring one file: one copy. A call at every second of a recording. A recording made on Android plays on iPhone and the other way round, also from the middle |
| Club chat, one to one, edit, mentions, pinned message | The member is told that all staff receive the club chat | A box unticked in Permissions is refused by the database |
| Every new version | A kind of message that an older app doesn't know | The older app keeps it and says "Update the app to see this" [suggested]. An upgrade from every released version keeps all chats |

Alerts need a Google Firebase account and, for iPhone, an Apple developer account. Stores ask for report and block, terms before posting, a
published contact, and a statement on recorded sound. **Still to be written: a flow for one member blocking another, and one for the terms.** Database tests run on a throwaway local Postgres; live signals and files need a
separate Supabase test project with made-up members. Keep both phones' automatic backups off for the app's `chat/` folder: its key
stays in the old phone, so the copy couldn't be opened.

| Need | Exists today in |
|---|---|
| Roles, `has_perm()` | `supabase/migrations/014_roles_permissions.sql`, `015_elements_as_tier.sql` |
| One-time keys, row locks (not the rate counter) | `009_points_transfers.sql` |
| Plain names | `profiles_name_plain` in `011_security_hardening.sql` |
| Links in plain text | `linkParts()` in `src/domain/news.ts` |
| Phone calls to the server with a fake for tests | `mobile/lib/src/points_api.dart`, `mobile/test/fake_api.dart` |
| Local database tests | `supabase/tests/` |

Members can read only their own `profiles` row, so names come from the chat functions: display name, registered name, element, Earth Card ID, Staff mark. Never a
phone number or email.

## 13. For later, and still open

**Later: a backup to the member's own Google Drive** [decided as a future plan, not designed]. The first version builds none of it, but keeps these
true, so that it can be added without a rebuild. The reasons are in [chat/backup-later.md](chat/backup-later.md).

- `copy.db` and `files/` together are the whole chat. Keep no chat data in the app's settings or anywhere else.
- A file's name is its print and never changes, so a backup can send only what is new.
- The phone's own key never leaves the phone, and no id, print or file name is made from it. A backup gets its own key.
- The phone's id is a random number kept in `chat.db`, not taken from the device, so a new phone can take a lost phone's place.
- A phone always asks from its own numbers (`after_no`, `gone_after`, `removed_after`), so an older copy catches up by itself.
- The database carries its version, and every upgrade step works on an old copy.

**Ask the owner:**

1. When the backup's turn comes: iPhone members, Google Drive too or iCloud? The owner named only Google Drive.
2. Everything marked [suggested], when its turn comes.
3. How members install the app on iPhone. Android is decided: an APK file first, then [Google Play](google-play/README.md).
4. End-to-end encryption: not designed. It hides waiting messages from whoever runs the server and makes a second phone harder.
5. Before the club chat: every staff phone keeps the club chats, also after that person stops being staff. (Built the safer way: they go. A setting changes it: [chat-direct.md](chat-direct.md).)
6. For the client's adviser: "never delete" on staff phones, recorded voices, and illegal content, under Singapore's and Malaysia's privacy laws.

## 14. How to work on this

The plan was merged into `feat/app-redesign` on 25 December 2026. Work on a branch, never merge to `main` without the owner's yes, `[skip ci]` in commit messages. Plan and check first; if a rule
here looks wrong, say so before building it. After changing a rule, run `python docs/chat/trials/run_all.py`. When something is built, change its
status here in the same pull request.

Before a merge: Tailwind reads every text file in the repository for class names, so words in `docs/` can add a few unused style rules to the
site. `@source not "../docs";` in `src/index.css` stops that.

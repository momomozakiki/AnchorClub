# Chat: concept, logic and flow (for agents)

**Status: planned, not built.** As of 25 December 2026 nothing in this file exists in the code or the database.
No table, function, page or package named here is real yet unless it is listed under "Reuse these".
The owner approved the five decisions below. Building waits for the owner's yes, stage by stage.

Read this file first, then `docs/roles-permissions.md` (roles and `has_perm`) and `docs/points-transfers.md` (the
one-time-key and locking pattern that chat copies). The owner's private plan and clickable design:
[plan](https://claude.ai/artifact/K88g1QkEVQ5sDeSAH4mH7k), [design](https://claude.ai/artifact/7KLUvPDY2AKmiAg8FpdeDH).
If they disagree with this file, ask the owner.

## 1. Concept

Group chat inside AnchorClub, like WhatsApp or Telegram, for approved members only. Admins open the groups. The website
comes first, the Flutter app in `mobile/` later. The database decides everything; a browser or phone only holds a copy.
A live signal says "something changed"; the client then asks the database what changed.

## 2. Decisions (the owner's, 25 Dec 2026)

| # | Decision | Reason |
|---|---|---|
| D1 | Admins open groups; members don't | Someone answers for each group |
| D2 | Members can't message each other one to one at first | Spam and points scams; sign-up doesn't ask age |
| D3 | Admins read only chats they are in, plus reported messages | Trust, and a simple privacy notice |
| D4 | Messages are kept 12 months, then deleted by a daily job | Less data to hold |
| D5 | Website first, then the phone app | No install needed |

D1 and D2 are permissions, so the owner can change them on the Permissions page without new code.

## 3. Words used here

- **Chat**: one conversation. `kind` is `group`, `club` or `direct`.
- **Club chat** ("Chat with the club"): one per member, shared by every admin holding `chat.direct`.
- **Owner**: who runs a group. **Helper**: a member the owner picked to help.
- **Staff**: Developer, Super Admin or Admin, from `_role_of()`.
- **seq**: a message's place in its chat. **change_no**: the chat's change counter, used for catching up.

## 4. Permissions (5 new, 28 become 33, new group `chat`)

| Key | Label | Super Admin | Admin | Member | Member cell |
|---|---|---|---|---|---|
| `chat.use` | Use chat | on | on | on | free |
| `chat.open_groups` | Open groups and choose who is in them | on | on | off | free |
| `chat.direct` | Message a member one to one | on | on | off | free |
| `chat.moderate` | Handle reports, remove messages, stop someone chatting | on | on | off | locked off |
| `chat.settings` | Chat settings, and pause all chat | on | off | off | locked off |

The Developer always has all of them. Traps when adding them:

- `permission_keys.grp` has a CHECK listing the groups: add `chat`.
- `_perm_lock()` locks every member cell except `points.send`, and `_perm_lock_reason()` explains it. Both must let the
  three free member cells through.
- `src/domain/permissions.ts` mirrors the list, locks and groups, and `tests/permissions.test.ts` compares it with the SQL.
- `mobile/lib/src/points_api.dart` has a fallback list in `Perms`.

Unticking `chat.open_groups` for a role, or losing the role, also stops running groups already opened: see F9.

## 5. Data model (next database step; 015 is the latest today)

| Table | Main columns | Notes |
|---|---|---|
| `chats` | `id`, `kind`, `name`, `picture`, `owner_id`, `member_id` (club), `write_rule` (`all`, `staff`), `last_seq`, `change_no`, `closed_at` | Locked for update while a message is added, so numbers have no races |
| `chat_people` | `chat_id`, `person_id`, `helper`, `from_seq`, `read_seq`, `muted`, `joined_at`; key (`chat_id`, `person_id`) | A person sees only `seq > from_seq`. Rejoining sets a new `from_seq`. Not used for staff in club chats |
| `chat_messages` | `id` (UUID made by the client), `chat_id`, `seq`, `change_no`, `sender_id`, `body`, `reply_to`, `photo_id`, `created_at`, `edited_at`, `removed` (`sender`, `admin`) | Unique (`chat_id`, `seq`). `sender_id` is `on delete set null`, shown as "Former member" |
| `chat_reports` | `id`, `chat_id`, `message_id`, `reported_id`, `reporter_id`, `reason`, `copy` (jsonb), `closed_at`, `outcome` | `copy` holds the message and up to 5 before and after, taken when reported |
| `chat_stops` | `person_id`, `until` (null: until lifted), `by_id`, `reason` | Stops writing, not reading. Does not cover the club chat |
| `chat_blocks`, `chat_requests` | who, whom | Stage 3, for `direct` |
| `chat_devices` | `person_id`, push address, kind | Stage 2. Deleted at log out |
| `chat_settings` | one row: months kept, group limit (50), photos on, paused | Changed only with `chat.settings` |
| `chat_log` | who did what, when | Opened, closed, added, removed, handed over, report looked at, stopped |

Tables have row level security on and no write rights for `authenticated`. Every change goes through `security definer`
functions that check `has_perm()`, as points do:

`chat_list()`, `chat_sync(chat, after_change)`, `chat_older(chat, before_seq)`, `chat_send(chat, id, body, reply_to, photo)`,
`chat_edit`, `chat_delete`, `chat_mark_read(chat, seq)`, `chat_seen_by(message)`, `chat_open_group`, `chat_add_people`,
`chat_remove_person`, `chat_set_helper`, `chat_hand_over`, `chat_leave`, `chat_close`, `chat_report`, `chat_reports_list`,
`chat_report_close`, `chat_stop`, `chat_lift_stop`, `chat_set_settings`.

Answers use the points shape: `{ok, error, message, ...}`. The client shows `message` as it is.

## 6. Keeping state right

**Message states on the sender's screen**

```
typed -> waiting (clock) -> sent (one tick) -> seen (two ticks)
              |  no answer: try again by itself, same id, longer gaps
              |  refused: "Not sent" + the reason, words kept, no automatic retry
              +-> after several tries: "Not sent, try again"
```

- **No duplicates:** the client makes the UUID once. `chat_send` with an id it already has from the same sender returns
  the saved message; from another sender it is refused.
- **Order:** by `seq`, never by a phone's clock. Waiting messages show last.
- **Catching up:** adding, editing and removing each raise the chat's `change_no` and stamp it on the message. The client
  keeps the last one per chat and calls `chat_sync(chat, last)`, 100 at a time, until it has everything.
- **When to catch up:** page open, tab visible again, back online, live channel joined again, and on each live signal.
  While the live channel is down, call `chat_list()` once a minute.
- **Live signal:** a trigger sends `{chat, change_no}` to a private Realtime channel per chat. Never put words or names in
  it: Realtime keeps copies for up to 72 hours, and someone just removed may still receive signals until their login renews.
- **supabase-js:** use `worker: true` and `heartbeatCallback`, because background tabs can lose the connection silently.
- **Unread:** messages with `seq > read_seq`, not mine, not removed. `read_seq` only goes up, so all devices agree.
- **Club chat for staff:** no unread number. It shows "Waiting" when the last message is the member's.
- **Seen:** `read_seq >= seq`. Two ticks means at least one other person. In groups, load it when the chat opens and when
  "Seen by" is tapped. **Never send it live in groups:** one message to 50 people would become about 2,500 live messages.
  Live is fine in `direct` and `club`.
- **Drafts and waiting messages:** kept on the device, per account, and cleared at log out.
- **Client code:** pure rules in `src/domain/chat.ts` (no React, no Supabase), data calls in `src/data/`, with the same
  rules in `demoBackend.ts`. One small store for the whole site, so the menu's unread number and the open chat agree.
  No new state library.
- **Phone app (stage 4):** same calls and rules, with messages and waiting ones saved in a database on the phone.

## 7. Flows

**F1 Open a group.** `chat.open_groups` -> name, picture, who writes, people by hand or by element -> one transaction makes
the chat, its people and a system line. By element adds today's members once; a later element change moves nobody.

**F2 Join.** The owner or a helper adds someone -> `from_seq = last_seq`, so they see from now on. A reply that quotes an
older message shows "Earlier message", not its words.

**F3 Send.** Check in this order: approved, `chat.use`, in the chat, chat open, not paused (Super Admins may write), not
stopped (except club), write rule, length, rate limit. Then lock the chat, next `seq`, save, signal, alerts.

**F4 Alert (stage 2).** Skip the sender, muted people, people without `chat.use`, and anyone with that chat open. Text is
"group: new message from name", never the words. Join several into one alert. Opening the chat clears it.

**F5 Edit and delete.** Own messages only. Edit within 15 minutes, marked "edited" (stage 2). Delete any time: wipe `body`
and the photo, keep the row so "This message was deleted" shows.

**F6 Report.** Save `copy` first -> staff with `chat.moderate` see it, not the rest of the chat; each look is logged. A
report about an admin goes only to Super Admins, and one about a Super Admin only to the Developer. Outcomes: remove the
message, stop the person (24 hours, 7 days, until lifted), or nothing wrong. The reported person isn't told who reported.
Only a Super Admin stops an admin. Copies go 90 days after closing.

**F7 Removed or leaves.** Row leaves `chat_people`; the database refuses at once. The client drops its copy of the chat and
any waiting message, telling the person why. Being added again starts at a new `from_seq`.

**F8 Owner leaves.** Not allowed until the group is handed to another person with `chat.open_groups`.

**F9 Owner loses the role, or the account closes.** The group passes to another admin in it, else to a Super Admin, who
joins from now on (F2) with a system line. The old owner stays as a normal member if the account is still approved.

**F10 Not approved any more.** Chat stops at once and they leave every group. Approval again doesn't add them back.

**F11 Account closed.** Name shows as "Former member". Words go with D4, or at once if the person asks. The club chat and
push addresses are deleted.

**F12 Expiry.** A daily job deletes messages past the kept time, then their photo files (through the Storage API, not SQL).
A quote of a deleted message shows "Message no longer available". Shortening the time must warn first.

**F13 Close a group.** It leaves every list. A Super Admin can reopen it for 30 days, then its messages are deleted.

**F14 One to one (stage 3).** Members with `chat.direct`, only with someone who shares a group. One message, then wait for
Accept. Refuse also blocks, and the sender isn't told. Staff pressing Message on a member opens that member's club chat.

## 8. Rules that must never break

1. The database checks every action. A hidden button is never the only guard.
2. Staff can't read a chat they aren't in, except club chats and report copies.
3. No message words in live signals, alerts, logs or error reports.
4. No phone number or email in any chat answer. Name, element and Earth Card ID only.
5. Messages are plain text. Never render HTML from one.
6. The same message id never makes two messages.
7. `read_seq` and `change_no` never go down.
8. A photo opens only for people in that chat, after its location data is removed.
9. Chat never moves points, and never asks for a points PIN.
10. No secret keys in the repo or in a client. Never test against the live project.

## 9. Screens

- **Phone:** chat list, then one chat at a time. Chat gets its own tab. The admin tabs (Clients, Promo codes, Settings)
  fold into one Admin tab, because six tabs plus Chat don't fit.
- **PC:** side bar, chat list, open chat, and group details on the right when opened.
- Also: open a group, add people, message menu, report, reports list, chat settings, alerts help.
- Colours only from `docs/brand/colours.md`. Beside an element coin, write the English name only.

## 10. Stages and what proves each

| Stage | Contains | Must pass |
|---|---|---|
| 1 Groups on the website | F1 to F3, F5 delete, F6 to F13, replies, mute, unread, ticks, retry | An outsider, a removed member and an admin outside the group read nothing; a member can't open a group; the same id twice saves once; 20 senders at once give 20 different `seq`; an offline client catches up on new, edited and deleted; a report copy survives deletion; an admin can't see a report about themselves; the step runs twice safely; all existing tests pass |
| 2 Photos and alerts | F4, photos, edit, mentions, one pinned message | An outsider's photo link fails; location is gone; real alerts on Android, iPhone (Home Screen) and PC |
| 3 Club chat and one to one | Club chat, F14 | A blocked person can't write; with the box unticked the database refuses |
| 4 Phone app | Chats and Points tabs, saved on the phone | `flutter analyze`, `flutter test`, then two real phones |

Database tests run on a throwaway local Postgres like `supabase/tests/run_points_tests.sh`. Live signals, photos and alerts
need a separate Supabase test project with made-up members.

## 11. Not included

- **Later, if asked:** reactions, polls, voice notes, files, search inside old messages, a warning before sending a
  6-digit number, and "typing" (it uses many live messages).
- **Not planned:** calls, end-to-end encryption, stories, public join links, forwarding, bots.
- **Not until a lawyer has checked:** sending points inside a chat.

Whoever runs the database can read it, so the privacy notice must say so. Don't call chat "private" or "encrypted".

## 12. Reuse these (they exist today)

| Need | File |
|---|---|
| Roles and `has_perm()` | `supabase/migrations/014_roles_permissions.sql`, `015_elements_as_tier.sql` |
| One-time keys, locking, rate limit | `point_ops`, `_pt_rate_hit()` in `supabase/migrations/009_points_transfers.sql` |
| Approved-member check, names stamped by the database | `supabase/migrations/010_news.sql` |
| Links in plain text | `linkParts()` in `src/domain/news.ts` |
| Menu, tabs, the new-items dot | `src/ui/nav.tsx` |
| Buttons, cards, coins | `src/ui/kit.tsx` |
| Data interface, live and demo | `src/data/backend.ts`, `supabaseBackend.ts`, `demoBackend.ts` |
| Local database tests | `supabase/tests/` (`supabase_stub.sql` needs a stand-in for `realtime.send`) |

Members can read only their own row in `profiles`, so names of other people must come from the chat functions.

## 13. Still open (ask the owner)

1. Which Supabase project and plan chat goes live on. Decide before real members use it.
2. The privacy notice review, before real members use it.
3. A separate Supabase test project, before the live-signal tests.
4. Whether the free plan's 100 live messages a second counts each receiver. Test it before raising the limit of 50 people.

## 14. How to work on this

- Work on the chat's own branch. Never merge to `main` without the owner's yes: a push to `main` publishes the site.
- Put `[skip ci]` in commit messages on the branch.
- Plan and check first. If something here looks wrong, say so before building it.
- When something is built, change its status here in the same pull request.

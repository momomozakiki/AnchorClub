# Chat on the server (stage 12)

**What it is:** the part of chat that runs in the database. It passes words from phone to phone, and forgets them when every phone has them.
**Built and tested on 26 December 2026. Live on the server since that day.** Database step 023. The plan and its rule numbers (R1, F3, D11) are in [chat.md](chat.md). The phone's part is
[stage 13](chat-phone.md).

## How it works

```
 Amy's phone ──chat_push──► number 57 ──► waiting box ──► signal to each person's own channel: {group, 57}
                              │                                      │
                              └─ facts: who, when, fingerprint       ▼
                                 (no words, 12 months)     each phone: chat_pull ──► saves ──► chat_ack
                                                                                               │
                                              the last phone has it ──► the words are deleted ◄┘
```

| Table | Holds | Gone when |
|---|---|---|
| `chats`, `chat_people` | Groups, who is in them, from which number | 30 days after closing |
| `chat_phones`, `chat_got` | Phones, and up to which number each has saved | Logged out, or 90 days unseen |
| `chat_waiting` | **The words** | Every phone has them, or 30 days |
| `chat_facts` | Who, when, number, fingerprint, delete mark | 12 months. Delete marks: with the group |
| `chat_log`, `chat_rate`, `chat_settings` | What staff did, speed, when it was last cleaned | Log: 12 months |

All tables are closed. The app calls 17 functions, and each one asks first: does this login still live, may this person use chat, are they in this group?

**What the app calls**

| Function | Does |
|---|---|
| `chat_phone_add`, `chat_phone_out` | Adds this phone (two at most), or logs one out. A lost phone's login ends at once |
| `chat_push`, `chat_pull`, `chat_ack` | Sends one message; fetches everything new in all groups; says what is saved |
| `chat_read`, `chat_seen`, `chat_delete` | Read up to here; who received and read; delete for everyone |
| `chat_open`, `chat_edit`, `chat_close`, `chat_add`, `chat_remove`, `chat_hand_over`, `chat_people_find` | Groups, for staff with "Open chat groups" who are in the group |
| `chat_leave`, `chat_undo` | Leave, and come back within 24 hours |

## Logic and flow check

The plan was held against the real code before building. What had to be added or changed:

| Found | Done |
|---|---|
| "Received by everybody" was going to decide alone when words are missing. A phone that was logged out for a day would have lost words silently | `chats.dropped_no`: the newest number whose words are gone. A phone that has less is told, for whatever reason they went (R6) |
| `_role_of()` can't be asked about somebody else since two-step login: the other person's code isn't in this request, so staff would have lost their Staff mark | The mark and the next owner come from the account, not from the login |
| A new phone, between being added and its first pull, could lose a message that came in just then | The groups are locked for that moment |
| `chat_pull` could skip a message that arrives while it reads | It reads the group's newest number first, then the messages |
| A login token lives up to an hour after Log out everywhere | Every chat function asks whether the login still exists |
| A member who leaves and undoes it would miss what came between | Their phones count in the waiting box for 24 hours |
| Two people changing the same groups could block each other | One order of locks everywhere: groups by id, then the speed counter |
| Someone with a group's id could learn that it exists | The same answer for "isn't yours" and "doesn't exist", tested for every function |
| Removing Admin from the person who runs a group | The group goes to another admin in it, or to a Super Admin, from now on (F9) |
| 018 run again would fail, because it didn't know the permission group "chat" | It knows it now |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Cleaning up is started by a pull, once an hour | It needs nothing to be set up in Supabase. If nobody opens chat for weeks, old words wait until somebody does |
| Two permissions here, not five | `chat.moderate` and `chat.settings` came with the screens that use them ([stage 15](chat-care.md)), `chat.direct` with one to one (stage 20). A box that does nothing only confuses |
| Staff can run only groups they are in | So nobody adds themselves to read along (D2). It is checked in the database |
| F9, F10 and F11 for words are here, not in stage 15 | A group without an owner and a rejected member can happen on the first day |
| The phone makes the id and the salt | So a repeat is recognised, and a fingerprint can be checked later without the server knowing the words |
| A deleted message that nobody fetched yet still arrives, empty | "Message deleted" is honest, and the numbers have no hole |
| Deleting for everyone has no undo | It must work at once, for the person who sent something by mistake |
| The switch off, or a person who isn't approved: nothing in or out, but delete marks still come | What was deleted must not live on, on the phone of somebody who left |
| 50 people in a group, the opener included | The plan's number. One signal for each of them at every message |

**What it can't do:** hide waiting words from whoever runs the database (until they are fetched, 30 days at most), or delete from a phone that never comes back.

## Tests

`supabase/tests/run_chat_tests.sh` (Docker): **126 of 126** on 26 December 2026, on Supabase's own login, API and live signal programs. In it: every rule of this stage
by its own test; eight things at the same moment; a phone away for 31 and 91 days; every function called by a visitor, an outsider and a removed member;
nobody hears another person's signals; six random stories with four people and lost answers; running the files again; the way back.

On the test computer: a signal arrives after 20 ms, a pull and a message to 50 people take about 4 ms each.

**Not tested:** the live project, many hundred people at once.

## Putting it live

Part of the one go-live: [go-live-stages.md](go-live-stages.md). By itself:

1. SQL Editor > paste `supabase/migrations/023_chat.sql` > **Run**. Five lines must say `OK`.
2. Supabase > Realtime > Settings: turn **Allow public access** off. Chat's channels are private either way; this closes the rest.

**The way back:** `supabase/undo/023_chat.sql`, before the undo of 022. Groups are kept, waiting words are deleted. To only stop chat, turn off its switch.

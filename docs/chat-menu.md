# Chat's own bottom menu, and members who write to each other (stage 24)

Built on 27 December 2026: app 0.20.0, and database step 033. **The database and the website are live since 28 December 2026.** Phones show it with the next app,
which is built when the owner asks: [Putting it live](#putting-it-live).
The owner asked for a bottom menu for chat like the ones of WhatsApp and Telegram, and said "Yes, all members" to members writing to each other. That replaces D1
of [chat.md](chat.md).

## The menu

```
Normal menu:  Chat | Scan | (Home) | Offers | Me
   |  tap Chat                     ^  tap Home, or the phone's Back on the Chat page
   v                               |
Chat menu:    Chat | Members | Settings | Report | (Home)
```

| Tab | What is in it |
|---|---|
| **Chat** | All chats, nothing on top of them. Three dots: New group (staff), Write to the club (members), Read all, My files |
| **Members** | Everybody who has joined, with a search. A tap opens the chat with that person. For members "The club" stands first |
| **Settings** | What was behind the gear: notice, alerts, lock, phones, blocked people |
| **Report** | Reports from members. Only who may handle reports sees this tab. A member reports a message by holding it, as before |
| **Home** | Back to the normal menu |

A single chat opens without a bottom menu. Back on Members, Settings and Report goes to Chat, then to Home. Members and Report show only to who may use them.

## Members write to each other

- A tap on a member shows who they are: the name they show, their registered name, card number and element. **They are told only when the first message goes out,** so a wrong tap
  tells nobody.
- Only the two read it. Staff see nothing of it, unless one of the two reports a message.
- Either can leave, and either can block the other.
- Its own switch, **Settings > Features > Members write to each other**, and its own permission, "See the members in chat, and write to one of them". Both start on.
  A chat with somebody of the staff goes by the switch "Club chat and one to one".

## Logic and flow check

| Found | Done |
|---|---|
| **A message to somebody who had never opened chat was lost, and nobody was told.** The server drops words when every phone has them, and there was no other phone. It could happen to staff who wrote to one person | Such a chat isn't opened. Members shows "Not on chat yet". A message to somebody whose phone went away comes back as "Not sent", with the reason |
| When staff leave the staff, chats they opened go from their phone. A member's own chats would have gone too, at any change of their account | The chat now says who is in it as staff. Only that person's phone drops it |
| With Home at the far right, "Me" lies under the finger after a tap | The bar doesn't answer for 0.3 seconds after it changed |
| Without a connection the app doesn't know yet what the member may do, so the menu would have jumped | It uses what the phone was told last |
| Somebody who blocked me would show it, if the app said so | They look like somebody who isn't on chat |
| Somebody could write to everybody | 10 new one to one chats a day for a member, 30 for staff |
| Old app 0.19.1 with the new database | Goes on working |

## Putting it live

The owner said "Put it live" on 28 December 2026. Steps 1 to 3 were done that day, step 4 is left.

**The backup** is inside the live project, in the closed schema `backup_2026_12_28_before_033`: every table as it was before 033, and the logins, without the words of
unread messages (`chat_waiting`), which the club promises not to keep. It holds members' details, so remove it when nobody needs it any more:
`drop schema backup_2026_12_28_before_033 cascade;`

| # | Step | The check | The way back |
|---|---|---|---|
| 1 | Back up: every table with its rows, in a closed schema of the project | Same number of rows | - |
| 2 | Supabase, project **anchorclub-sg** > SQL Editor > paste `supabase/migrations/033_chat_members.sql` > Run | 4 lines that say `OK` | `supabase/undo/033_chat_members.sql`. Chats between members close, what phones have stays |
| 3 | Merge the pull request into `main`. It publishes the website | Settings > Features and Permissions show the new line | Revert the merge |
| 4 | A new app, when the owner asks for one | Two phones: a member writes to a member | - |

The old website and app work with step 033, and the new app works without it: then members have no Members tab. After running 023, 027 or 030 again, run 033 again.
To only stop it, turn off the switch.

## The proof

- `supabase/tests/run_chat_members_tests.sh`: 56 checks on a throwaway project, the way back included.
- `supabase/tests/run_chat_app_tests.sh`: the app's own code on three phones over real Supabase programs; two members write to each other, staff get nothing of it.
- `mobile/test/chat_direct_test.dart`, `chat_screens_test.dart`: the menu, both switches, Back, blocked, not on chat, no connection, a small phone with large text.
- **Not tested:** real phones.

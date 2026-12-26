# Care and control for chat (stage 15)

**What it is:** what the club can do when something goes wrong in chat, and what a member can do.
**Built and tested on 26 December 2026. Live on the server since that day.** Database step 024, app 0.11.0, and the website's page **Chat**. Rule numbers (F6, D2) are those of [chat.md](chat.md).

## Who can do what

| Who | Can |
|---|---|
| **Member** | Report a message. Block a member. Reads the chat rules and says yes before the first message |
| **Staff** with "Handle chat reports ..." (Admin and up) | See reports, remove a message, stop somebody from writing for 1, 7 or 30 days or until lifted, lift it |
| **Staff** with "Change the chat rules ..." (Super Admin and up) | Pause all chat, write the rules and the contact, close any group |
| **Super Admin, Developer** | See who reported, remove everything one person wrote, read the log |

**Where:** reports, removing and stopping are in the app and on the website. The rules, the contact, all groups, closed reports and the log are only on the website.

## How a report goes

```
Member taps Report ──► the phone sends the message, 5 before and 5 after ──► the server checks each one against its fingerprint
                                                                                        │
  words deleted 90 days after closing ◄── close, with a few words ◄── remove · stop ◄── staff read it
```

| The report is about | Handled by |
|---|---|
| a member | all staff with the permission |
| an admin | Super Admins and the Developer |
| a Super Admin | the Developer |
| the Developer | Super Admins |

It counts what the person was when they wrote it **and** what they are now. Nobody handles a report about themselves, and the log doesn't tell them that there is one.

## Logic and flow check

| Found | Done |
|---|---|
| The server has no words, so a reporter could invent some | Each message is compared with its fingerprint: "the words that were sent", "NOT the words", or "can't be checked" |
| Someone could use a report to learn who is in a group, or get older messages | Only messages from their own time in the group, or with the secret part that only a real receiver has |
| Running step 023 again would have switched stops and the pause off without a word | 023 leaves its three open places alone when they are filled. Tested |
| A message sent during a pause would have come back as "Not sent" | It waits on the phone, goes out afterwards, and asks first after 24 hours |
| A Super Admin could have read in the log that they were reported | Such lines show only to those who may handle it |
| An admin who was stopped could still have written in a group's name | Opening and renaming a group are stopped too |
| Deleted words can still be reported | For 7 days, from the phone that has them |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Blocking hides messages on the member's own phones. The other person isn't told, and stays in the group | There are only groups so far. It will also stop one-to-one messages (stage 20) |
| Staff can't be blocked | Their messages are the club's. They can be reported, or the group left |
| The chat rules have a switch, on for now | You asked for switches. The text is a plain first version: **please read it** (website, Chat > Settings) |
| The contact is empty | Only you can say whom members should ask. Until then nothing shows |
| Reports and stops have no switch of their own | Chat's switch turns off everything; open reports can still be handled. A club shouldn't have chat without a way to report |
| Staff see all groups and who is in them, never what is written | Somebody must be able to close a group that nobody looks after (D2 stays: only their own groups and reported messages) |
| "Remove everything" reaches back 12 months | The server doesn't know older messages |
| The staff pages are on the website although chat isn't | Easier on a computer, and they work while chat is off |

## Tests

| What | Where | Result on 26 December 2026 |
|---|---|---|
| Every rule above, everyone who may not, many at once, running files again, the way back | `supabase/tests/run_chat_care_tests.sh` | 93 of 93 |
| The app's screens | `mobile/test/chat_screens_test.dart` | all pass, with those of stage 14 |
| A report from the app's own code, handled by the website's own code | `supabase/tests/run_chat_app_tests.sh` | Pass, 19 checks on the website's side |
| Who sees which part of the page | `tests/chatCare.test.ts` | Pass |

**Not tested:** how the website's page looks and clicks in a real browser. There was none here, so please open each part once.

## Putting it live

Part of the one go-live: [go-live-stages.md](go-live-stages.md). By itself, after 023: SQL Editor > paste `supabase/migrations/024_chat_care.sql` > **Run**.
Five lines must say `OK`.

**The way back:** `supabase/undo/024_chat_care.sql`, before the undo of 023. **Then a stopped person can write again, and a pause ends.** To only stop chat, turn off its switch.

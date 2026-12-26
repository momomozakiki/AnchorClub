# Editing, names and the pinned message (stage 21)

Built on 26 December 2026 on `claude/stage-21-edit-mentions`, on top of stage 20: database step 031 and app 0.17.0. The plan is [chat.md](chat.md).

## What members get
- **Edit** your own text message for 15 minutes. The message shows "edited". A phone that was away gets the new words the next time it connects.
- **Names:** type @ and pick somebody of the group. The name stands out in the message, and their list of chats shows an @ until they have read it.
- **The pinned message** stands on top of a group. A tap shows all of it.

## What staff get
- Staff who run a group pin one text message, or take the pin away. A line in the group says who did it.
- People who are added later see the pinned message too: the phone that adds them sends it along, as it does with the group's picture.
- **A report shows what a message said before it was edited.** So nobody can write something rude, wait until it is read, and edit it away.

## Decisions
| Decision | Why |
|---|---|
| An edit is an event with its own number, like a message | It waits for phones that are away, arrives in order, and is dropped when every phone has it. The server keeps no words |
| 15 minutes, by the server's clock | As WhatsApp. A phone's clock can be wrong |
| An edit needs a connection. Without one the app says so and keeps the words in the box | An edit that waits for hours would come too late anyway |
| Only text messages: not the words under a photo, not voice | Simple. Delete and send again works for those |
| Each phone keeps the first words for 30 days, unseen, only for a report | Without it an edit could hide what was said. The server's fingerprint proves both |
| Deleting for everyone also empties edits and pins that still wait | Rule R5 in [chat.md](chat.md) |
| A name gives no special alert | The alert says "New message" and nothing else, on purpose |
| Only people of the group whose name stands in the words count as mentioned, 10 at most. There is no "everyone" | Nobody can call somebody without it showing |
| The server lets a pin through only when the words are really those of that message | Staff can't pin made-up words under somebody's name |
| One pin for each group, none in the club chat and one to one | Nobody runs those |

## Putting it live
Part of the go-live from step 026 on: [go-live-chat-files.md](go-live-chat-files.md).
- **Three switches** under Settings > Features: Editing chat messages, Names in chat messages, Pinned message in groups. All start on.
  An app before 0.17.0 doesn't understand an edit and goes on showing the first words. No such app has been given to members.
- **Check:** `supabase/migrations/031_chat_more.sql` ends with lines that must all say OK. **Way back:** `supabase/undo/031_chat_more.sql`.

## The proof
- `supabase/tests/run_chat_more_tests.sh`: 59 checks, with 6 random stories in which all phones end with the same words.
- `mobile/test/chat_more_test.dart`: an edit reaches a phone that was away; killed at every step and the database lost: the newest words; an upgrade
  from the version before; every screen, also on a small phone with large text.
- `mobile/test/chat_store_test.dart`: 150 random stories with about 490 kills and 700 lost answers, now with edits too.
- `supabase/tests/run_chat_app_tests.sh`: the app's own code with the real server.
- **Not tested:** real phones.

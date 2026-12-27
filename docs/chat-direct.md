# The club chat and one to one (stage 20)

Built on 26 December 2026 on `claude/stage-20-club-chat`, on top of stage 19: database step 030 and app 0.16.0. The plan is [chat.md](chat.md).

## What members get
- **Write to the club.** Chat shows this button. The app first says: "Everybody on the club's staff can read this chat and answer in it."
  Then it opens. A member has one such chat, for good. It works like a group: photos, documents, voice, reports, alerts.
- Members couldn't write to each other one to one at first (D1). Since step 033 they can: [chat-menu.md](chat-menu.md). The buttons named here moved there too.

## What staff get
- **Every club chat** shows in their list with the member's name and the tag "Club chat". Each staff member answers under their own name.
- **Write to one person**, from the Chat list or from a name in a group. Only the two of them read it. There is one such chat for each pair.
- Either of the two can leave. Then nobody can write in it. Opening it again goes on in the same chat.
- The permission is "Read and answer the club chat, and write to one person" (Settings > Permissions). It is on for Super Admins and Admins. Take it away
  and the club chats leave that person's phone.

## Decisions
| Decision | Why |
|---|---|
| Not answered yet: may staff phones keep these chats after a person leaves the staff? Until then they **go**: words, photos, recordings and the safety copy | It is the safer way for members, and it can be changed: website, Chat > Settings. What has gone from a phone doesn't come back |
| They go the next time that phone connects | A phone that never connects again keeps them, and so would any app. The person's login is stopped at once |
| A photo that is in another chat too stays for that chat | One copy, many pointers |
| Whoever joins the staff sees a club chat from then on, not what was written before | The server keeps no messages |
| All staff who may answer are in each club chat; there is no "my members" list | The club has a few staff. Everybody can help when one is away |
| The club chat can't be left | Then the member couldn't be reached, or the member couldn't reach the club |
| 30 new one to one chats a day for each staff member | A lost staff phone can't be used to write to everybody |
| Both are ordinary chats with a word more, `sort` | So nothing about passing on, files, voice, reports or stops was written twice |
| The website's group list doesn't show them | They aren't run by anybody. Reports from them show as usual |

## Putting it live
Part of the go-live from step 026 on: [go-live-chat-files.md](go-live-chat-files.md).
- **Switch:** Settings > Features > Club chat and one to one. It starts on. An app before 0.16.0 shows such a chat as a group with the other side's name.
- **Check:** `supabase/migrations/030_chat_direct.sql` ends with lines that must all say OK. **Way back:** `supabase/undo/030_chat_direct.sql`.

## The proof
- `supabase/tests/run_chat_direct_tests.sh`: 55 checks. An unticked box is refused by the database, not only hidden; staff who join, leave, lose the
  permission or are taken off; two people who open the same chat at the same moment.
- `mobile/test/chat_direct_test.dart`: the member is told who reads the chat before it opens; the screens, also on a small phone with large text; the
  chats go from a phone, and don't come back when its database is lost right after.
- `mobile/test/chat_store_test.dart`: killed at every step while the chats go.
- **Not tested:** real phones.

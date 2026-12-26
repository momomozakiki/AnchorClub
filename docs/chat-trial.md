# Chat opens to members, a trial group first (stage 17)

Built on 26 December 2026 on `claude/stage-17-chat-trial`: database step 027 and two cards on the website under **Chat > Settings**.
Chat's own steps (023 to 025) are live since 26 December 2026.

## What it does
- **Trial group.** Off at first, so nothing changes. While it is on, only staff and the members on the list have chat. For everybody else
  it looks as if chat were turned off. Staff add a member by Earth Card ID No.
- **Do messages get through?** Counts only, never who and never words: messages sent in 7 days, waiting now, waiting for more than a day,
  close to the 30 days after which they are dropped, and phones that missed some.

## What you do
1. Before members get the app: website, Chat > Settings, **Only for a trial group**, and add about 5 members.
2. Open a group with them in the app. Use it for 2 weeks.
3. Look at "Do messages get through?" now and then. Green for 2 weeks is the proof that no message was lost.
4. Press **Open chat to everybody**.

## Decisions
| Decision | Why |
|---|---|
| The trial starts off | With an empty list it would take chat away from your TEST members without a word |
| It hangs on the permission `chat.use` | Every chat function asks it already, so nothing can be forgotten, and the app needs no change |
| Staff always have chat | They open the groups and handle reports |
| Counts without names | Staff don't need to see who opens the app when |

## The proof
- `supabase/tests/run_chat_trial_tests.sh`: 26 checks passed on 26 December 2026.
- The six weak points of [chat/weak-points.md](chat/weak-points.md) are closed by stages 7 and 12 to 16.
- **Not proven yet:** the two weeks with real members. The stage stays "built" until then.

## The way back
`supabase/undo/027_chat_trial.sql` puts back exactly the functions from before (tested).

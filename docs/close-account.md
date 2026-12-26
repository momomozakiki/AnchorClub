# Asking for an account to be deleted (stage 22)

Built on 26 December 2026 on `claude/stage-22-google-play`: database step 032, a public page on the website and a page in the app (0.18.0). Google Play and Apple
both look for it.

## What it does
- **Members** ask in the app under Me > Delete my account, or on the website at `#delete-account`. Everybody can open that page, also without a login.
- **Nothing is deleted by asking.** For 7 days the member can take it back with one tap.
- **Staff:** Clients shows "1 member asked for their account to be deleted". The page lists who, since when, and what stands in the way.
- After 7 days a Super Admin types the member's Earth Card ID No. and deletes the account for good.

## Decisions
| Decision | Why |
|---|---|
| Staff delete, not the member's own tap | Somebody who picks up an open phone could delete an account. And points must be settled first |
| 7 days | Time to change one's mind, and to notice that somebody else asked |
| Only with 0 points and no open Send code | Points would vanish, and the points audit would no longer add up |
| Not for staff accounts | Take the role away first, so the club never loses its last Super Admin by accident |
| Only Developer and Super Admins at first | It can't be undone. Settings > Permissions gives it to admins too |
| The history of points and deals stays | Other members' history and the club's books need it. The list of points can't be changed by anybody, on purpose |
| What is left of the account: its card number and the day | So the club can prove that it was done |

## Putting it live
Part of the go-live from step 026 on: [go-live-chat-files.md](go-live-chat-files.md).
- **Switch:** Settings > Features > Asking for an account to be deleted. Off: both pages tell members to ask the club.
- **Check:** `supabase/migrations/032_close_account.sql` ends with 4 lines that must all say OK. **Way back:** `supabase/undo/032_close_account.sql`.

## The proof
- `supabase/tests/run_close_account_tests.sh`: 35 checks. After a deletion every table was searched for the name, email, phone, company and words.
- `tests/closeAccount.test.ts`, `mobile/test/close_account_test.dart`.

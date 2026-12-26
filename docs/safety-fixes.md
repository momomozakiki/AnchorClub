# Safety fixes (stage 7)

**What you get:** a temporary password that the club gave can't be used for anything except choosing a new one, name changes are written down, and
the phone app keeps its login in the phone's key store. **Built and tested on 26 December 2026. Live on the server since that day.** Database step 021, app 0.8.0.

They close weak points 3, 4 and 6 of [chat/weak-points.md](chat/weak-points.md) (items 19, 20 and 21 of the [roadmap](roadmap.md)).

## What changes for people

| Who | Notices |
|---|---|
| Members | Nothing |
| A member after a password reset | The same screen as today. Until the new password is chosen, no other way in works either |
| Staff | **Recent changes** also shows new registered names and display names |
| Phone app 0.8.0 | Nothing: the login moves over by itself. On a new phone they log in, as today |

## How it works

```
 admin resets ──► must_change_password = true ──► every question the database asks says no
                                                  has_perm, my_role, is_admin, is_approved_member, points, PIN, names, phone
 member chooses their own ──► finish_password_change() checks that it differs ──► everything is back
```

- **One place, not sixty.** Every function and row rule already asks one of a few questions (`_role_of()`, `is_admin()`, `is_super_admin()`,
  `is_approved_member()`, `_pt_actor_check()`). Those now look at the temporary password too. The few functions that asked none of them got their own line.
- The member still reads their own profile, balance and history. Without that the screens couldn't ask for the new password.
- `member_changes` gets the fields `name` and `display_name`, with the old and the new one. A database rule writes them, so no screen can forget.

## Logic and flow check

| What could go wrong | What was done |
|---|---|
| A function is forgotten | The test calls **every** function the API offers with a temporary password, and compares all tables before and after. A new function is in the test by itself |
| The admin who made the reset sets a points PIN and pays | Setting a PIN is refused too |
| The admin changes the member's phone number, which the club uses to check who they are | Refused |
| Points stuck in a Send code made before the reset | It can still be collected, and it gives the points back when it expires |
| Others can't pay the member | They can. Only the member's own acts wait |
| An older app shows a wrong message | It gets an error it already knows (`not_allowed`) with a sentence to read |
| Somebody fills the change log by changing their display name all day | 10 changes in 24 hours, also with many calls at once |
| A name changed in Supabase by the owner | Written down as "In Supabase" |
| An update of the app logs everybody out | The first start moves the login over. A test looks at the library's own file for the old place |
| Android loses its keys (it happens after some system updates) | The member logs in again. The login is never written in plain as a way out |
| An iPhone keeps the key store after the app is removed | A new install starts logged out |
| Android copies the app to a backup or a new phone | Both are off. The key couldn't come along, and chat will need this too |

## Decisions, with the reason

| Decided | Why |
|---|---|
| **No on/off switch** for these | A switch that turns a safety rule off is the hole itself. The way back is the undo file |
| Staff with a temporary password lose every right too | Only the owner can make one, in Supabase, and it is just as known to somebody else |
| A display name is limited to 10 changes a day | Enough for everybody, and the log shows only 50 lines |
| Phone number changes aren't written down | Not asked, and a phone number in a log is a detail kept for no reason |
| `flutter_secure_storage` for the key store | The usual package for it. It uses Android Keystore and the iPhone Keychain |

**What it can't stop:** the admin who made the temporary password can use it first, choose the "own" password and act as the member. The member then can't log in,
and Recent changes shows the reset and the new password. Two-step login (stage 8) and a named log are the guards for that.

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database, over Supabase's own login and API programs | `supabase/tests/run_safety_tests.sh` (Docker) | 56 of 56 |
| Every other database test | `supabase/tests/run_*.sh`, `test_golive.sh`, `rehearse_golive_features.sh` | All pass |
| Website | `npm run lint`, `npm run build:cloudflare`, `bun test tests/` | Pass |
| Phone app | `cd mobile && flutter analyze && flutter test` | No issues, 199 of 199 |

**Not tested:** a real phone (the key store of a test is a stand-in), the `admin-reset-password` function itself (it runs only at Supabase; the test does
its steps in its order), and the live project.

## Putting it live

Part of the one go-live: [go-live-stages.md](go-live-stages.md). By itself:

1. Supabase, project anchorclub-sg > SQL Editor > paste `supabase/migrations/021_safety_fixes.sql` > **Run**. Four lines must say `OK`.
2. The website follows with the merge. Before it, the change log shows a name change as "tier A → B", nothing worse.
3. The app's part comes with the next APK.

**The way back:** `supabase/undo/021_safety_fixes.sql`, before the undo of 020. Lines about names stay.

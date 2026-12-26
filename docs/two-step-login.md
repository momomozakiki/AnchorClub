# Two-step login for staff (stage 8)

**What you get:** after the password, staff type a 6-digit code from an app on their phone. A stolen password alone then opens nothing but a member's pages.
**Built and tested on 26 December 2026. Live on the server since that day.** Database step 022, app 0.9.0. It is free, and members notice nothing.

It answers the only High finding of the [security check](reviews/security-check-2026-12.md) (item 22 of the [roadmap](roadmap.md)).

## What you do

1. Put a free authenticator app on your phone: Google Authenticator, Microsoft Authenticator, or the password app the phone already has.
2. Website > **Profile** > Two-step login > **Set it up**. Scan the picture, type the 6 digits.
3. Keep the ten **recovery codes** somewhere that isn't that phone. They show once.
4. Log out, and log in with the code. If you like, add a second phone.
5. Ask each staff member to do the same. **Settings > Two-step login** shows who has.
6. Then choose **Require it for all staff**. The button works only for somebody who is logged in with the code and has recovery codes.

## Can it lock you out?

No. Each way back below was tried on a throwaway project with Supabase's own login service.

| What happened | The way back |
|---|---|
| Phone lost or broken | A second phone, or **I don't have my phone** and one recovery code. Then set up the new phone at once |
| Phone and recovery codes lost, an Admin | A Super Admin or the Developer: Settings > Two-step login > **Lost their phone** |
| The same, a Super Admin | The Developer does it |
| The same, the Developer, or nobody is left | You, in Supabase (its login has nothing to do with this one): SQL Editor > `supabase/rescue/two_step_one_person.sql` with your email in the first line |
| Something is wrong for everybody | SQL Editor > `supabase/rescue/two_step_off.sql`. The passwords alone are enough again, at once |
| The code never comes right | Set the phone's clock to automatic. Then a recovery code |

And: running step 022 changes nobody's login. It starts as **not required**, and nobody has set it up yet. While the code is missing, the person still gets in as a member.

## How it works

```
 password ──► logged in, as a MEMBER ──► 6 digits ──► Supabase marks this login "aal2" ──► staff rights
                                            │
                                            └─ lost ──► recovery code ──► phone removed ──► set up a new one ──► staff rights
```

- **The database decides, not the screen.** `_role_of()`, `is_admin()` and `is_super_admin()`, which every function and row rule asks, call a staff member
  without the code a member. One place for all of them, as in [stage 7](safety-fixes.md).
- Supabase's login service keeps the app's secret and checks the digits. This step only reads the result, and asks whether that login still lives: a login
  that was ended counts at once, not after an hour.
- Recovery codes are ours, because Supabase has none. Ten, eight letters and digits each, kept only as slow fingerprints (bcrypt). Five wrong ones: 15 minutes' wait and
  a line in Recent changes.
- A recovery code or somebody's help takes the phone away, but **not** the second step: staff rights wait until a new phone is set up.

## Logic and flow check

| What could go wrong | What was done |
|---|---|
| "Required" is turned on by somebody who can't pass it | Only from a login with the code, and with recovery codes |
| An admin who may turn features off turns this one off | Only the Developer and Super Admins can |
| A thief with the password sets up **their** phone | Supabase asks for the code before a second phone. Before anybody set one up the password is all there is: so set it up soon |
| A thief with the password changes it | Supabase refuses without the code |
| A thief guesses recovery codes | Five in 15 minutes, out of 850 billion possible codes |
| Admin resets the password of somebody with two-step login | The code (or a recovery code) comes first, then the new password. Found in the flow check: without it they were stuck |
| Somebody stops being staff | Their phones and codes are removed, or they could never change their password as a member again |
| Changing the password logs in once more and so loses the code | The check uses a login of its own that ends right after |
| Setting it up ends the other logins (Supabase does this) | Said before starting. The app asks for the password and the code again |
| The last phone is removed while it is required | Refused, also when two are removed at the same moment |
| The `admin-reset-password` function worked with the server's key and knew nothing of the code | It asks the database with the caller's own login now. **It has to be published again** |
| App 0.8.0 and older can't ask for the code | They show staff what a member sees. Nothing breaks |
| The switch is off and somebody has a phone set up | Nobody is asked. Only for changing the password Supabase still wants the code, and the Profile page offers to type it |
| 021 or an older step is run again | It would stop asking for the code. The check at the end of 022 says `RUN 022 AGAIN` |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Starts **on**, but **not required** | The switch is on for testing, as you asked. Required from the first minute would send every admin to the member pages on go-live day |
| Without the code: a member, not locked out | They keep their own points and card, and can always reach the page that helps |
| An authenticator app, no SMS | Free, works without a signal, and SMS codes can be stolen by taking over the number |
| Setting it up only on the website | The app would show the picture on the same phone that has to scan it |
| A Super Admin can't help another Super Admin | Two people could otherwise take over the third. The Developer can |
| Whoever helps gives a reason | It stands in Recent changes with their name |
| No "trust this computer" | It would be a second way in to protect. A login on the site lasts as before, so the code is asked only after logging in |

**What it can't stop:** a thief who has the password **and** talks the person into reading out the code, and a phone that is unlocked and already logged in. The points PIN stays for that.

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database and login service: setting up, every staff right without the code, each way back, two at once, running again, the undo | `supabase/tests/run_two_step_tests.sh` (Docker) | 91 of 91 |
| The website's own code against that project | the same script, `website_two_step.ts` | 23 of 23 |
| The phone app's own code against that project | the same script, `mobile/test/live_two_step_test.dart` | Pass |
| `admin-reset-password` in Supabase's own program for functions | `supabase/tests/run_reset_function_tests.sh` | 13 of 13 |
| Rules and screens | `bun test tests/`, `flutter test` | Pass |
| The live project lets the step read and delete phones and logins | read on the live project, nothing changed | Yes |

**Not tested:** a real authenticator app on a real phone (the tests calculate the same codes), the screens in a real browser, and the live project itself.

## Putting it live

Part of the one go-live: [go-live-stages.md](go-live-stages.md). By itself:

1. Supabase, project anchorclub-sg > Authentication > Sign In / Providers > Multi-Factor: **Authenticator app (TOTP)** is enabled. It is by default.
2. SQL Editor > paste `supabase/migrations/022_two_step_login.sql` > **Run**. Six lines must say `OK`.
3. Edge Functions > `admin-reset-password`: publish the file of this version again.
4. The website follows with the merge. The app's part comes with the next APK.

**The way back:** `supabase/undo/022_two_step_login.sql`, before the undo of 021. To only stop asking for codes, turn off the switch.

# Weak points in today's code that chat would lean on

Found on 25 December 2026 by reading `main` at 42f716d, and checked again on `feat/app-redesign` with database step 016. **Number 2 and the app's half of
number 4 are fixed** on `claude/member-companies-mpv147` (26 December 2026, not live yet). 016 changes only number 3. They touch the live site and the points app, so ask the owner
before fixing any. Fix all of them before chat goes live. **Fixed in** is the stage in
[../roadmap.md](../roadmap.md).

| # | Where | What | What to do | Fixed in |
|---|---|---|---|---|
| 1 | `_pt_rate_hit()`, `supabase/migrations/009_points_transfers.sql` | One speed counter for all actions of a person. If chat used it, someone who writes a lot couldn't pay with points | Give chat its own counter, `chat_rate` | 12 |
| 2 | Log out on the website, `sb.auth.signOut()` | It ends the login on all of the person's devices. With chat on the phone, that also stops the phone. The phone app's own Log out already ends only its own login | **Fixed:** Log out ends only this browser's login. "Log out everywhere" is on the Profile page | 4 |
| 3 | `log_member_change()`, `set_display_name()` in `016_member_card.sql` | **Changed by 016:** members can't change their registered name any more, once 016 is live. But no name change is logged, and members can change their **display name** at any time. Chat shows that name (D15) | Log both. Show a line in the chat when a display name changes [suggested] | 7, the line in 14 |
| 4 | Password reset by an admin | "Must change password" is asked on the website's screen only. **The phone app never asks**, and no database function checks it, points included | **Fixed in the app** (0.5.0): it asks before anything else opens. **Open:** check it in the points functions, and in every chat function before anything else | app: 4, points: 7, chat: 12 |
| 5 | GitHub Pages | No security headers, and the address is shared with the account's other pages | A web address of its own, with a host that can send headers. It is already suggested for the hand-over. GitHub's rules also don't allow handling passwords there | 10 |
| 6 | `mobile/` | The login is kept in the library's default storage, and Android's automatic backup isn't turned off | Keep the login in the phone's key store, and turn that backup off | 7 |

Also open since the December security check: two-step login for admins (stage 8).

## Traps when adding the chat permissions

They are in section 4 of [../chat.md](../chat.md): five places that must change together, or a test fails or a permission silently says no.

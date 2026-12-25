# Weak points in today's code that chat would lean on

Found on 25 December 2026 by reading `main` at 42f716d. **None is changed on this branch.** They touch the live site and the points app, so ask the owner
before fixing any. Fix all of them before chat goes live.

| # | Where | What | What to do |
|---|---|---|---|
| 1 | `_pt_rate_hit()`, `supabase/migrations/009_points_transfers.sql` | One speed counter for all actions of a person. If chat used it, someone who writes a lot couldn't pay with points | Give chat its own counter, `chat_rate` |
| 2 | Log out on the website, `sb.auth.signOut()` | It ends the login on all of the person's devices. With chat on the phone, that also stops the phone | Use `scope: 'local'` for Log out, and add "Log out everywhere" |
| 3 | `log_member_change()` | A member's change of their own name isn't logged. In a group, a name is how people know each other | Log it, and show a line in the chat |
| 4 | Password reset by an admin | "Must change password" is asked on the screen only, not checked by the database functions | Check it in every chat function, before anything else |
| 5 | GitHub Pages | No security headers, and the address is shared with the account's other pages | A web address of its own, with a host that can send headers. It is already suggested for the hand-over |
| 6 | `mobile/` | The login is kept in the library's default storage, and Android's automatic backup isn't turned off | Keep the login in the phone's key store, and turn that backup off |

Also open since the December security check: two-step login for admins.

## Traps when adding the chat permissions

They are in section 4 of [../chat.md](../chat.md): five places that must change together, or a test fails or a permission silently says no.

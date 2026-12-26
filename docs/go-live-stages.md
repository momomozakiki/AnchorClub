# Going live: safety fixes, two-step login, chat

Takes the live club from database step **020** to **025**, and the website from commit `62c491e` to stages 7, 8 and 12 to 16.
Rehearsed on 26 December 2026 on a throwaway copy with fake members: `supabase/tests/rehearse_golive_stages.sh`, 38 of 38 checks.
**Done on 26 December 2026** on anchorclub-sg, after the owner's yes, in this order. After every step the live database was the same as the rehearsed
copy (functions, columns, row rules, triggers, rights), each file's lines said `OK`, and no row of the members' data or logins had changed.
The files were fetched by the database itself from this repository, by their exact commit, and run only when their fingerprint was the tested one.
The website followed with the merge of pull request 38. **Left for the owner:** the two settings of step 7, and a first look at the staff pages.

**The backup** is inside the live project, in the closed schema `backup_2026_12_26_before_021`: every table as it was before 021, and the logins. It holds
members' details, so remove it when nobody needs it any more: `drop schema backup_2026_12_26_before_021 cascade;`

**The copy is like the live one:** on 26 December 2026 the live database (only read) had the same functions, columns, row rules, triggers, rights,
permissions and switches as the copy at step 020. Two differences, both harmless: Supabase's own function `rls_auto_enable`, and the list of
permission groups, which step 023 changes by itself.

## The order

```
 back up ──► 021 ──► 022 ──► 023 ──► 024 ──► 025 ──► two functions ──► two settings ──► merge into main ──► look at it
             each one: run the file, read its last lines, go on only when every line says OK
```

| # | Step | Run | The check | The way back |
|---|---|---|---|---|
| 0 | Back up | Copy every table with its rows, and the logins, into a closed schema. Never into this repository | The number of rows is the same | - |
| 1 | [Safety fixes](safety-fixes.md) | `supabase/migrations/021_safety_fixes.sql` | 4 lines `OK` | `supabase/undo/021_safety_fixes.sql` |
| 2 | [Two-step login](two-step-login.md) | `supabase/migrations/022_two_step_login.sql` | 6 lines `OK` | `supabase/undo/022_two_step_login.sql` |
| 3 | [Chat](chat-server.md) | `supabase/migrations/023_chat.sql` | 5 lines `OK` | `supabase/undo/023_chat.sql` |
| 4 | [Care and control](chat-care.md) | `supabase/migrations/024_chat_care.sql` | 5 lines `OK` | `supabase/undo/024_chat_care.sql` |
| 5 | [Alerts](chat-alerts.md) | `supabase/migrations/025_chat_alerts.sql` | 6 lines `OK`, "not set up yet" is right | `supabase/undo/025_chat_alerts.sql` |
| 6 | Two functions | Edge Functions: publish `admin-reset-password` again ("Verify JWT" on), and the new `chat-alert` ("Verify JWT" **off**) | Both are listed as active. Reset the password of one TEST member | Publish the file of commit `62c491e` again; delete `chat-alert` |
| 7 | Two settings, only in Supabase's own pages | Authentication > Multi-Factor: **TOTP** enabled. Realtime > Settings: **Allow public access** off | They show so | Set them back |
| 8 | Website | Merge the pull request into `main`. It publishes to GitHub Pages and to the Cloudflare test address | Both runs are green; the site opens; staff see **Chat** in the menu, and **Two-step login** on their Profile page | Revert the merge on GitHub. The website of before works with the new database |

Where: Supabase, project **anchorclub-sg** > SQL Editor > paste the whole file > **Run**. Each file is safe to run again. If one fails, nothing of it stays.
**Go back in the opposite order:** 025, 024, 023, 022, 021. The website can stay: it hides what isn't there.
**To only stop something:** turn off its switch under **Settings > Features**: Two-step login for staff, Chat, Chat alerts.

Never run the files in `supabase/go-live/` for this. Number 1 deletes accounts.

## What people notice

| After | Notice |
|---|---|
| Every step | The website and the app of before go on working. Every question and the most used changes of the live website were tried after each step and after the ways back |
| 021 | A member with a temporary password can't move points until they chose their own |
| 022 | Nothing, until somebody sets up two-step login. **Nobody is locked out:** it starts only for who sets it up |
| 023 to 025 | Nothing: chat needs the new app |
| The website | Staff see a Chat page, and two-step login on their Profile page |

## After it

1. Set up two-step login on your own Profile page, and keep the recovery codes away from the phone.
2. **Chat > Settings:** read the chat rules, and write whom members ask.
3. Ask for the new app (0.12.0) when you want to try chat on two phones.
4. For alerts: the [Firebase steps](chat-alerts.md#what-you-do). Best before the app is built, so that it needs building only once.

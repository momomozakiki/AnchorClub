# Going live: the phone app page, chat's files and voice, club chat, account deletion

Takes the live club from database step **025** to **032**, and the website from commit `3db4cab` to stages 10, 11 and 17 to 23.
Rehearsed on 26 December 2026 on a throwaway copy with fake members: `supabase/tests/rehearse_golive_chat_files.sh`, 57 of 57 checks.
**Done on 26 December 2026** on anchorclub-sg, after the owner's yes, in this order. Before the first step the live database was the same as the
rehearsed copy at step 025, and after every step the same as the copy at that step: functions, columns, row rules, storage rules, triggers, and what members
and visitors may do. Each file's lines said `OK`, and no row of the members' data or logins had changed. The files were fetched by the database itself from
this repository, by their exact commit, and run only when their fingerprint was the tested one. The website followed with the merge of pull request 40.
One difference, there before and harmless: on the live project the server's own key has wider rights on tables, as Supabase gave them to older projects.
**Left for the owner:** a first look at the staff pages, logged in.

**The backup** is inside the live project, in the closed schema `backup_2026_12_26_before_026`: every table as it was before 026, and the logins. It holds
members' details, so remove it when nobody needs it any more: `drop schema backup_2026_12_26_before_026 cascade;`

## The order

```
 back up ──► 026 ──► 027 ──► 028 ──► 029 ──► 030 ──► 031 ──► 032 ──► one function ──► merge into main ──► look at it
             each one: run the file, read its last lines, go on only when every line says OK
```

| # | Step | Run | The check | The way back |
|---|---|---|---|---|
| 0 | Back up | Copy every table with its rows, and the logins, into a closed schema. Never into this repository | The number of rows is the same | - |
| 1 | [Phone app page](first-member-app.md) | `supabase/migrations/026_phone_app.sql` | 3 lines `OK` | `supabase/undo/026_phone_app.sql` |
| 2 | [Trial group](chat-trial.md) | `supabase/migrations/027_chat_trial.sql` | 3 lines `OK`, the group is off | `supabase/undo/027_chat_trial.sql` |
| 3 | [Photos and documents](chat-files.md) | `supabase/migrations/028_chat_files.sql` | 5 lines `OK`. Storage shows `chat-files`, not public | Empty and delete `chat-files` under Storage, then `supabase/undo/028_chat_files.sql` |
| 4 | [Voice messages](chat-voice.md) | `supabase/migrations/029_chat_voice.sql` | 4 lines `OK` | `supabase/undo/029_chat_voice.sql` |
| 5 | [Club chat](chat-direct.md) | `supabase/migrations/030_chat_direct.sql` | 5 lines `OK` | `supabase/undo/030_chat_direct.sql` |
| 6 | [Editing, names, pin](chat-more.md) | `supabase/migrations/031_chat_more.sql` | 6 lines `OK` | `supabase/undo/031_chat_more.sql` |
| 7 | [Asking for deletion](close-account.md) | `supabase/migrations/032_close_account.sql` | 4 lines `OK` | `supabase/undo/032_close_account.sql` |
| 8 | One function | Edge Functions: publish `chat-alert` again ("Verify JWT" **off**). It only adds what iPhones need | It is listed as active | Publish the file of commit `3db4cab` again |
| 9 | Website | Merge the pull request into `main`. It publishes to Cloudflare, the website's address since 27 December 2026, and to GitHub Pages, which sends visitors on to it | Both runs are green; the site opens; staff see **Phone app** under Settings; `#delete-account` opens without a login | Revert the merge on GitHub. The website of before works with the new database |

Where: Supabase, project **anchorclub-sg** > SQL Editor > paste the whole file > **Run**. Each file is safe to run again. If one fails, nothing of it stays.
**Go back in the opposite order:** the website first, then 032, 031, 030, 029, 028, 027, 026.
**To only stop something:** turn off its switch under **Settings > Features**.

Never run the files in `supabase/go-live/` for this. Number 1 deletes accounts.

## What people notice

| After | Notice |
|---|---|
| Every step | The website and the app of before go on working. The website's questions and changes, and writing in a group with the app of before, were tried after each step |
| The website | Staff see **Phone app** in Settings, more under **Chat > Settings**, and new switches. Members see "Delete my account" on their Profile page |
| Chat | Nothing until members have the new app. No app was given out yet that has chat |

All eight new switches start on. The trial group starts off.

## After it

1. **Before members get the app:** turn on chat's trial group and add about 5 members ([how](chat-trial.md#what-you-do)).
2. Try the test app 0.19.0, built on 26 December 2026, on two phones. It has everything of stages 3 to 23 in it. Members get one with the club's own key
   ([how](first-member-app.md#the-version-for-members-on-the-pc)).
3. The rest is under [For the owner](roadmap.md#for-the-owner).

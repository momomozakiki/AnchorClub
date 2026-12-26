# Going live: switches, companies, rewards, introductions

Takes the live club from database step **016** to **020** and the website from commit `2d97860` to the new look with these features.
Rehearsed on 26 December 2026 on throwaway copies with fake members: `supabase/tests/rehearse_golive_features.sh`.

**Done on 26 December 2026** on anchorclub-sg, in this order. The live database matched the rehearsed copy before the first step and after every step
(functions, tables, rules and rights), each file's lines said `OK`, and the three accounts and all their data were the same before and after.
The website followed with the merge of pull request 37.

**The backup** is inside the live project, in the closed schema `backup_2026_12_26`: every table as it was before 017, and the logins. The website and the
app can't read it. It holds members' details, so remove it when nobody needs it any more: `drop schema backup_2026_12_26 cascade;`

## The order

```
 back up ──► 017 ──► 018 ──► 019 ──► 020 ──► merge into main ──► website publishes itself ──► look at it
             each one: run the file, read its last lines, go on only when every line says OK
```

| # | Step | Run | The check | The way back |
|---|---|---|---|---|
| 0 | Back up | Copy every table with its rows, and the logins, into a closed schema. Never into this repository | The number of rows is the same as on the live project | - |
| 1 | Switches | `supabase/migrations/017_feature_switches.sql` | 6 lines `OK` | `supabase/undo/017_feature_switches.sql` |
| 2 | Companies | `supabase/migrations/018_member_companies.sql` | 4 lines `OK` | `supabase/undo/018_member_companies.sql` |
| 3 | Rewards | `supabase/migrations/019_club_rewards.sql` | 6 lines `OK` | `supabase/undo/019_club_rewards.sql` |
| 4 | Introductions, deals | `supabase/migrations/020_introductions_deals.sql` | 5 lines `OK` | `supabase/undo/020_introductions_deals.sql` |
| 5 | Website | Merge the pull request into `main` | GitHub, Actions, "Deploy to GitHub Pages" is green; the site opens; the menu shows Companies and introductions, and Rewards and offers after login | Revert the merge on GitHub. The website of before goes on working with the new database |

Where: Supabase, project **anchorclub-sg** > SQL Editor > paste the whole file > **Run**. Each file is safe to run again. If one fails, nothing of it stays.
**Go back in the opposite order:** 020, 019, 018, 017. The undo files keep what members typed in closed tables. The website can stay as it is: it hides what isn't there.

Never run the files in `supabase/go-live/` for this. Number 1 deletes accounts.

## What people notice between the steps

Every call of the website of before and of app 0.3.1 was tried after each step and after each way back.

| After | Website of before, app 0.3.1 |
|---|---|
| 017, 018, 020 | Nothing changes |
| 019 | Everything works, with one difference: a top-up from the member list needs one of the club's reasons, typed exactly. The message lists them. A top-up by QR works as before. **Pause all transfers** in the app starts working |

App 0.3.1 goes on working with the finished database. It doesn't show the new features: those need app 0.7.0.

## After it

1. **Settings > Features** shows eight switches, all on. Turn off what should wait.
2. Add the first rewards under **Rewards and offers**, and the reasons under **Settings > Reasons for giving points**. The app starts without rewards.
3. Try one introduction between two TEST members, on two browsers: ask, yes, yes, record a deal, confirm.

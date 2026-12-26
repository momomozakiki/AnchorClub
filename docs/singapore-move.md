# Moving the database to Singapore

> **The move is done, 26 December 2026. Never copy from the old project again:** steps 3 to 5 would replace everything saved in Singapore since.

Supabase can't change a project's region, so the accounts are copied into a new project. The old one stays as it is, as the way back.

| | Project | Region |
|---|---|---|
| Old, kept as the way back | `eeqctpkymuyeldxgiedi` | Ireland |
| New, used by the website since 26 December 2026 | `andtpmncxiasfsxetgwi` (anchorclub-sg) | Singapore |

**Never part of this move:** anything in `supabase/go-live/`. Step 1 there **deletes every account but two**.

## The steps

Each file in [`supabase/singapore/`](../supabase/singapore) is pasted whole into the SQL Editor of the project named here. Every step is all or nothing.

| # | File | Project | What it does |
|---|---|---|---|
| 1 | `1_load_structure.sql` | new | Builds the tables, rules and functions, up to database step 016 |
| 2 | `2_check_structure.sql` | new | Only reads. Every row must say OK |
| 3 | `3_prepare_new.sql` | new | Gets the copy ready and shows a fingerprint |
| 4 | `4_open_old.sql` | **old** | Way A only: adds one temporary function, with the fingerprint from step 3 in it |
| 5 | `5_copy_new.sql` | new | Copies the accounts |
| 6 | `6_compare_both.sql` | both | Only reads. The two results must be the same, except the last line (015 and 016) |
| 7 | `7_close_old.sql` | **old** | Way A only: removes the temporary function. Do it right after step 6 |
| 8 | `8_tidy_new.sql` | new | After the last copy: removes the copy tools |
| 9 | `9_protect_new_tables.sql` | new | Any time after step 1: turns row rules on by itself for tables added later, as the old project does |

**Copied:** logins with their password hashes, members, roles, Earth Card IDs, points and their history, PINs, promo codes and uses, news, the WhatsApp
number, permissions and the change log. **Not copied:** open logins, so everybody logs in again with their old password, and the private copy
`backup_2026_12_19`, if go-live 1 was ever run.

### Two ways to copy

The password hashes go straight from one database to the other in both. Nothing is installed on a computer.

| | Way A: a one-time key (steps 4 and 7) | Way B: the old database password |
|---|---|---|
| Added to the old project | One function, for up to an hour | Nothing |
| Typed by the owner | No password | The old project's database password, inside a query |
| Who could read the logins | Only somebody with the key: 64 random characters that never leave the new database. Everyone else gets "Not allowed" | Whoever gets that password can read **and change** everything in the old project, until it is reset |
| Afterwards | Step 7 removes it | Reset the password, delete the query from the SQL Editor |

For way B: in the old project, reset the database password (letters and digits only), then press **Connect** and copy the **Session pooler** address.
In the new project's SQL Editor, run the way B line of step 5 with that address and password. Don't save the query. Then reset the password again.
The website and the app don't use this password.

### Copying again (only before the switch)

Members can go on using the old project after a trial copy. To bring the new one up to date, run steps 3 to 7 again: it **replaces** everything in the
new project, tests included. It stops if somebody has registered only there.

### What has been run

26 December 2026, on the owner's yes, way A:

| Step | Result |
|---|---|
| 1, 2 | Loaded from commit `7384939`. All ten checks OK |
| 3, 4, 5 | 3 logins, 3 members (2 admins), 0 points copied. Step 3 ran without the way B part |
| 6 | Every line about members, rights and settings is the same. 13 functions differed only in their comments, which step 6 now ignores. The old project alone had the helper of step 9 |
| 7 | The temporary function is gone from the old project |
| 8 | Done after the owner's first login: the copy tools are gone |
| 9 | On in the new project |
| Settings | Confirm email off and minimum password length 8, set by the owner |
| `admin-reset-password` | Deployed to the new project with Verify JWT on (version 1). Not tried yet |

| Switch of the website | On the owner's word, 26 December 2026, without a separate test first: pull request 35, commit `2d97860`. No second copy was needed, as nothing had changed in Ireland since the first. The version before it is `42f716d` |

The owner logged in on the live website: works. Not done yet: a real password reset, and a phone app that uses Singapore. `feat/app-redesign` still names Ireland in
`.env.production` until `main` is merged into it (tried: no conflict).

### The phone app

App 0.3.1+4 on the branch `claude/singapore-database-move-0zwudt` uses Singapore. Build it on the computer that built the earlier versions, so that
it has the same signature and installs over the app on the phone. In Windows PowerShell, in the repository's folder:

```powershell
git fetch origin
git worktree add ..\anchorclub-singapore origin/claude/singapore-database-move-0zwudt
cd ..\anchorclub-singapore\mobile
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_apk.ps1
```

Without that computer, the workflow **Test APK** (`.github/workflows/test-apk.yml`) builds the same version on GitHub. It has another signature,
so the old app must be removed from the phone first.

The commands above make a second folder, so work in the first one isn't touched. The file to install is `dist\anchorclub-android.apk`. If the phone refuses it because of
another signature, remove the old app first: that only logs you out, as the app keeps nothing else on the phone.

## Set by hand in the new project

- [ ] **Authentication > Sign In / Providers > Email:** Confirm email **off**, minimum password length **8**.
- [ ] **Authentication > URL Configuration:** Site URL as in the old project.
- [ ] **Edge Functions:** deploy `admin-reset-password` from `supabase/functions/admin-reset-password/index.ts`, with **Verify JWT on**. Supabase gives it its key.
- [ ] **Anything else** changed by hand under Authentication in the old project. The repository can't show that: open the two side by side.
- Nothing to set for file storage, live signals, scheduled jobs or extensions: AnchorClub uses none.

## Where the address is

| Place | What to change |
|---|---|
| `.env.production` | `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` (the publishable key). The website **and** `mobile/scripts/build_apk.ps1` read them from here |
| Cloudflare, in `main` since pull request 36 | `public/_headers` (twice in one line) and `tests/liveBuild.test.ts`. Its check stops the publish if they don't match |
| Phones | A new app version, built after the change. An app installed before it goes on using the **old** project |

`docs/reviews/security-check-2026-12.md` names the old project too. That is history: leave it.

## Test a login without touching the live website

The simplest way is one file: a copy of the website that uses the new project, with a red **TEST COPY** bar. It opens on a computer with a double
click, is not published, and leaves the live website, the app and the old project alone. The publishable key is under
**Project Settings > API Keys** of the new project. It is public, unlike the secret key.

```bash
npm ci
node scripts/build-test-copy.mjs Singapore https://andtpmncxiasfsxetgwi.supabase.co sb_publishable_... AnchorClub-Singapore-TEST.html
```

The script stops if the live project's address, demo logins or a secret key are in the file.

1. [ ] Log in with your old password. **Clients** shows all members with the right Card IDs.
2. [ ] In a private window, open the file again and join as a made-up person. WhatsApp opens: close it.
3. [ ] In the first window, approve that person. In the private window, log in as them.
4. [ ] Reset that person's password, log in with the temporary one and choose a new one.
5. [ ] Top up that person with your points PIN. A PIN can only be set in the phone app, so without one leave this for the test version of the app.
6. [ ] **Clean up:** take the points back (Supabase refuses to delete somebody who has points), then delete the person in the new project under
   **Authentication > Users**. A last copy stops while an account exists only there.

The file was tried in a simulated page against a local copy of Supabase: wrong password, login, joining, approving, top-up and the clean-up. It can't show a real
browser, the real project or the password reset. The YouTube player may show an error in it, because the file has no web address.

## The switch, only when the owner says so

1. Test first as above, then once more with the new address: old password, new sign-up, approval, a password reset, a top-up. Remove test sign-ups.
2. Ask everybody to stop for a few minutes. In the old project, turn off **Allow new users to sign up**.
3. If step 6 shows a difference, copy again (steps 3 to 7).
4. Change `.env.production`, publish the website, build and install the new app.
5. Everybody logs in again and removes the old app. Run step 8.
6. After a quiet week, pause the old project in its settings: see [Pausing the old project](#pausing-the-old-project).

## Pausing the old project

1. **Is it quiet?** In the **old** project (Ireland, `eeqctpkymuyeldxgiedi`): SQL Editor > paste > **Run**. It only reads.

   ```sql
   select max(greatest(last_sign_in_at, (select max(coalesce(refreshed_at at time zone 'utc', created_at)) from auth.sessions))) as last_used,
     now() - interval '7 days' > max(greatest(last_sign_in_at, (select max(coalesce(refreshed_at at time zone 'utc', created_at)) from auth.sessions))) as quiet_for_a_week
   from auth.users;
   ```

   On 26 December 2026 it was last used on 25 December, 14:46 UTC, before the switch. So the week ends on 1 January 2027, if nobody opens an old app.
2. `quiet_for_a_week` is `true`: **Project Settings > General > Pause project**. Nothing is deleted, and it can be resumed for up to 1 year.
3. `false`: somebody still uses an old app (0.3.x). Give them the new one first.

**Which project?** The live one is `anchorclub-sg` (`andtpmncxiasfsxetgwi`). Look at the name twice before you press Pause.

## The way back

- **Before the switch:** nothing live has changed. Stop at any step. If way A was used, run step 7.
- **After it:** put the two old lines back in `.env.production`, publish, install the app built from them, and turn sign-ups on again in the old project.
  Anything saved in Singapore since the switch is not in Ireland.
- A paused free project can be [resumed for up to 1 year](https://supabase.com/docs/guides/platform/free-project-pausing).

## Tested, and not tested

`supabase/tests/run_singapore_move_tests.sh` rehearses all of it between two throwaway databases with made-up members, on Supabase's own database,
login and API programs: both ways to copy, a copy that breaks halfway, old passwords, a new sign-up, points, promo codes and the rights a password reset needs.

**It can't show:** that the Singapore project can reach the Ireland one, what was changed by hand in the live project, the Edge Function on the real
service, or an app on a real phone. Step 6 and the tests before the switch show those.

## Does anything have to come first?

No. The database step that isn't live yet (016) comes with the new project, so it doesn't have to run on the old one. The safety fixes and two-step login
can be done afterwards, once, on the new project. If somebody turns on two-step login before the move, the copy stops and says so.

## Cost, handing over, and members' data

- **Cost:** none so far. The free plan allows [2 active projects a person](https://supabase.com/docs/guides/platform/billing-on-supabase), and the old and the new one use
  both. Paused ones don't count. It has no automatic backups. The paid plan stays planned for the first member version ([roadmap](roadmap.md)).
- **Handing it to the client later:** Supabase can [transfer the project](https://supabase.com/docs/guides/platform/project-transfer/what-changes) to the client's organisation. The address, keys,
  members and region stay the same, so neither the data nor the app has to move again.
- **Members' data:** while the project is in the developer's account, the developer holds members' data for the club. Singapore's regulator calls that a
  [data intermediary](https://www.pdpc.gov.sg/the-distinction-between-organisations-and-data-intermediaries-and-why-it-matters): protect the data, don't keep it longer than needed, use it only for the club, and tell the club quickly
  about a leak. Agree this with the client in writing, and let a lawyer check it.

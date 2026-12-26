# AnchorClub roadmap

**The only place that holds the order of the work.** Last changed 26 December 2026. Rules and details stay in their own files, and this page
links to them. If another file gives a different order, this one wins.

- **Do next:** [stage 1](#stage-1-start-what-takes-time) and [stage 2](#stage-2-find-out-what-is-live-and-catch-up). They can run at the same time.
- **You** means the owner. Building a stage starts only when the owner asks for it.
- **Item numbers** (1 to 71) are listed under [Every item](#every-item).
- **Google Play and every fee:** [google-play/](google-play/README.md).

## The order at a glance

| Stage | Waits for | State |
|---|---|---|
| [1. Start what takes time](#stage-1-start-what-takes-time) | Nothing | Not started |
| [2. Find out what is live, and catch up](#stage-2-find-out-what-is-live-and-catch-up) | Nothing | Not started |
| [3. Finish the new look and merge it](#stage-3-finish-the-new-look-and-merge-it) | 2 | App 0.3.0 is built. No phone test is written down |
| [4. Safety fixes](#stage-4-safety-fixes) | 2, 3 | Not started |
| [5. Two-step login for admins](#stage-5-two-step-login-for-admins) | 2, 3, 4 | Not started |
| [6. Move the database to Singapore](#stage-6-move-the-database-to-singapore) | 1 (owner chosen), 2, 4, 5 | Not started |
| [7. Own web address, new website host, email](#stage-7-own-web-address-new-website-host-email) | 1, 6 | Cloudflare is prepared on its own branch, not connected. The rest is not started |
| [8. First member version, as an APK, without chat](#stage-8-first-member-version-as-an-apk-without-chat) | 4 to 7, lawyer's answer, privacy notice | Not started |
| [9. Google Play](#stage-9-google-play) | 8. Runs beside 10 and 11 | Not started |
| [10. Chat on the server](#stage-10-chat-on-the-server) | 6 | Not started |
| [11. Chat's store on the phone](#stage-11-chats-store-on-the-phone) | 10 | Not started |
| [12. Chat screens](#stage-12-chat-screens) | 11 | Not started |
| [13. Care and control](#stage-13-care-and-control) | 12 | Not started |
| [14. Alerts](#stage-14-alerts) | 12 | Not started |
| [15. Chat opens to Android members](#stage-15-chat-opens-to-android-members) | 7, 8, 10 to 14, adviser's answer | Not started |
| [16. iPhone app](#stage-16-iphone-app) | 8, 14, 15 | Not started |
| [17. Photos and documents](#stage-17-photos-and-documents) | 15 | Not started |
| [18. Voice messages](#stage-18-voice-messages) | 16, 17 | Not started |
| [19. Club chat and one to one](#stage-19-club-chat-and-one-to-one) | 15, owner's answer | Not started |
| [20. Edit, mentions, pinned message](#stage-20-edit-mentions-pinned-message) | 15 | Not started |

Why the order changed: chat was planned in 3 large stages. They mixed words, files and voice, and left out going live, the
signing key and the move to Singapore.

## The stages

**In it** = item numbers. **First** = what must be finished before. **You** = what only the owner can do. **Proof** = the check that ends the stage.

### Part A: A sound base
#### Stage 1: Start what takes time
- **Goal:** outside waits run while we build. **In it:** 1 to 6. **First:** nothing.
- **You:** pick the owner of the accounts; send the questions to the lawyer; ask for the D-U-N-S number if a company owns them.
- **Proof:** each request has a date and an answer in the [table below](#things-with-waiting-time).
- **Why here:** these are the only things we can't speed up.

#### Stage 2: Find out what is live, and catch up
- **Goal:** the live database matches the published website. **In it:** 7 to 11, 63, 64. **First:** nothing.
- **You:** paste the check into Supabase; approve each step; set your points PIN; turn the sign-up alert on or drop it.
- **Careful:** go-live 1 deletes every account but two. Skip it if any real member has joined.
- **Proof:** [the check](#check-what-is-live) shows 009 to 016 present; one test password reset works.
- **Why here:** the published website needs 015. `016` can run before the merge, because the website never changes a name.

#### Stage 3: Finish the new look and merge it
- **Goal:** one main line of work again. **In it:** 12 to 17. **First:** 2.
- **You:** test 0.3.0 on two phones; say yes to the merge, PR #34, PR #17 and the logo.
- **Proof:** one top up and one payment work between two phones; the live site looks the same, except the logo if you chose it.
- **Why here:** every later stage would otherwise build on an unmerged branch.

#### Stage 4: Safety fixes
- **Goal:** weak points 2, 3, 4 and 6 are closed. **In it:** 18 to 21, database step 017. **First:** 2, 3.
- **You:** approve 017.
- **Proof:** a test for each; website Log out leaves the phone logged in; a reset member can't use points before choosing a new password.
- **Why here:** they protect points too, so they shouldn't wait for chat.

#### Stage 5: Two-step login for admins
- **Goal:** a stolen admin password isn't enough. **In it:** 22. **First:** 2, 3, 4.
- **You:** set it up on your own phone; keep the recovery way safe.
- **Proof:** the database, not only the screen, refuses an admin without the second step.
- **Why here:** it is the only High finding. It changes the same logins as 4, so it follows 4.

#### Stage 6: Move the database to Singapore
- **Goal:** the final home, in the right owner's name. **In it:** 23, 65. **First:** 1 (owner), 2, 4, 5.
- **You:** create the project; choose a quiet hour; decide on the old copy of removed logins. Everyone logs in again.
- **A move does not copy these, so we set them again:** the password-reset function, all login settings (Confirm email off,
  8 letters at least, site address), keys and live-signal settings. The website and the app also get the new address.
- **If Cloudflare is already connected** (stage 7), change the database address in `public/_headers` too. Its check stops the publish if they don't match.
- **Proof:** same member count; the points check adds up; an old password, a **new sign-up**, a reset and one admin's
  two-step login all work. Then save a copy of the old project and pause it.
- **Why here:** the app has the address built in. After release, every member would need a new app.
- **Prepared:** [singapore-move.md](singapore-move.md) has the tested steps, the settings, the switch and the way back. Go-live 1 is never part of it.

#### Stage 7: Own web address, new website host, email
- **Goal:** weak point 5 is closed. **In it:** 24 to 26, 61. **First:** 1, 6.
- **Ready:** the Cloudflare setup, the security headers and a check before each publish, on the branch
  `claude/cloudflare-hosting-vgojgp`. Steps: [its guide](https://github.com/momomozakiki/AnchorClub/blob/claude/cloudflare-hosting-vgojgp/docs/cloudflare-hosting.md). When that branch is merged, link the file here instead.
- **Can be done earlier:** parts A and B of the guide (connect, then test). **Careful:** the test address uses the real
  database, so anything saved there is really saved. Part C, the switch-over, waits for this stage.
- **You:** buy or name the domain; say yes to Cloudflare as the host (free, and it can send the headers).
- **Before you buy the domain:** check that its nameservers (the setting that says who runs the address) can be moved to
  Cloudflare. The prepared setup needs that. If they can't, the guide names another Cloudflare product that works.
- **Proof:** the site and its headers show on the new address; a real confirmation email arrives.
- **Why here:** the app download and the privacy page need a lasting address.

### Part B: Members get the app
#### Stage 8: First member version, as an APK, without chat
- **Goal:** Android members use points, News and Offers. **In it:** 27 to 29, 56, 62. **First:** 4 to 7, and answers to 2 and 5.
- **You:** keep two copies of the signing key; pick about 5 people to try it first; say yes to the paid database plan.
- **Proof:** one backup is put back on a test copy and the points add up; a second version installs over the first and
  stays logged in; it installs by file on a normal phone in Singapore.
- **Why here:** changing the key later means removing the app, and with chat that would erase chats.
- **iPhone members** have only the website until stage 16.

#### Stage 9: Google Play
- **Goal:** updates arrive by themselves. **In it:** 30, 31. **First:** 8. Its waiting time runs beside 10 and 11.
- **You:** open the account (US$25), fill in the forms, find 12 testers if it is a personal account.
- **Proof:** a phone with the APK version updates from Google Play without removing the app.
- **Why here:** passing is easier before chat. **It doesn't block chat:** if Google is slow, chat goes out by APK.

### Part C: Chat, words only
#### Stage 10: Chat on the server
- **Goal:** the server passes words on safely, on a test project. **In it:** 32 to 35, 66. **First:** 6.
- **You:** allow a free test project, in its own free organisation once the live one is paid.
- **Proof:** a test for R1 to R4, R7, the server's half of R5 and R6, and each server guard; an unticked permission is refused.
- **Why here:** the phone needs something real to talk to.

#### Stage 11: Chat's store on the phone
- **Goal:** no message is lost or doubled on a phone. **In it:** 36, 37. **First:** 10. **You:** answer 37.
- **Proof:** app killed at every step of P1 to P3 and P8 on a real phone; an upgrade to a made-up version 2 keeps everything;
  R12; a kind it doesn't know shows "Update the app to see this".
- **Why here:** the server drops a message once the phone has it, so saving must be proven before any screen.

#### Stage 12: Chat screens
- **Goal:** testers can chat as in the mockup. **In it:** 38 to 40, 67, first drawing the person page. **First:** 11.
- **You:** try it; decide on "helper".
- **Proof:** the mockup's first-version screens work, except report, pause and reports; a tap on a person shows the registered
  name; R6's notice, R10 and R11; the speed goals on a mid-range phone.
- **Why here:** screens on a proven store. For testers only.

#### Stage 13: Care and control
- **Goal:** staff can handle trouble. **In it:** 41, 42, 68. **First:** 12. **You:** name who handles reports, and the contact.
- **Proof:** the report, pause and reports screens work; a report about an admin reaches only a Super Admin; a stopped
  member can't write.
- **Why here:** split from the screens because it is large. No member may join before it exists.

#### Stage 14: Alerts
- **Goal:** members notice a message. **In it:** 43, Android first. **First:** 12.
- **You:** a Firebase project. It is free, and no waiting time is stated.
- **Proof:** a closed app shows "New message", without words, in under a minute.
- **Why here:** without alerts chat looks silent, and words are dropped after 30 days. Useful to testers only.

#### Stage 15: Chat opens to Android members
- **Goal:** the first real chat. **In it:** 69, and the new bar and Top up tile together (39).
- **First:** 7, 8, 10 to 14, answer to 4. If the app is on Google Play, update its forms first.
- **You:** approve the live database steps; one trial group for 2 weeks, then everyone.
- **Proof:** a backup exists before the live steps; all six weak points closed; every guard in section 11 passes for words;
  the trial group loses no message.
- **Why here:** a release is its own step, so it can be stopped. iPhone members aren't in chat yet.

### Part D: iPhone, files, voice
#### Stage 16: iPhone app
- **Goal:** iPhone members join. **In it:** 44, 70. **First:** 8, 14, 15.
- **You:** an Apple account (US$99 a year), an iPhone to test on, and a Mac or a paid build service.
- **Proof:** the tests of 11 and 14 pass on an iPhone, also with the screen locked; phone backup leaves the chat folder out.
- **Why here:** voice must be tested between Android and iPhone.

#### Stage 17: Photos and documents
- **Goal:** files, one copy on each phone. **In it:** 45, 46, group pictures. **First:** 15. **You:** answer 46.
- **Proof:** six chats bring one file, one copy; P4 to P7, R5, R8 and R9 by test; full removal reaches every online phone; an
  upgrade from every released version keeps all chats.
- **Why here:** voice is a kind of file, so files come first.

#### Stage 18: Voice messages
- **Goal:** voice up to 2 minutes. **In it:** 47, 48, 71. **First:** 16, 17. **You:** answer 48; listen to the sound.
- **Proof:** a call at every second of a recording; plays both ways between Android and iPhone, also from the middle; the
  same upgrade test as 17.
- **Why here:** split from files, as its risks are different (microphone, calls). As planned, it needs the iPhone stage and its cost.

### Part E: More chat
#### Stage 19: Club chat and one to one
- **Goal:** a member can write to the club. **In it:** 49. **First:** 15. **You:** may staff phones keep these chats after a person leaves staff?
- **Proof:** the member is told that all staff receive it; an unticked box is refused by the database.
- **Why here:** it needs your answer, and groups should run well first.

#### Stage 20: Edit, mentions, pinned message
- **Goal:** comfort. **In it:** 50. **First:** 15. **You:** nothing.
- **Proof:** an edit reaches a phone that was away; the same upgrade test as 17.
- **Why here:** nice to have, so last.

## Things with waiting time

Start these in stage 1. Write the date and the answer here. Waiting times are from official pages, read on 25 December 2026.

| What | How long | Blocks | Asked on | Answer |
|---|---|---|---|---|
| Who owns the accounts: you, the client or a company | your decision | 6, 7, 9, 16 | | |
| D-U-N-S number, only for a company | Google says [up to 30 days](https://support.google.com/googleplay/android-developer/answer/13628312), Apple [up to 5 business days](https://developer.apple.com/help/account/membership/D-U-N-S/) | 9, 16 | | |
| Lawyer: may members send points to each other? ([why](points-transfers.md#legal-point-malaysia)) | not known | 8 | | |
| Lawyer: may points be paid for with money? | not known | selling top-ups | | |
| Adviser: privacy notice | not known | 8 | | |
| Adviser: chat kept on phones, recorded voices, illegal content, in Singapore and Malaysia | not known | 15 | | |
| Google Play: test with 12 people, only for a new personal account | [14 days in a row](https://support.google.com/googleplay/android-developer/answer/14151465) | 9 | | |
| Google Play review | [usually 7 days or less](https://support.google.com/googleplay/android-developer/answer/14151465) | 9 | | |
| Apple account | not stated | 16 | | |
| Firebase project, for alerts | no waiting time found | 14 | | |
| Supabase region | **decided:** Singapore. It [can't be changed later](https://supabase.com/docs/guides/troubleshooting/change-project-region-eWJo5Z) | 6 | 25 Dec 2026 | Singapore |

## Check what is live

For stage 2. The repository can't show which database steps were run on the live project. An earlier check confirmed 013, but not 014 or 015.

Supabase > SQL Editor > paste > **Run**. It only reads. Send the result to whoever works on stage 2.

```sql
with col(step, tbl, col, what) as (values
  ('006', 'profiles',         'must_change_password', 'Admin password reset'),
  ('008', 'profiles',         'member_no',            'Earth Card ID No.'),
  ('009', 'point_ledger',     'id',                   'Point transfers'),
  ('010', 'news_posts',       'id',                   'News'),
  ('011', 'password_resets',  null,                   'Security fixes'),
  ('012', 'profiles',         'nationality',          'Nationality'),
  ('013', 'profiles',         'is_super_admin',       'Super Admin and top-ups'),
  ('014', 'role_permissions', null,                   'Roles and permissions'),
  ('015', 'promo_codes',      'elements',             'Element is the tier'),
  ('016', 'profiles',         'display_name',         'Display name and card design'))
select step, what,
  case when exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = col.tbl
                      and (col.col is null or c.column_name = col.col))
       then 'yes' else 'NO' end as is_live
from col
union all
select 'go-live 1', 'Other accounts removed (copy kept)',
  case when exists (select 1 from information_schema.schemata where schema_name = 'backup_2026_12_19')
       then 'yes' else 'NO, or the copy was deleted' end
order by 1;
```

If 014 says `yes`, run this too. It shows whether go-live 2 was run (somebody has `is_developer`) and whether the "testing" admin is still there:

```sql
select lpad(member_no::text, 8, '0') as card_id, name, is_developer, is_super_admin, is_admin, status::text
from public.profiles
where is_admin or is_super_admin or is_developer
order by member_no;
```

- Tested on 25 December 2026 on a throwaway local database: empty, before 015, before 016, and up to date. Never run on the live one.
- It can't see step 007, go-live 3 or the version of the `admin-reset-password` function. Test one password reset for those, and look for the
  codes WELCOME10, SILVER5 and GOLD25 on Admin > Promo codes.
- Run what is missing in the order in [topups.md](topups.md#going-live-owners-decision).
- **Next free database step: 017** (checked on every branch). Stage 4 uses it. Chat takes the next free number when it is built.

## Chat flows and rules, by stage

The flows and rules are in [chat.md](chat.md). A number is the stage that builds that part.

| Flow | Words | Care (13) | Files (17) | Voice (18) |
|---|---|---|---|---|
| F1 Open a group | 12, with a colour | | picture | |
| F2 Join | 12 | | | |
| F3 Send | 10, 12 | | kind, size, "never again" | length |
| F4 Receive | 10, 12 | | download | |
| F5 Delete | 12 | staff delete | pointer | unsent recording |
| F6 Report | | words | reported file | listen, one line |
| F7 Full removal | | | all of it | same rule |
| F8 Leave | 12 | | removals still arrive | |
| F9 Owner leaves | | 13 | | |
| F10 Not approved | | 13 | | |
| F11 Account closed | | words | files | recordings |
| F12 Close, pause | close: 12 | pause | | |
| F13 Log out | 12 | | | unsent recordings |
| F14 Phones | 12 | | "Save to phone" | |

| Rules in chat.md | Words | Files (17) |
|---|---|---|
| Saving, P1 to P8 | 11: P1 to P3 without files, P8 | P1 to P3 with files, P4 to P7 |
| Passing on, R1 to R12 | 10: R1 to R4, R7, the server's half of R5 and R6. 11: R12. 12: R6's notice, R10, R11 | R5 for files, R8, R9 |
| Security guards, section 11 | 10: on the server. 12: app lock, "Log out everywhere". 13: reports, stopping, staff misuse | file types, prints |

## Every item

- **State:** done (seen in the code), decided, suggested (not decided: ask the owner), open.
- **Source:** the line numbers are those at commit `e797513`, before this page was made. `security-check` is
  [reviews/security-check-2026-12.md](reviews/security-check-2026-12.md); `weak-points`, `decisions`, `checks`, `backup-later` and `other-apps` are in
  [chat/](chat/README.md). The two earlier plans (APK, mockup) are on the owner's computer, not in this repository.
- **new** = found while making this page.

### Done, checked in the code
| Item | Source | Seen in |
|---|---|---|
| QR transfers, PIN, limits | `points-transfers.md:7-33` | `009`, `mobile/lib/src/screens/` |
| Super Admin, top-up stock | `topups.md:7-34` | `013` |
| Roles, 28 permissions, five elements as tier | `roles-permissions.md:18-58` | `014`, `015` |
| Display name, card design | `roles-permissions.md:60-76` | `016`, app screens. **Not known to be live** |
| New app look, News, Offers, app logo | `mobile/CHANGELOG.md:5-35`, earlier mockup plan parts 1 and 2 | app 0.3.0+3 |
| One-command APK build | earlier APK plan | `mobile/scripts/build_apk.ps1` |
| Security findings M2, L1, L2 | `security-check-2026-12.md:72-112` | `011`, `016`. They count only once live |
| Chat design | `chat.md:38` | `docs/design/chat/mockup.html` |

### Not finished
| # | Item | Source | State | Depends on | Stage |
|---|---|---|---|---|---|
| 1 | Who owns the accounts: you, the client or a company | new; `backup-later.md:25` | open | you | 1 |
| 2 | Lawyer: member to member transfers | `points-transfers.md:35-39` | open | - | 1, blocks 8 |
| 3 | Lawyer: money for top-ups | `topups.md:66` | open | - | 1. Not done until answered |
| 4 | Adviser: chat, kept files, voices, illegal content | `chat.md:365` | open | - | 1, blocks 15 |
| 5 | Privacy notice is still marked "Template" | `README.md:200`, `security-check:137`, `src/ui/pages.tsx:961` | open | 2 | 1, blocks 8 |
| 6 | Go-live cost and handover plan: compare with this list | `README.md:3` | open | you | 1 |
| 7 | Which database steps are live | `topups.md:68-83`, `README.md:125-140` | open | - | 2 |
| 8 | Run what is missing of 014, 015, 016 and go-live 2 and 3. **Go-live 1 is optional: it deletes every account but two** | `topups.md:71-83`, `README.md:136-140` | open | 7 | 2 |
| 9 | Deploy the newest `admin-reset-password` | `topups.md:78`, `security-check:142` | open | 8 | 2 |
| 10 | Remove the "testing" admin | `security-check:55-57,134` | open | 7 | 2 |
| 11 | Password minimum 8 in Supabase | `security-check:124,135` | open | - | 2 |
| 12 | Test 0.3.0 on two phones | `points-transfers.md:45`, earlier mockup plan `:192,205` | open | 8 | 3 |
| 13 | `@source not "../docs"` before a merge | `chat.md:373-374` | open | - | 3 |
| 14 | Merge `feat/app-redesign`; close PR #34 | PR #34 | open | 12, 13 | 3 |
| 15 | PR #17, Earth Card drafts. The app has its own five designs now | PR #17 | open | you | 3 |
| 16 | New logo on the website (purple bolt today) | earlier mockup plan `:188`, `public/favicon.svg` | open | you | 3 |
| 17 | Pull requests don't run the unit tests | `.github/workflows/check.yml`, `tests/` | open, new | - | 3 |
| 18 | Weak point 2: website Log out ends every login | `weak-points.md:9` | open | - | 4 |
| 19 | Weak point 3: log registered and display name changes | `weak-points.md:10` | open, changed by `016` and D15 | 8 | 4 |
| 20 | Weak point 4: forced new password, in the app and the database | `weak-points.md:11` | open, wider | 9 | 4 |
| 21 | Weak point 6: login in the key store, Android backup off | `weak-points.md:13` | open | - | 4 |
| 22 | Two-step login for admins | `security-check:56-57`, `topups.md:58`, `weak-points.md:15` | open | 8 | 5 |
| 23 | Region and project | `chat.md:364` | **decided** | 1, 8 | 6 |
| 24 | Weak point 5: own web address and security headers | `weak-points.md:12`, `security-check:114-119` | open | 1 | 7 |
| 25 | Confirm email, with a real sender | `security-check:68-69` | open | 24 | 7 |
| 26 | CAPTCHA on sign-up | `security-check:69-70,136` | open, optional | 24 | 7 |
| 27 | Own signing key, with a safe copy | earlier APK plan `:158`, `build.gradle.kts:34`, `mobile/README.md:33` | open | 1 | 8 |
| 28 | How Android members install the app | `chat.md:361` | **decided:** APK first | - | 8 |
| 29 | "Please update" notice in the app | new: an APK has no store to update it | open | - | 8 |
| 30 | Google Play | the owner, 25 Dec 2026 | open | 1, 5, 27 | 9 |
| 31 | A way to ask for account deletion (none exists) | new: Google's rules | open | - | 9 |
| 32 | Test project for chat | `chat.md:329-330` | decided | 23 | 10 |
| 33 | 5 chat permissions, 28 become 33 | `chat.md:49-62`, `weak-points.md:17-19` | decided | 8 | 10 |
| 34 | Weak point 1: chat's own speed counter | `weak-points.md:8` | open | - | 10 |
| 35 | Server tables and passing on, R rules | `chat.md:141-185` | decided | 32, 33 | 10 |
| 36 | Phone's store for words, P rules | `chat.md:64-139` | decided | - | 11 |
| 37 | An older app that receives a photo or voice message must not lose it | new: the table in `chat.md:84` refuses kinds added later, and files and voice have no screen yet | suggested | 36 | 11 |
| 38 | D15: display name in chat, registered name on tap | `chat.md:39` | **decided** 25 Dec 2026 | 19 | 12 |
| 39 | Bar: Chat for Top up. Home tile: Top up for Offers | `chat.md:38` | decided | - | 12, out in 15 |
| 40 | "Helper" is named, but no flow or screen uses it | `chat.md:46` | open | you | 12. Suggest: leave out |
| 41 | Reports, stop, pause, log, staff web pages | `chat.md:258-262,239` | decided | 35 | 13 |
| 42 | Member blocks a member; terms before the first message | `chat.md:328`, no flow for either | open | - | 13 |
| 43 | Alerts | `chat.md:325,328` | decided | 1 | 14 |
| 44 | iPhone app. Never built; needs a Mac and an Apple account | `chat.md:361`, `mobile/ios/` | open | 1 | 16 |
| 45 | Photos, documents, My files, F7 | `chat.md:218-239,264` | decided | 15 | 17 |
| 46 | File limits, "Erase from this phone", 10 KB preview | `chat.md:101,229-236` | suggested | - | 17 |
| 47 | Voice messages, 2 minutes | `chat.md:187-216` | decided | 44, 45 | 18 |
| 48 | Voice limits; `record` and `just_audio` | `chat.md:194,212` | suggested | - | 18 |
| 49 | Club chat, one to one | `chat.md:326,363` | open | you | 19 |
| 50 | Edit, mentions, pinned message | `chat.md:326`, `other-apps.md:16` | decided | - | 20 |
| 51 | Google Drive backup; iCloud question | `chat.md:347-359`, `backup-later.md` | decided as later | 18 | Later |
| 52 | End-to-end encryption | `chat.md:362` | open | - | Later |
| 53 | Reactions, polls, search, PIN warning, "typing" | `other-apps.md:23-24` | open | - | Later |
| 54 | Voice playing in the background | `chat.md:210` | decided as later | 47 | Later |
| 55 | Send code locked to one member by default | `security-check:126-130` | open, optional | - | Later |
| 56 | Leaked-password check | `security-check:121-124` | open | 62 | 8 |
| 57 | Printed member card | `016_member_card.sql:9` | open | - | Later |
| 58 | Calls, stories, public join links, bots | `other-apps.md:24`, `chat.md:33` | decided | - | Not planned |
| 59 | Points inside a chat | `other-apps.md:24` | open | 2 | Not planned until a lawyer says yes |
| 60 | Words kept on the server | `checks.md:103` | dropped | - | Not planned |
| 61 | Move the website off GitHub Pages. Its rules don't allow running an online business or handling passwords, and our site has a login | new; `README.md:13,64-69`; branch `claude/cloudflare-hosting-vgojgp` | prepared, not connected | 24 | 7 |
| 62 | Paid database plan with automatic backups. The free plan has none and pauses after a quiet week | new; `README.md:182` | open | 23, you (US$25 a month) | 8 |
| 63 | The WhatsApp alert for a new sign-up is off: the Formspree id is empty | new; `.env.production`, `src/data/notify.ts:11`, `README.md:5,15` | open | you | 2 |
| 64 | Each Super Admin sets a points PIN | `topups.md:79` | open | 8 | 2 |
| 65 | Old copy of removed logins (`backup_2026_12_19`), if it exists | go-live 1, lines 9-12 | open | you | 6 |
| 66 | Section 11 guards on the server, with a test listing every chat function; live channels not public | `chat.md:294-307` | decided | 35 | 10 |
| 67 | App lock, "Log out everywhere" in the app, speed goals | `chat.md:301,315-318` | decided | 36 | 12 |
| 68 | Published contact, asked for by the stores | `chat.md:328-329` | open | you | 13 |
| 69 | Put chat's database steps, functions and staff pages live | new: no stage had it | open | 32 to 35, 41 | 15 |
| 70 | How iPhone members install the app | `chat.md:361` | open | 44 | 16 |
| 71 | Statement on recorded sound | `chat.md:329` | open | 4 | 18 |

---

## Later / not planned

| # | Item | Why not now |
|---|---|---|
| 51 | Backup to Google Drive | Decided for later. The first version keeps [what it needs](chat/backup-later.md) |
| 52 | End-to-end encryption | Not designed. It makes a second phone and reports harder |
| 53 | Reactions, polls, search, PIN warning, "typing" | Only if members ask |
| 54 | Voice playing in the background | After voice works |
| 55 | Send code locked to one member by default | Optional. A sender can already lock a code |
| 57 | Printed member card | Only an idea in a code comment |
| 58 | Calls, stories, public join links, bots | Not planned. Calls: decided, D9 |
| 59 | Points inside a chat | Not until a lawyer has checked |
| 60 | Words kept on the server for 12 months | Dropped: against D3. Kept in [chat/checks.md](chat/checks.md) in case the owner changes this |

## Keeping this page right

- When a stage starts or ends, change its state in the table above in the same commit.
- A new idea becomes a new item with the next number, in one stage or in "Later / not planned".
- Don't write a stage order in any other file. Link here.

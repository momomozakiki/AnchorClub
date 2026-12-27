# AnchorClub roadmap

**The only place that holds the order of the work.** Last changed 28 December 2026, to the owner's order of that day: **the features come first**, a feature with
an open legal question gets a switch and never blocks the rest, and Google Play and iPhone are last. Rules and details stay in their own files, and this
page links to them. If another file gives a different order, this one wins.

- **Live since 26 December 2026:** stages 7, 8 and 12 to 16 on the database and the website: [go-live-stages.md](go-live-stages.md). The app's parts come
  with the next APK, so members see no chat yet.
- **Also live since that day:** stages 10, 11 and 17 to 22 on the database and the website, and what 23 has without a Mac:
  [go-live-chat-files.md](go-live-chat-files.md).
- **You** means the owner. Things only you can do are in [For the owner](#for-the-owner). They don't stop the building.
- **Item numbers** (1 to 83) are listed under [Every item](#every-item).
- **Google Play and every fee:** [google-play/](google-play/README.md).

## The order at a glance

| Stage | Goes live after | State |
|---|---|---|
| [1. Check what is live](#stage-1-check-what-is-live) | Nothing | Mostly done: Singapore is at step 033. A password reset is not tried |
| [2. New look merged](#stage-2-new-look-merged) | 1 | **Merged on 26 December 2026.** The phone test between two phones is left |
| [3. On/off switches](#stage-3-onoff-switches) | 2 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [4. Member companies and their services](#stage-4-member-companies-and-their-services) | 3 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [5. Club rewards and partner offers](#stage-5-club-rewards-and-partner-offers) | 4 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [6. Introductions and deal records](#stage-6-introductions-and-deal-records) | 3, 4 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [7. Safety fixes](#stage-7-safety-fixes) | 2 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [8. Two-step login for admins](#stage-8-two-step-login-for-admins) | 7 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [9. Database in Singapore](#stage-9-database-in-singapore) | - | Mostly done. The new app on the phones, and pausing the old project (from 1 January 2027), are left |
| [10. Own web address, new website host, email](#stage-10-own-web-address-new-website-host-email) | 9 | **The website is on Cloudflare since 27 December 2026,** on its free address. An own address and the email account are yours, if you want them |
| [11. First member version on Android](#stage-11-first-member-version-on-android) | 7 to 10, privacy notice | **The website's part is live since 26 December 2026,** and a test APK of 0.19.0 is built. The members' APK (0.19.1 or newer) with the club's own key, and trying it on real phones, are left |
| [12. Chat on the server](#stage-12-chat-on-the-server) | 9 | **Live since 26 December 2026** |
| [13. Chat's store on the phone](#stage-13-chats-store-on-the-phone) | 12 | **Built and tested,** not on a real phone |
| [14. Chat screens](#stage-14-chat-screens) | 13 | **Built and tested,** not on a real phone |
| [15. Care and control](#stage-15-care-and-control) | 14 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [16. Alerts](#stage-16-alerts) | 14 | **The server's part is live since 26 December 2026.** Needs your Firebase project and the next APK |
| [17. Chat opens to Android members](#stage-17-chat-opens-to-android-members) | 10 to 16 | **Live since 26 December 2026.** The trial group is left |
| [18. Photos and documents](#stage-18-photos-and-documents) | 17 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [19. Voice messages](#stage-19-voice-messages) | 18 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [20. Club chat and one to one](#stage-20-club-chat-and-one-to-one) | 17, owner's answer | **Live since 26 December 2026.** The app's part comes with the next APK |
| [21. Edit, mentions, pinned message](#stage-21-edit-mentions-pinned-message) | 17 | **Live since 26 December 2026.** The app's part comes with the next APK |
| [22. Google Play](#stage-22-google-play) | 11 | **Prepared.** Account deletion is live since 26 December 2026. The Google account and sending the app are yours |
| [23. iPhone app](#stage-23-iphone-app) | 16, 17, 19 | **Prepared in the code.** It can only be built on a Mac |
| [24. Chat's own bottom menu](#stage-24-chats-own-bottom-menu) | 20, owner's yes | **Live since 28 December 2026** on the database and the website. The app's part comes with the next APK |

**Assumed, not confirmed by the owner:** chat comes **after** the first member version. If it should come before, stages 12 to 17 move up and 11 follows them.

What the new order costs: Google will see chat at its first review, so its rules for chat (terms, report, block) count from the start. Voice is tried on
Android only until stage 23. iPhone members have only the website until then.

## For the owner

Nothing here stops the building. Newest first.

| What | For |
|---|---|
| Ask for the app 0.20.0 when you want chat's own menu on phones, then try it on two of them ([what](chat-menu.md)) | 24 |
| Log in on the live website once and open the new staff parts: Settings > Phone app, Chat > Settings, Settings > Features | 11, 17 to 22 |
| Three choices made for you, which you can change: the [file limits](chat-files.md), the [voice limits](chat-voice.md), and that chats with members [go from the phone of somebody who leaves staff](chat-direct.md) | 18, 19, 20 |
| Try on two real phones: photo from the picker and the camera, a document, a voice message, a call during a recording, erase and full removal | 18, 19 |
| Google Play, only when you want it: the account, US$25 once ([start here](google-play/README.md)) | 22 |
| iPhone, only when you want it: Apple's account, US$99 a year, and a Mac or a build service ([what](iphone.md#what-only-you-can-do)) | 23 |
| Before members get the app: turn on chat's trial group and add about 5 members. After 2 weeks open chat to everybody ([how](chat-trial.md#what-you-do)) | 17 |
| Make the signing key and keep two copies, before the first member gets the app. Then the paid database plan with the leaked-password check ([list](first-member-app.md#the-owners-list)) | 11 |
| Install the test APK of 0.19.0 (built on 26 December 2026) on two phones, set a points PIN, try one top-up and one payment between two phones | 2, 3 |
| Try the new features on the live website with your TEST members: list a company, introduce two members, record a deal | 4, 5, 6 |
| After go-live: set up two-step login on your Profile page, keep the recovery codes away from the phone, then say whether all staff must use it ([how](two-step-login.md#what-you-do)) | 8 |
| With the chat's first APK: force-stop the app right after Send and while messages come in, restart the phone, install an update over it. Every message must be there, once | 13 |
| On the website, under **Chat > Settings**: read the chat rules, write whom members ask about chat. Under Permissions: who handles reports | 15 |
| Make a Firebase project and give its two files ([how](chat-alerts.md#what-you-do)). Then try: app closed, a message comes, "New message" shows | 16 |
| Open each part of the website's Chat page once on a computer and a phone. No real browser was at hand while building | 15 |
| Choose which switches stay on before real members join | 3 to 6 |
| Say when the four backups inside the live project can go ([how](go-live-chat-files.md), [the fourth](chat-menu.md#putting-it-live)). They hold members' details | - |
| Type the first rewards, partners and how many points each takes. The app starts with none | 5 |
| Try one password reset on the website | 1 |
| From 1 January 2027: look whether the old Ireland project was quiet for a week, then pause it ([how](singapore-move.md#pausing-the-old-project)) | 9 |
| Share the new address, https://anchorclub.kbsim2004.workers.dev, with members ([more](cloudflare-hosting.md#c-switch-over-done-on-27-december-2026-with-the-free-address)) | 10 |
| Only if the club wants an own address after all: decide in whose name, buy it, and make an email sender account ([every step](own-address.md#what-you-do)) | 10 |
| The items in [Things with waiting time](#things-with-waiting-time) | 10, 11, 22, 23 |

## Asked for or promised, but missing today

Found by reading the documents against the code on 26 December 2026. The feature stages fix the first ones first.

| # | Missing | Seen in | Fixed in |
|---|---|---|---|
| 20 | A member with a temporary password can still move points by calling the database directly | live until step 021 is run | 7, built |
| 63 | The WhatsApp alert for a new sign-up is off | `.env.production`: `VITE_FORMSPREE_FORM_ID` is empty | 1, needs your Formspree account |

## The stages

**In it** = item numbers. **First** = what must be finished before. **You** = what only the owner can do. **Proof** = the check that ends the stage.

### Part A: The new look and the features
#### Stage 1: Check what is live
- **Goal:** the live database matches the published website. **In it:** 7 to 11, 63, 64.
- **Done, read on the live project on 26 December 2026:** every step up to 020 is there, with 40 permissions. Every account with admin access is a
  Developer or a Super Admin. No points have moved yet.
- **Left:** one password reset; each Super Admin's points PIN; the sign-up alert.
- **Careful:** go-live 1 deletes every account but two. Never run it now.
- **Proof:** [the check](#check-what-is-live) shows 009 to 016 present; one test password reset works.

#### Stage 2: New look merged
- **Goal:** one main line of work again. **In it:** 12 to 17. **First:** 1.
- **You:** test on two phones; PR #17 and the logo.
- **Proof:** one top-up and one payment work between two phones; the live site looks the same, except the logo if you chose it.

#### Stage 3: On/off switches
- **Goal:** any feature can be turned off for everybody, without a new app. **In it:** 72, database step 017. **First:** 2 to go live.
- **Built** on `claude/feature-switches-kt4f80`, on top of the new look and the Singapore address: [feature-switches.md](feature-switches.md).
- **You:** see it on the live website.
- **Proof:** each switch in both positions, on the website, in the app and in the database.

#### Stage 4: Member companies and their services
- **Goal:** a member finds another member's company and what it offers. **In it:** 73. **First:** builds on 3.
- **Built** on `claude/member-companies-mpv147`, on top of the switches: [member-companies.md](member-companies.md). Database step 018, app 0.5.0.
- **Also in it:** items 18 and the app's half of 20, from stage 7.
- **You:** see it on the live website.
- **Proof:** a member adds a company, staff approve it, another member finds it on the website and in the app; its switch works in both positions.

#### Stage 5: Club rewards and partner offers
- **Goal:** points are worth having. **In it:** 74 to 76, 79, 82, 83. **First:** builds on 4.
- **Built** on `claude/club-rewards-ia0li8`, on top of member companies: [club-rewards.md](club-rewards.md). Database step 019, app 0.6.0.
- **You:** type the first rewards.
- **Starts from the club guide:** points come only from the club, for a fixed list of reasons, and are used up when spent. Nobody receives them. No money value.
- **Proof:** a member swaps points for a reward once, not twice; all points still add up; both switches work in both positions.

#### Stage 6: Introductions and deal records
- **Goal:** the club sees who brought whom together. **In it:** 77, 78. **First:** builds on 4.
- **Built** on `claude/introductions-deals-45o82u`, on top of club rewards: [introductions-deals.md](introductions-deals.md). Database step 020, app 0.7.0.
- **Starts from the owner's rule (26 December 2026):** "club will not join the contract or collect any money". So the app records; it doesn't sign or pay.
- **Proof:** an introduction needs both members' yes; only the people in it and the staff allowed to see it can; both switches work in both positions.

### Part B: Safe and ready for members
#### Stage 7: Safety fixes
- **Goal:** weak points 3, 4 and 6 are closed (2 is, and so is the app's half of 4). **In it:** 19, the database's half of 20, 21, the next free database step. **First:** 2.
- **Built** on `claude/stage-7-safety-fixes-oyy7r4`: [safety-fixes.md](safety-fixes.md). Database step 021, app 0.8.0.
- **You:** approve the step.
- **Proof:** a test for each; a reset member can't use points before choosing a new password. **Passed on 26 December 2026** on a throwaway project.
- **Why here:** they protect points too, so they shouldn't wait for chat.

#### Stage 8: Two-step login for admins
- **Goal:** a stolen admin password isn't enough. **In it:** 22. **First:** 7.
- **Built** on `claude/stage-8-two-step-login`, on top of stage 7: [two-step-login.md](two-step-login.md). Database step 022, app 0.9.0.
- **You:** set it up on your own phone; keep the recovery codes safe; then decide whether it is required for all staff. It starts as not required.
- **Proof:** the database, not only the screen, refuses an admin without the second step, and four ways back in work. **Passed on 26 December 2026** on a throwaway project.
- **Why here:** it is the only High finding. It changes the same logins as 7, so it follows 7.

#### Stage 9: Database in Singapore
- **Goal:** the final home, in the right owner's name. **In it:** 23, 65, 80, 81.
- **Done on 26 December 2026:** the accounts were copied, the website uses Singapore, and the owner logged in ("Login ok and work"):
  [singapore-move.md](singapore-move.md).
- **Never copy from Ireland again.** It would replace what was saved in Singapore.
- **Left:** the new app on the phones (older ones still use Ireland); one password reset; pausing the old project after a quiet week, on your yes:
  [the check and the steps](singapore-move.md#pausing-the-old-project). Read on 26 December 2026: last used on 25 December, so the week ends on 1 January 2027.
- **Proof:** nobody has logged in to Ireland for a week, and it is paused.

#### Stage 10: Own web address, new website host, email
- **Goal:** weak point 5 is closed. **In it:** 24 to 26, 61. **First:** 9, and who owns the accounts (item 1).
- **Done on 26 December 2026:** Cloudflare is connected and follows `main`, with the security headers and a check before each publish. Steps: [cloudflare-hosting.md](cloudflare-hosting.md).
- **Moved on 27 December 2026,** on the owner's yes: https://anchorclub.kbsim2004.workers.dev is the website's address. Every merge publishes there, and the
  old GitHub address sends visitors on to it. [The way back](cloudflare-hosting.md#d-go-back).
- **Built** on `claude/stage-10-address-email`: the page for the old address, confirming an email, and every step: [own-address.md](own-address.md).
  CAPTCHA (26) is left out: it would lock the phone app out.
- **Done on 27 December 2026:** the owner logged in at the new address, and the Site URL and Redirect URLs in Supabase have it.
- **You:** what is left of part B's checks, and sharing the new address. An own domain only if you want one: [own-address.md](own-address.md#what-you-do).
- **Before you buy the domain:** check that its nameservers (the setting that says who runs the address) can be moved to
  Cloudflare. The prepared setup needs that. If they can't, the guide names another Cloudflare product that works.
- **Proof:** the site and its headers show on the new address, and the old one leads there. With an own address: a real confirmation email arrives.
- **Why here:** the app download and the privacy page need a lasting address.

#### Stage 11: First member version on Android
- **Goal:** Android members use the app from an APK file: points, News, Offers and the features of stages 4 to 6. **In it:** 27 to 29, 56, 62. **First:** 7 to 10, and the privacy notice (5).
- **Before it:** look at [the switches with an open point](feature-switches.md#look-at-these-before-real-members-join).
- **Built** on `claude/stage-11-first-member-app`, on top of stage 10: [first-member-app.md](first-member-app.md). Database step 026.
- **You:** make the signing key and keep two copies; pick about 5 people to try it first; say yes to the paid database plan.
- **Proof:** one backup is put back on a test copy and the points add up; a second version installs over the first and
  stays logged in; it installs by file on a normal phone in Singapore.
- **Why here:** changing the key later means removing the app, and with chat that would erase chats.
- **iPhone members** have only the website until stage 23.

### Part C: Chat, words only
#### Stage 12: Chat on the server
- **Goal:** the server passes words on safely, on a test project. **In it:** 32 to 35, 66. **First:** 9.
- **Built** on `claude/stage-12-chat-server`, on top of stage 8: [chat-server.md](chat-server.md). Database step 023. Tested on a throwaway project on the
  computer that built it, as the owner asked, so no test project was needed.
- **Proof:** a test for R1 to R4, R7, the server's half of R5 and R6, and each server guard; an unticked permission is refused. **Passed on 26 December 2026.**
- **Why here:** the phone needs something real to talk to.

#### Stage 13: Chat's store on the phone
- **Goal:** no message is lost or doubled on a phone. **In it:** 36, 37. **First:** 12.
- **Built** on `claude/stage-13-chat-store`, on top of stage 12: [chat-phone.md](chat-phone.md). 37 was built the safer way, as suggested: such a message is kept whole.
- **You:** try it on a real phone, with the next APK.
- **Proof:** app killed at every step of P1 to P3 and P8 on a real phone; an upgrade to a made-up version 2 keeps everything;
  R12; a kind it doesn't know shows "Update the app to see this".
- **Why here:** the server drops a message once the phone has it, so saving must be proven before any screen.

#### Stage 14: Chat screens
- **Goal:** testers can chat as in the mockup. **In it:** 38 to 40, 67, first drawing the person page. **First:** 13.
- **Built** on `claude/stage-14-chat-screens`, on top of stage 13: [chat-screens.md](chat-screens.md). "Helper" (40) is left out, as suggested.
- **You:** try it on a phone, with the next APK.
- **Proof:** the mockup's first-version screens work, except report, pause and reports; a tap on a person shows the registered
  name; R6's notice, R10 and R11; the speed goals on a mid-range phone.
- **Why here:** screens on a proven store. For testers only.

#### Stage 15: Care and control
- **Goal:** staff can handle trouble. **In it:** 41, 42, 68. **First:** 14.
- **Built** on `claude/stage-15-chat-care`, on top of stage 14: [chat-care.md](chat-care.md), database step 024.
- **You:** read the chat rules, write the contact, and say who handles reports.
- **Proof:** the report, pause and reports screens work; a report about an admin reaches only a Super Admin; a stopped
  member can't write.
- **Why here:** split from the screens because it is large. No member may join before it exists.

#### Stage 16: Alerts
- **Goal:** members notice a message. **In it:** 43, Android first. **First:** 14.
- **Built** on `claude/stage-16-chat-alerts`, on top of stage 15: [chat-alerts.md](chat-alerts.md), database step 025 and the function `chat-alert`.
- **You:** a Firebase project. It is free, and no waiting time is stated. [What you do](chat-alerts.md#what-you-do).
- **Proof:** a closed app shows "New message", without words, in under a minute.
- **Why here:** without alerts chat looks silent, and words are dropped after 30 days. Useful to testers only.

#### Stage 17: Chat opens to Android members
- **Goal:** the first real chat. **In it:** 69. The new bar and Top up tile (39) come by themselves with chat's switch.
- **First:** 10 to 16. The adviser's answer to item 4 decides when its switch is turned on for members.
- **Built** on `claude/stage-17-chat-trial`, on top of stage 11: [chat-trial.md](chat-trial.md), database step 027. Chat's own steps are live since 26 December.
- **You:** one trial group for 2 weeks, then everyone ([how](chat-trial.md#what-you-do)).
- **Proof:** a backup exists before the live steps; all six weak points closed; every guard in section 11 passes for words;
  the trial group loses no message.
- **Why here:** a release is its own step, so it can be stopped. iPhone members aren't in chat yet.

### Part D: Files, voice and more chat
#### Stage 18: Photos and documents
- **Goal:** files, one copy on each phone. **In it:** 45, 46, group pictures. **First:** 17. **You:** answer 46.
- **Proof:** six chats bring one file, one copy; P4 to P7, R5, R8 and R9 by test; full removal reaches every online phone; an
  upgrade from every released version keeps all chats.
- **Why here:** voice is a kind of file, so files come first.
- **Built** on `claude/stage-18-photos-documents-vcbuyx`, on top of stage 17: [chat-files.md](chat-files.md), database step 028, app 0.14.0. The proof
  is done on computers; real phones are left.

#### Stage 19: Voice messages
- **Goal:** voice up to 2 minutes. **In it:** 47, 48, 71. **First:** 18. **You:** answer 48; listen to the sound.
- **Proof:** a call at every second of a recording; plays between Android phones, also from the middle; the
  same upgrade test as 18.
- **Why here:** split from files, as its risks are different (microphone, calls). Between Android and iPhone it is tried in stage 23.
- **Built** on `claude/stage-19-voice-messages`, on top of stage 18: [chat-voice.md](chat-voice.md), database step 029, app 0.15.0. Real phones are left:
  how it sounds, a real call, the microphone.

#### Stage 20: Club chat and one to one
- **Goal:** a member can write to the club. **In it:** 49. **First:** 17. **You:** may staff phones keep these chats after a person leaves staff?
- **Proof:** the member is told that all staff receive it; an unticked box is refused by the database.
- **Why here:** it needs your answer, and groups should run well first.
- **Built** on `claude/stage-20-club-chat`, on top of stage 19: [chat-direct.md](chat-direct.md), database step 030, app 0.16.0. Real phones are left.
- **Your question has the safer answer until you say otherwise:** these chats go from the phone of somebody who isn't staff any more. The website has
  the other choice, under Chat > Settings.

#### Stage 21: Edit, mentions, pinned message
- **Goal:** comfort. **In it:** 50. **First:** 17. **You:** nothing.
- **Proof:** an edit reaches a phone that was away; the same upgrade test as 18.
- **Why here:** nice to have, so last of chat.
- **Built** on `claude/stage-21-edit-mentions`, on top of stage 20: [chat-more.md](chat-more.md), database step 031, app 0.17.0. Real phones are left.

#### Stage 24: Chat's own bottom menu
- **Goal:** a clean chat page with its own menu, and members who write to each other. **In it:** what the owner asked on 27 December 2026. **First:** 20.
- **Proof:** nobody's message is lost without a word; staff see nothing of two members' chat; Home always brings the normal menu back.
- **Built:** [chat-menu.md](chat-menu.md), database step 033, app 0.20.0. Real phones are left.

### Part E: The stores
#### Stage 22: Google Play
- **Goal:** updates arrive by themselves. **In it:** 30, 31. **First:** 11.
- **You:** open the account (US$25), fill in the forms, find 12 testers if it is a personal account.
- **Proof:** a phone with the APK version updates from Google Play without removing the app.
- **Why here:** the owner's order, so that it can't block anything. Members use the APK until then. With chat in the app, Google also asks for terms,
  reporting and blocking (42).
- **Built** on `claude/stage-22-google-play`, on top of stage 21: asking for an account to be deleted ([close-account.md](close-account.md)), database step 032,
  app 0.18.0; the bundle Google wants; [draft answers for the forms](google-play/4-forms.md); [the store page with pictures](google-play/5-store-page.md).

#### Stage 23: iPhone app
- **Goal:** iPhone members join. **In it:** 44, 70. **First:** 16, 17, 19.
- **You:** an Apple account (US$99 a year), an iPhone to test on, and a Mac or a paid build service.
- **Proof:** the tests of 13 and 16 pass on an iPhone, also with the screen locked; phone backup leaves the chat folder out.
- **Why here:** last of all, because Apple charges for it. Voice between Android and iPhone is tried here.
- **Prepared** on `claude/stage-23-iphone`, on top of stage 22: [iphone.md](iphone.md), app 0.19.0. Checked without a Mac, never run on an iPhone.

## Things with waiting time

Start these any time: they run beside the building and stop none of it. Write the date and the answer here. Waiting times are from official pages, read on 25 December 2026.

| What | How long | Blocks | Asked on | Answer |
|---|---|---|---|---|
| Who owns the accounts: you, the client or a company | your decision | 9, 10, 22, 23 | | |
| D-U-N-S number, only for a company | Google says [up to 30 days](https://support.google.com/googleplay/android-developer/answer/13628312), Apple [up to 5 business days](https://developer.apple.com/help/account/membership/D-U-N-S/) | 22, 23 | | |
| Lawyer: may members send points to each other? ([why](points-transfers.md#malaysia)) | not known | 11 | | |
| Lawyer: may points be paid for with money? | not known | selling top-ups | | |
| Adviser: privacy notice | not known | 11 | | |
| Adviser: chat kept on phones, recorded voices, illegal content, in Singapore and Malaysia | not known | 17 | | |
| Google Play: test with 12 people, only for a new personal account | [14 days in a row](https://support.google.com/googleplay/android-developer/answer/14151465) | 22 | | |
| Google Play review | [usually 7 days or less](https://support.google.com/googleplay/android-developer/answer/14151465) | 22 | | |
| Apple account | not stated | 23 | | |
| Firebase project, for alerts | no waiting time found | 16 | | |
| Supabase region | **decided:** Singapore. It [can't be changed later](https://supabase.com/docs/guides/troubleshooting/change-project-region-eWJo5Z) | 9 | 25 Dec 2026 | Singapore |

## Check what is live

For stage 1. The repository can't show which database steps were run on the live project. **Read on 28 December 2026 on anchorclub-sg: all up to 033.**

Supabase > SQL Editor > paste > **Run**. It only reads. Send the result to whoever works on stage 1.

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
  ('016', 'profiles',         'display_name',         'Display name and card design'),
  ('017', 'features',         null,                   'Feature switches'),
  ('018', 'companies',        null,                   'Member companies'),
  ('019', 'rewards',          null,                   'Club rewards and partner offers'),
  ('020', 'introductions',    null,                   'Introductions and deal records'))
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

- Tested on 25 December 2026 on a throwaway local database: empty, before 015, before 016, and up to date.
- It can't see step 007, go-live 3 or the version of the `admin-reset-password` function. Test one password reset for those, and look for the
  codes WELCOME10, SILVER5 and GOLD25 on Admin > Promo codes.
- Run what is missing in the order in [topups.md](topups.md#going-live-owners-decision).
- 021 adds no table. Its own last lines say whether it is there: [safety-fixes.md](safety-fixes.md#putting-it-live).
- 022 has the table `two_step_settings`, and its own last lines: [two-step-login.md](two-step-login.md#putting-it-live).
- 023 has the tables `chats` and `chat_*`, and its own last lines: [chat-server.md](chat-server.md#putting-it-live).
- 024 has the table `chat_reports`, and its own last lines: [chat-care.md](chat-care.md#putting-it-live).
- 025 has the table `chat_alerts`, and its own last lines: [chat-alerts.md](chat-alerts.md#putting-it-live).
- 026 to 032 each end with their own lines too: [go-live-chat-files.md](go-live-chat-files.md#the-order).
- **Next free database step: 033** (checked on every branch). Each stage takes the next free number when it is built.

## Chat flows and rules, by stage

The flows and rules are in [chat.md](chat.md). A number is the stage that builds that part.

| Flow | Words | Care (15) | Files (18) | Voice (19) |
|---|---|---|---|---|
| F1 Open a group | 14, with a colour | | picture | |
| F2 Join | 14 | | | |
| F3 Send | 12, 14 | | kind, size, "never again" | length |
| F4 Receive | 12, 14 | | download | |
| F5 Delete | 14 | staff delete | pointer | unsent recording |
| F6 Report | | words | reported file | listen, one line |
| F7 Full removal | | | all of it | same rule |
| F8 Leave | 14 | | removals still arrive | |
| F9 Owner leaves | 12 | | | |
| F10 Not approved | 12 | | | |
| F11 Account closed | 12 | "remove everything" | files | recordings |
| F12 Close, pause | close: 14 | pause | | |
| F13 Log out | 14 | | | unsent recordings |
| F14 Phones | 14 | | "Save to phone" | |

| Rules in chat.md | Words | Files (18) |
|---|---|---|
| Saving, P1 to P8 | 13: P1 to P3 without files, P8 | P1 to P3 with files, P4 to P7 |
| Passing on, R1 to R12 | 12: R1 to R4, R7, the server's half of R5 and R6. 13: R12. 14: R6's notice, R10, R11 | R5 for files, R8, R9 |
| Security guards, section 11 | 12: on the server. 14: app lock, "Log out everywhere". 15: reports, stopping, staff misuse | file types, prints |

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
| Roles, 40 permissions, five elements as tier | `roles-permissions.md:18-58` | `014`, `015`, `017` to `020` |
| Display name, card design | `roles-permissions.md:60-76` | `016`, app screens. Live since 26 Dec 2026 |
| New app look, News, Offers, app logo | `mobile/CHANGELOG.md:5-35`, earlier mockup plan parts 1 and 2 | app 0.3.0+3 |
| One-command APK build | earlier APK plan | `mobile/scripts/build_apk.ps1` |
| Security findings M2, L1, L2 | `security-check-2026-12.md:72-112` | `011`, `016`. Live since 26 Dec 2026 |
| Feature switches (72) | [feature-switches.md](feature-switches.md) | `017`, Settings > Features, app 0.4.0. Live since 26 Dec 2026 |
| Member companies (73), website Log out (18), new password after a reset in the app (half of 20) | [member-companies.md](member-companies.md) | `018`, Companies, app 0.5.0. Live since 26 Dec 2026 |
| Club rewards (74), partner offers (75), reasons for giving points (76), Singapore's rules noted (79), home page (82), Pause repaired (83) | [club-rewards.md](club-rewards.md) | `019`, Rewards and offers, app 0.6.0. Live since 26 Dec 2026 |
| Introductions (77), deal records (78) | [introductions-deals.md](introductions-deals.md) | `020`, Companies and introductions, app 0.7.0. Live since 26 Dec 2026 |
| Chat design | `chat.md:38` | `docs/design/chat/mockup.html` |

### Not finished
| # | Item | Source | State | Depends on | Stage |
|---|---|---|---|---|---|
| 1 | Who owns the accounts: you, the client or a company | new; `backup-later.md:25` | open | you | any time, blocks 10, 22, 23 |
| 2 | Lawyer: member to member transfers | `points-transfers.md:35-39` | open. Blocks nothing: it has a switch | - | 11 |
| 3 | Lawyer: money for top-ups | `topups.md:66` | open | - | any time |
| 4 | Adviser: chat, kept files, voices, illegal content | `chat.md:365` | open | - | any time, before 17 |
| 5 | Privacy notice is still marked "Template" | `README.md:200`, `security-check:137`, `src/ui/pages.tsx:961` | **done**: rewritten to what the website, app and chat do | - | 11 |
| 6 | Go-live cost and handover plan: compare with this list | `README.md:3` | open | you | any time |
| 7 | Which database steps are live | `topups.md:68-83`, `README.md:125-140` | **done** 26 Dec 2026: up to 020 | - | 1 |
| 8 | Run what is missing of 014, 015, 016 and go-live 2 and 3. **Go-live 1 is optional: it deletes every account but two** | `topups.md:71-83`, `README.md:136-140` | **done** 26 Dec 2026, in Singapore | 7 | 1 |
| 9 | Deploy the newest `admin-reset-password` | `topups.md:78`, `security-check:142` | in Singapore since 26 Dec 2026, not tried | 8 | 1 |
| 10 | Remove the "testing" admin | `security-check:55-57,134` | looks done: no plain admin is left on 26 Dec 2026 | 7 | 1 |
| 11 | Password minimum 8 in Supabase | `security-check:124,135` | **done** by the owner, 26 Dec 2026 | - | 1 |
| 12 | Test 0.3.0 on two phones | `points-transfers.md:45`, earlier mockup plan `:192,205` | open | 8 | 2 |
| 13 | `@source not "../docs"` before a merge | `chat.md:373-374` | open | - | 2 |
| 14 | Merge `feat/app-redesign`; close PR #34 | PR #34 | open | 12, 13 | 2 |
| 15 | PR #17, Earth Card drafts. The app has its own five designs now | PR #17 | open | you | 2 |
| 16 | New logo on the website: the app's, Earth and heart anchor | earlier mockup plan `:188`, `public/anchorclub-icon.svg` | done with pull request 36 | - | 2 |
| 17 | Pull requests don't run the unit tests | `.github/workflows/check.yml`, `tests/` | open, new | - | 2 |
| 18 | Weak point 2: website Log out ends every login | `weak-points.md:9` | **live** 26 Dec 2026 | - | 4 |
| 19 | Weak point 3: log registered and display name changes | `weak-points.md:10` | **built** in 021 | 8 | 7 |
| 20 | Weak point 4: forced new password, in the app and the database | `weak-points.md:11` | **app built**, in the next APK. Database **built** in 021 | 9 | 4, 7 |
| 21 | Weak point 6: login in the key store, Android backup off | `weak-points.md:13` | **built**, app 0.8.0 | - | 7 |
| 22 | Two-step login for admins | `security-check:56-57`, `topups.md:58`, `weak-points.md:15` | **built** in 022, app 0.9.0 | 8 | 8 |
| 23 | Region and project | `chat.md:364` | **decided** | 1, 8 | 9 |
| 24 | Weak point 5: own web address and security headers | `weak-points.md:12`, `security-check:114-119` | headers done, address open | 1 | 10 |
| 25 | Confirm email, with a real sender | `security-check:68-69` | **built**, waits for the sender | 24 | 10 |
| 26 | CAPTCHA on sign-up | `security-check:69-70,136` | **left out**: Supabase then refuses every login without it, the phone app's too | 24 | 10 |
| 27 | Own signing key, with a safe copy | earlier APK plan `:158`, `build.gradle.kts:34`, `mobile/README.md:33` | **built**: `mobile/scripts/make_key.ps1`; the owner runs it | 1 | 11 |
| 28 | How Android members install the app | `chat.md:361` | **decided:** APK first | - | 11 |
| 29 | "Please update" notice in the app | new: an APK has no store to update it | **built**, step 026, app 0.13.0 | - | 11 |
| 30 | Google Play | the owner, 25 Dec 2026 | **prepared**; the account is yours | 1, 5, 27 | 22 |
| 31 | A way to ask for account deletion | new: Google's rules | **built** in 032, app 0.18.0 | - | 22 |
| 32 | Test project for chat | `chat.md:329-330` | **done**, on a throwaway local one | 23 | 12 |
| 33 | 5 chat permissions | `chat.md:49-62`, `weak-points.md:17-19` | **built** in 023, 024 and 030 | 8 | 12 |
| 34 | Weak point 1: chat's own speed counter | `weak-points.md:8` | **built** in 023 | - | 12 |
| 35 | Server tables and passing on, R rules | `chat.md:141-185` | **built** in 023 | 32, 33 | 12 |
| 36 | Phone's store for words, P rules | `chat.md:64-139` | **built** | - | 13 |
| 37 | An older app that receives a photo or voice message must not lose it | new: the table in `chat.md:84` refuses kinds added later, and files and voice have no screen yet | **built**: kept whole for a newer app | 36 | 13 |
| 38 | D15: display name in chat, registered name on tap | `chat.md:39` | **built** | 19 | 14 |
| 39 | Bar: Chat for Top up. Home tile: Top up for Offers | `chat.md:38` | **built**: changes by itself with chat's switch | - | 14 |
| 40 | "Helper" is named, but no flow or screen uses it | `chat.md:46` | left out, as suggested | - | 14 |
| 41 | Reports, stop, pause, log, staff web pages | `chat.md:258-262,239` | **built** in 024 | 35 | 15 |
| 42 | Member blocks a member; terms before the first message | `chat.md:328`, no flow for either | **built** in 024: [chat-care.md](chat-care.md) | - | 15 |
| 43 | Alerts | `chat.md:325,328` | **built** in 025, Android only | 1 | 16 |
| 44 | iPhone app. Never built; needs a Mac and an Apple account | `chat.md:361`, `mobile/ios/` | **prepared**: [iphone.md](iphone.md) | 1 | 23 |
| 45 | Photos, documents, My files, F7 | `chat.md:218-239,264` | **built** | 15 | 18 |
| 46 | File limits, "Erase from this phone", 10 KB preview | `chat.md:101,229-236` | **built** with the suggested numbers, until you answer | - | 18 |
| 47 | Voice messages, 2 minutes | `chat.md:187-216` | **built** | 45 | 19 |
| 48 | Voice limits; `record` and `just_audio` | `chat.md:194,212` | **built** with the suggested numbers, until you answer | - | 19 |
| 49 | Club chat, one to one | `chat.md:326,363` | **built** in 030 | you | 20 |
| 50 | Edit, mentions, pinned message | `chat.md:326`, `other-apps.md:16` | **built** in 031 | - | 21 |
| 51 | Google Drive backup; iCloud question | `chat.md:347-359`, `backup-later.md` | decided as later | 18 | Later |
| 52 | End-to-end encryption | `chat.md:362` | open | - | Later |
| 53 | Reactions, polls, search, PIN warning, "typing" | `other-apps.md:23-24` | open | - | Later |
| 54 | Voice playing in the background | `chat.md:210` | decided as later | 47 | Later |
| 55 | Send code locked to one member by default | `security-check:126-130` | open, optional | - | Later |
| 56 | Leaked-password check | `security-check:121-124` | open | 62 | 11 |
| 57 | Printed member card | `016_member_card.sql:9` | open | - | Later |
| 58 | Calls, stories, public join links, bots | `other-apps.md:24`, `chat.md:33` | decided | - | Not planned |
| 59 | Points inside a chat | `other-apps.md:24` | open | 2 | Not planned until a lawyer says yes |
| 60 | Words kept on the server | `checks.md:103` | dropped | - | Not planned |
| 61 | Move the website off GitHub Pages. Its rules don't allow running an online business or handling passwords, and our site has a login | new; `README.md:13,64-69`; [cloudflare-hosting.md](cloudflare-hosting.md) | moved on 27 December 2026 | 24 | 10 |
| 62 | Paid database plan with automatic backups. The free plan has none and pauses after a quiet week | new; `README.md:182` | open; a backup of your own is built and [was put back in a test](first-member-app.md#a-backup-of-your-own) | 23, you (US$25 a month) | 11 |
| 63 | The WhatsApp alert for a new sign-up is off: the Formspree id is empty | new; `.env.production`, `src/data/notify.ts:11`, `README.md:5,15` | open | you | 1 |
| 64 | Each Super Admin sets a points PIN | `topups.md:79` | open | 8 | 1 |
| 65 | Old copy of removed logins (`backup_2026_12_19`), if it exists | go-live 1, lines 9-12 | open | you | 9 |
| 66 | Section 11 guards on the server, with a test listing every chat function; live channels not public | `chat.md:294-307` | **built** in 023. "Allow public access" is off since 27 December 2026 | 35 | 12 |
| 67 | App lock, "Log out everywhere" in the app, speed goals | `chat.md:301,315-318` | **built**. Speed measured on a computer, not on a phone | 36 | 14 |
| 68 | Published contact, asked for by the stores | `chat.md:328-329` | **built**: you write it on the website, under Chat > Settings | you | 15 |
| 69 | Put chat's database steps, functions and staff pages live | new: no stage had it | open | 32 to 35, 41 | 17 |
| 70 | How iPhone members install the app | `chat.md:361` | **decided:** from the App Store. Until then the website on the home screen | 44 | 23 |
| 71 | Statement on recorded sound | `chat.md:329` | **built**: a line in the website's privacy notice | 4 | 19 |
| 72 | On/off switch for each feature | the owner, 26 Dec 2026 | **live** 26 Dec 2026 | 14 | 3 |
| 73 | Member companies and their services: a list in the website and the app, checked by staff | the owner, 26 Dec 2026; club guide | **live** 26 Dec 2026 | 72 | 4 |
| 74 | Club rewards: swap points for something from the club. Used points are cancelled | club guide | **live** 26 Dec 2026 | 72 | 5 |
| 75 | Partner offers: an approved list of named partners, each with its offer and limit; "confirm sale" gives the buyer points | club guide | **live** 26 Dec 2026. "Confirm sale" is a reason staff choose | 73, 74 | 5 |
| 76 | A fixed list of reasons for giving points, by QR too. Today any text is accepted | club guide | **live** 26 Dec 2026 | - | 5 |
| 77 | Introductions: who introduced whom, and a "thank you" without points | club guide | **live** 26 Dec 2026 | 73 | 6 |
| 78 | Deal records, so the club can invoice its commission outside the app | the owner, 26 Dec 2026 | **live** 26 Dec 2026 | 77 | 6 |
| 79 | The legal note on points names only Malaysia. Add Singapore's Payment Services Act | club guide; `points-transfers.md` | **done** | - | 5 |
| 80 | Pause the old Ireland project | `singapore-move.md` | open | you | 9 |
| 81 | New app on the phones, using Singapore | `singapore-move.md` | open | you | 9 |
| 82 | The home page tells visitors that each element has its own offers, also while My offers is off | new; `src/ui/pages.tsx` | **done**, live 26 Dec 2026 | 72 | 5 |
| 83 | Pause all transfers and the points limits can't be changed from the app | new; `009`, `013` | **repaired in 019**, live 26 Dec 2026 | - | 5 |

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

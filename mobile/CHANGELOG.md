# Changelog

Changes to the AnchorClub phone app. Newest first.

## [0.20.0+22] - 2026-12-27
Not built yet: the APK is made when the owner asks for one. Database step 033, which it needs for members who write to each other, is live since 28 December 2026 (`docs/chat-menu.md`).

### Added
- Chat has its own bottom menu: Chat, Members, Settings, Report, and Home at the far right, which brings the normal menu back.
- Members: everybody who has joined, with a search. A tap goes to the chat with them. They are told only when the first message goes out.
- Members write to each other one to one. The club can turn it off.
- Three dots on the Chat page: New group, Write to the club, Read all, My files.

### Changed
- The Chat page has no buttons on top and no gear any more.

### Fixed
- A message to somebody who isn't on chat was lost without a word. Now the app says so before, or the message comes back as "Not sent". It needs step 033.

## [0.19.1+21] - 2026-12-27
The first version meant for members. Built on 27 December 2026, signed with the club's own key (`docs/first-member-app.md`). Without chat alerts.
A phone with an older test app must remove that app once before it installs this one.

### Fixed
- Chat: the damaged file is closed before the app puts the chats back from their copy. Nothing was lost by it, but it stayed open unseen until the app closed.
- Chat: a photo, document or voice message that waits because nobody can write right now (chat paused, member stopped, rules not agreed) asks the server once a
  look. Until now the app asked again and again without a break, which costs battery and data.
- Chat: when the club removes a photo while the same photo is on its way up, the app no longer says that the phone is full.
- The tests also run on Windows, where a file that is open can't be deleted.

## [0.19.0+20] - 2026-12-26
Test build, signed with a test key. Not for giving to members. The iPhone app needs a Mac.

### Fixed
- The Android build itself, which nobody had run since 0.3.1: it stopped with Java 17, and on Windows when the project is on another drive than C:.

### Added
- iPhone: chats stay out of iCloud and computer backups, and can be saved while the screen is locked. Alerts through Apple. Nothing of it has run on an
  iPhone yet: `docs/iphone.md`.

## [0.18.0+19] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Me: "Delete my account". It asks the club. For 7 days the member can take it back. Google Play asks for such a way.
- `scripts\build_apk.ps1 -Bundle` makes the `.aab` file that Google Play wants, with the same checks as the APK.

### Needs
- Database step `032_close_account.sql`. Until then the page points to the website.

## [0.17.0+18] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat: edit your own message for 15 minutes. Everybody sees "edited". A report shows staff what it said before.
- Chat: type @ and pick a name. The list of chats shows an @ until that person has read it.
- Chat: staff pin one message on top of a group. People who are added later see it too.

### Needs
- Database step `031_chat_more.sql`. Until then nothing new shows.

## [0.16.0+17] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat: members write to the club. Before the chat opens the app says that all staff can read it and answer in it.
- Chat: staff write to one person, from the list or from a name in a group. Members can't write to each other this way.
- When somebody isn't on the staff any more, the club chats go from their phone, with their photos and the safety copy.

### Needs
- Database step `030_chat_direct.sql`. Until then the new buttons don't show.

## [0.15.0+16] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat: voice messages, 2 minutes at most. Tap the microphone, speak, send. Or stop first and listen.
- A call, the screen going dark or a crash keeps what was said. It waits in its chat until you send or delete it.
- Playing: go to any place, 1x, 1.5x and 2x, and a dot until you have played it. Only your phone knows that.
- Staff listen to a reported voice message inside the report.

### Needs
- Database step `029_chat_voice.sql`. Until then the microphone doesn't show.
- The phone asks for the microphone at the first tap on it, never before.

## [0.14.0+15] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat: photos and documents. A photo is made smaller and where it was taken is left out. PDF, Word, Excel, PowerPoint and text, 10 MB at most.
- Each phone keeps one copy of a file, however many chats it is in. "My files" in Chat settings shows them all, with "Erase from this phone".
- Send on, save or share, and ask again for a file that isn't on this phone.
- Staff: a picture for a group, a reported file, and "Remove this file everywhere".

### Changed
- The camera's text on iPhone says that it also takes photos for chat. The app still never asks to look through your photos.

### Needs
- Database step `028_chat_files.sql`. Until then the button to send a file doesn't show.

## [0.13.0+14] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- "There is a newer app" on Home and in Me, and a page at the start when the club says that a version is too old. That page can always be passed.
- The app's version and the privacy notice in Me, and the privacy notice at login.
- The release can be signed with the club's own key (`scripts/make_key.ps1`).

### Needs
- Works after database step `026_phone_app.sql`. Until then nothing of it shows.

## [0.12.0+13] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat alerts on Android: "New message" while the app is closed, never the words. Each member turns them on. A tap opens the chat.

### Needs
- Database step `025_chat_alerts.sql`, the function `chat-alert`, and the club's Firebase file (`docs/chat-alerts.md`).
  Without them nothing of it shows, and the app builds and works as before.

## [0.11.0+12] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat: report a message, block a member, and the chat rules before the first message.
- Staff: handle reports, remove a message, stop somebody from writing, pause all chat.

### Needs
- Works after database step `024_chat_care.sql`. Until then nothing of it shows, and chat works without it.

## [0.10.0+11] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Chat in groups. Staff open a group and choose who is in it and who may write. Send, reply, copy, delete for me or for everyone, and see who has read a message.
- The chats are kept only on the phone, encrypted. They open without a connection, and what is written then goes out later.
- Chat settings: a lock with the phone's fingerprint, face or PIN, and the second phone.
- Me > Log out everywhere, for a lost phone. Log out asks whether the chats stay on the phone.

### Changed
- With chat, the bar at the bottom shows Chat, Scan, Home, Offers and Me. Top up is a tile on Home. While chat is off, both are as before.

### Needs
- Works after database step `023_chat.sql`, for members who have the permission "Use chat". Until then nothing of it shows.

## [0.9.0+10] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Two-step login for staff who set it up on the website: after the password the app asks for the 6 digits of their authenticator app, or a recovery code when the phone is lost. "Not now" opens the app as a member sees it.

### Needs
- Works after database step `022_two_step_login.sql`. Until then nothing asks for a code.
- Setting it up, recovery codes and phones are on the website, under Profile.
- Older versions can't ask for the code: staff who use it see there what a member sees.

## [0.8.0+9] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Changed
- The login is kept in the phone's key store. It moves over at the first start, so nobody has to log in again.
- Android no longer copies the app's data to a backup or to a new phone. On a new phone you log in.

### Needs
- Nothing. Database step `021_safety_fixes.sql` works with this version and with every older one.

## [0.7.0+8] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Introductions: introduce two members to each other, or ask the owner of a member company for one from the company's page. Both say yes first, and each chooses which contact details to share. Then call, WhatsApp or email with one tap, and say thank you.
- Deals: record a deal with somebody you were introduced to. The other member confirms it or says what is wrong. Amounts are kept exactly as typed.
- Companies, Introductions and Deals share one page with three tabs. A number shows what waits for you, and Home has a line about it.

### Needs
- Works after database step `020_introductions_deals.sql`. Until then the app doesn't show it.
- Staff see all introductions, and note the club's commission, on the website.

## [0.6.0+7] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Use your points: swap points for a reward from the club or an offer from a partner, with the points PIN. It has a row on Home and in Me, and shares the Offers tab with My offers, whose codes use no points.
- What you swapped for has a code and a QR to show at the counter. You can cancel a club reward until it is used, and mark a partner's offer as used while the partner watches.
- Staff, and the owner of a partner company for its own offers, scan or type a member's code, see what it is and confirm it once.
- Topping up a member asks for a reason from the club's list. Taking points back still asks for typed words.
- Admin, Check shows how many points are used up for rewards and offers.

### Needs
- All of this works after database step `019_club_rewards.sql`. Until then the app doesn't show it, and a top-up asks for no reason.
- Staff add rewards, partners and reasons, and cancel a member's reward, on the website.

## [0.5.0+6] - 2026-12-26
Not built yet: the APK is made when the owner asks for one.

### Added
- Member companies: find a member by profession or service, open the company, then call, WhatsApp, email or open its website with one tap. It has its own row on Home and in Me.
- My companies: list your own companies, see what staff wrote, change, hide or delete them. Staff check them on the website.
- A member whose password an admin reset is asked for a new one before anything else opens, as on the website.

### Fixed
- Long labels wrap inside their tag, where they ran out of it on a narrow phone with large text.

### Needs
- Member companies work after database step `018_member_companies.sql`. Until then the app doesn't show them.

## [0.4.0+5] - 2026-12-26
Test build, signed with the debug key. Not for giving to members.

### Added
- The club can turn News, My offers and points between members on or off for everybody, on the website under Settings > Features. The app hides a feature that is off. While My offers is off, its place in the bar shows History.
- Scanning another member's Receive code while sending is off says so before asking for the PIN. Topping up a member goes on.

### Changed
- In Admin, the switch that stops all points by QR says that it stops top-ups too.

### Needs
- The switches work after database step `017_feature_switches.sql`. Until then every feature shows as before.

## [0.3.1+4] - 2026-12-26
Test build, signed with the debug key. Not for giving to members.

### Changed
- The app uses the club's database in Singapore. Log in again once, with the same password. Versions before this one still use the old database in Ireland, so remove them.

## [0.3.0+3] - 2026-12-25
Test build, signed with the debug key. Not for giving to members.

### Added
- New look in the club's sky blue, with the new anchor logo and app icon.
- A bar at the bottom with Top up, Scan, Home, Offers and Me. It stays on all five pages. The camera is on only while Scan is open.
- Home shows your Earth Card, four shortcuts (Send, Receive, News, Offers) and your last five point movements. The eye button hides your balance everywhere in the app until you close it.
- Top up: choose an amount and show the code to a club admin, then see your new balance. Admins choose between topping up a member, asking for stock, and their own points.
- News from the club, with links that open in your browser.
- My offers: the promo codes for your element, with Redeem.
- Display name: choose the name on your own card. Other members still see your registered name and Earth Card ID when points move.
- Card design: choose one of five looks for your card.

### Changed
- Me is a page of its own, in sections: My card, Points, Club, Admin and Account. Log out asks first.
- History is grouped by day.
- When something is switched off, a tap on it says why. Without a points PIN, Send leads you to setting one.

### Fixed
- After paying a scanned code, the balance on Home is up to date straight away.
- A code used in its last seconds no longer says it expired. "Expired" is shown only when the club's server says so, and if the app can't check, it tells you to look at History.
- Paying, topping up or giving stock again after a lost connection can't move the points twice. The app says when something may have gone through.
- A payment that is under way can't be changed or left halfway.
- Leaving while a code is being made cancels it. If a Send code couldn't be cancelled, the app says when your points come back.
- Home and Admin say when the figures or the list may be old.
- Admins without permission to top up members can no longer end up paying from their own points through "Scan a member's code".
- News links that hide their real address behind an @ are shown as plain text.
- The camera stops when the app goes to the background.

### Needs
- Display name and Card design work after database step `016_member_card.sql`. Until then the app says they aren't switched on yet.

## [0.2.0+2] - 2026-12-25
Test build, signed with the debug key. Not for giving to members.

### Added
- Admins who scan a member's Receive code can top it up from their top-up stock, or pay from their own points. A Super Admin's top-up creates new points.
- Admins see their top-up stock on the home screen and can ask a Super Admin for more with a code.
- A Super Admin can give or take back an admin's top-up stock.
- History shows top-ups, top-up stock and membership points.
- The points check also shows who created points and how many are in admins' top-up stock.

### Changed
- An admin needs their 6-digit points PIN to add or take back points or stock.
- Actions you don't have permission for are hidden or switched off.

## [0.1.0+1] - 2026-12-19
### Added
- First version of the phone app: points transfers by QR code, with balance, Receive and Send codes, scanning, history and admin tools.

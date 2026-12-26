# 4. Answers for Google's forms

Drafts for [step 5](2-step-by-step.md#step-5-fill-in-the-forms), made on 26 December 2026 from the code of app 0.18.0. **You check and send them:** they are
statements in your name. If the app changes, change this file first.

## Permissions in the app

| Permission | What for | When the phone asks |
|---|---|---|
| Internet, network state | Everything | never |
| Camera | Read a QR code; take a photo in chat | at the first scan, or the first photo from the camera |
| Microphone | Voice messages | at the first tap on the microphone |
| Notifications | "New message" while the app is closed | only after "Turn on" in Chat |
| Fingerprint or face | Lock for chat, and the points PIN | the phone checks it, we get only yes or no |
| Keep awake | An arriving alert | never |

**Not there, on purpose:** photos, files, contacts, location, phone calls. A photo or document comes from the phone's own picker, one at a time.
If the Console asks about an **advertising ID**, answer no. The app has no ads and no code that counts visitors.

## Data safety

- **Does the app collect or share data?** Collects: yes. Shares with other companies: no. Supabase (database) and Google (alerts) work for the club, which
  Google doesn't count as sharing.
- **Encrypted on the way?** Yes, all of it.
- **Can users ask for deletion?** Yes: in the app under Me > Delete my account, and on the web page `#delete-account`.

| Kind | Collected | Needed or optional | Why |
|---|---|---|---|
| Name, email, phone number | yes | needed | account |
| User ID (Earth Card ID number) | yes | needed | account |
| Other personal details (nationality) | yes | needed | account, statistics of the club |
| Other financial information (points and their movements) | yes | needed | the app's work |
| Other in-app messages | yes | optional | the app's work. They wait on the server until each phone has them, 30 days at most |
| Photos, files and documents, voice recordings | yes | optional | the app's work. Locked with a key for each file, 14 days at most |
| Other content people write (company pages, introductions, deals) | yes | optional | the app's work |
| Device or other IDs (address for alerts) | yes | optional | alerts |
| Location, contacts, calendar, health, web history, crash reports, advertising | **no** | | |

## Financial features

Tick **reward points / loyalty**. Text for the box, if there is one:

> Members collect loyalty points of one private club. Points can't be bought in the app and can't be exchanged for money. Members can give points to
> another member of the same club, and swap them for rewards from the club and its partners.

**Not decided:** whether Google calls giving points a money transfer. If it does, the switch "Points between members" turns that part off for everybody
without a new version.

## Age rating

- App type: communication, or "all other". Members write to each other: **yes**. Can they share photos and voice: **yes**. Can they report and block: **yes**.
- Is it only for invited or approved people: **yes**, staff approve each member. Violence, sex, drugs, gambling: **no**. Do people buy anything with real money: **no**.
- Shares a place with others: **no**.

## People who write to each other

Google asks for these four. All are there:

| Asked for | Where |
|---|---|
| Rules that people accept before they write | Chat shows the club's rules. "I agree" is needed before the first message |
| Report a message or a person | Menu of each message > Report |
| Block a person | Tap a name > Block |
| Somebody who acts on reports | Website > Chat > Reports, and in the app for staff. Write there how fast you answer |

## Other forms

| Form | Answer |
|---|---|
| Ads | none |
| Target age | 18 and older, unless the club takes younger members |
| Health | no health features |
| News app | no. News is only from the club to its members |
| Government app | no |

## Sign-in details for the reviewer

Google's reviewer needs a login that always works. **You make it and type the password into the Console. It never goes into this repository.**

1. Website: register a member with an email of the club, for example `review@` your own address. Approve it. Not staff, so no two-step login.
2. Give it 100 points, and set a points PIN in the app.
3. Put it into one chat group, "Welcome", with a staff member who writes two lines. Not a group with real talk.
4. In the Console, under **Sign-in details**, paste this and fill in the blanks:

> AnchorClub is an app for approved members of one club. Nobody can use it without an account that staff approved.
> Email: ____  Password: ____  Points PIN: ____
> 1. Log in. Home shows the member's card and points.
> 2. Receive shows a QR code. Send asks for the PIN. To see a transfer you need a second phone; the video link shows it: ____ (optional)
> 3. Chat: accept the rules, open the group Welcome, write a message. Tap the three dots beside a message to report it. Tap a name to block somebody.
> 4. Me > Delete my account asks for the account to be deleted. Please don't press "Ask to delete", or we have to make a new login for the next review.

**Leave this account alone after the first review.** Google comes back for later versions.

# 2. Step by step to Google Play

Tick a box by changing `[ ]` to `[x]`. **You** = the owner. **Claude** = whoever builds the app. Google sometimes renames its buttons, so the words on
the screen may differ a little.

**Before you start:** [stage 11](../roadmap.md#stage-11-first-member-version-on-android) is finished, and nothing under
[Missing](1-check-before-you-start.md#missing) for stage 11 is left.

| Step | Who | Cost | Waiting time |
|---|---|---|---|
| 1. Open the account | You | US$25 once | D-U-N-S up to 30 days; Google's identity check isn't stated |
| 2. Get the app ready | Claude | - | - |
| 3. Create the app | You | - | - |
| 4. Hand over our key | You and Claude | - | - |
| 5. Fill in the forms | You | - | - |
| 6. Make the store page | Claude, you approve | - | - |
| 7. Test with a few people | You | - | May skip Google's normal review |
| 8. Closed test | You | - | Personal account: 14 days |
| 9. Publish | You | - | Usually 7 days or less |
| 10. When chat is added | You and Claude | - | A new review |

## Step 1. Open the account

- [ ] Choose [company or personal](1-check-before-you-start.md#company-or-personal-account).
- [ ] Company only: get the D-U-N-S number. It is free.
- [ ] Use a Google login that will stay with the owner, not one person's private email. Turn on two-step login.
- [ ] Go to [play.google.com/console](https://play.google.com/console), sign up and pay the US$25.
- [ ] Do Google's [checks](https://support.google.com/googleplay/android-developer/answer/10841920): ID, email and phone. A company also shows a
      company paper and its website. A new personal account also needs a real Android phone.

**It worked when:** the Console shows no open identity check.

## Step 2. Get the app ready

- [ ] Build the `.aab` file on the PC: `scripts\build_apk.ps1 -Bundle` in `mobile`. It stops without our own key, and when the version was built before.
- [x] The privacy policy is linked inside the app, and its page is public: `#privacy`.
- [x] A public web page where a member can ask for deletion: `#delete-account`.
- [ ] You: one approved test member for Google's reviewer, not an admin ([how](4-forms.md#sign-in-details-for-the-reviewer)).
- [ ] You: open both web pages on a phone, without logging in.

**It worked when:** both pages open for anyone, and the test member can log in to the app.

## Step 3. Create the app

- [ ] In the Console, press **Create app**.
- [ ] Name: `AnchorClub` (30 characters at most). Choose the language, **App**, **Free** and a contact email.
- [ ] Read and accept Google's terms. Only you can do this.

**It worked when:** the app has its own Dashboard with a list of tasks.

## Step 4. Hand over our key

**The most important step.** It can't easily be undone.

- [ ] Open [Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756) **before** the first upload.
- [ ] Choose to use **our own key**, not a key made by Google. Claude prepares the file Google asks for.
- [ ] Keep our two copies of the key. Never put it in the repository, an email or a chat.

**It worked when:** the fingerprint (SHA-256) that the Console shows for the app signing key is the same as the one on our APK.

## Step 5. Fill in the forms

They are under **App content**, and on the Dashboard's list. The draft answers are in [4-forms.md](4-forms.md). You check and send them.

- [ ] **Privacy policy:** the web address from step 2.
- [ ] **Sign-in details:** the test member's email and password, and how to try the app.
- [ ] **Ads:** none.
- [ ] **Age rating:** answer the questions. Members can write to each other.
- [ ] **Target audience:** adults, unless the club has younger members.
- [ ] **[Data safety](https://support.google.com/googleplay/android-developer/answer/10787469):** what the app collects, such as name, email, member number and points history.
      Claude checks the code and the libraries again first, also the one that reads QR codes.
- [ ] **[Financial features](https://support.google.com/googleplay/android-developer/answer/13849271):** reward points. Use the lawyer's answer on points sent between members.
- [ ] **[Health](https://support.google.com/googleplay/android-developer/answer/14738291):** no health features. The form is still needed.
- [ ] Anything else on the Dashboard, for example advertising ID, government or news. Whether these appear isn't confirmed.

**It worked when:** no task on the Dashboard is open.

## Step 6. Make the store page

[Google's sizes](https://support.google.com/googleplay/android-developer/answer/9866151):

Words and pictures are ready in [5-store-page.md](5-store-page.md).

- [ ] Icon: 512 x 512, PNG, up to 1 MB.
- [ ] Banner ("feature graphic"): 1024 x 500, JPEG or PNG without see-through parts.
- [ ] 2 to 8 phone pictures, each side 320 to 3,840 pixels. Made-up members only.
- [ ] Short text: up to 80 characters. Full text: up to 4,000.
- [ ] Say clearly that only approved AnchorClub members can log in.

**It worked when:** the preview looks right to you.

## Step 7. Test with a few people

- [ ] Upload the `.aab` file to **Internal testing**.
- [ ] Add [up to 100 people](https://support.google.com/googleplay/android-developer/answer/9845334) by email, and send them the link.
- [ ] On a phone that already has the APK version, install from Google Play **without removing the app**.

**It worked when:** that phone updates, stays logged in, and one small top up works.

## Step 8. Closed test

- [ ] Upload to **Closed testing** and add the testers.
- [ ] New personal account: at least **12 testers stay joined for 14 days in a row**. Ask 15 to 20, because some will leave.
- [ ] Personal account: press **Apply for production** and answer Google's questions on the test: who tested, what they said, what you changed.

**It worked when:** the Console lets you open **Production**.

## Step 9. Publish

- [ ] Choose the countries where members live. This limits places, not people. The login is what keeps others out.
- [ ] Send the version to **Production** and wait for the review.
- [ ] If Google says no, read the reason, fix that one point and send it again.
- [ ] The first release goes to everyone at once. Only [later updates](https://support.google.com/googleplay/android-developer/answer/9859348) can go out in small steps.

**It worked when:** a member finds AnchorClub in the Play Store and installs it.

**For every update after that:** higher version number, changelog, internal test first, then Production.

## Step 10. When chat is added

With the owner's order of 26 December 2026, chat is in the app before the first review ([stage 17](../roadmap.md#stage-17-chat-opens-to-android-members)).
So do this together with steps 5 and 6.

- [x] The app has terms to accept before the first message, **Report**, **Block**, and staff who handle reports
      ([Google's rule](https://support.google.com/googleplay/android-developer/answer/9876937)).
- [ ] Do the age rating again, because members can now write to each other.
- [x] Data safety and the privacy policy name messages, photos, files and voice.
- [ ] Give the reviewer's test member a group to look at.

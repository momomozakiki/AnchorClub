# 1. Check before you start

What Google asks for, and where AnchorClub stands. The app checked is the test build **0.3.0+3** of 25 December 2026.

## Ready

| Google asks for | AnchorClub | How it was checked |
|---|---|---|
| Built for [Android 16, level 36](https://developer.android.com/google/play/requirements/target-sdk) or higher | Level 36 | Read from the built APK |
| Works with [16 KB memory pages](https://developer.android.com/guide/practices/page-sizes) | Yes, all 64-bit parts | Read from the built APK |
| Only the permissions it needs | Camera, internet, network state | Read from the built APK |
| Nothing sold in the app against the [payments rules](https://support.google.com/googleplay/android-developer/answer/9858738) | Nothing is sold in the app | The app's code. Google's page doesn't mention loyalty points |

## Missing

| Google asks for | Today | How to fix it | Who | Stage |
|---|---|---|---|---|
| The app signed with our own key | Signed with a test key | Make one key, keep two safe copies, use it from the first member version on | Claude makes it, you keep it | [8](../roadmap.md#stage-8-first-member-version-as-an-apk-without-chat) |
| An [app bundle](https://developer.android.com/guide/app-bundle) (`.aab` file) | The build script makes an APK only | Add the bundle to the script | Claude | 9 |
| A [privacy policy](https://support.google.com/googleplay/android-developer/answer/9859455) on a public web page, **and** a link to it inside the app | The website's page still says "Template". The app has no link | An adviser checks the words. Then change the page and add the link | You and an adviser, then Claude | 1, 9 |
| A login for Google's reviewer | None | Make one approved test member with a few points. Write how to log in and what to try | Claude, you approve | 9 |
| The store page: icon, banner, pictures, words | Only the icon picture exists | Make them from the real app | Claude, you approve | 9 |
| The forms | None filled in | [Step 5](2-step-by-step.md#step-5-fill-in-the-forms) | You, with Claude's draft answers | 9 |

## Not certain

| Question | What Google says | What we do |
|---|---|---|
| **Do points sent between members count as a money transfer?** | Every app must fill in the [financial features form](https://support.google.com/googleplay/android-developer/answer/13849271). It lists reward points, and also money transfer. It doesn't say where our case belongs | Ask the lawyer first. Declare the points honestly, and explain: not bought with money, no cash out |
| **Must we use a company account?** | A company account is [required for financial products and services](https://support.google.com/googleplay/android-developer/answer/13634885). Loyalty points aren't mentioned | A company account is the safe choice |
| **Must members be able to ask for deletion?** | [The rule](https://support.google.com/googleplay/android-developer/answer/13327111) is for apps where people make an account, or that send them outside to make one. Ours only has a login | Make a simple web page to ask for deletion anyway |
| **Does the News page count as a news app?** | Not confirmed | Answer honestly if the form asks: club news only |

## Company or personal account

| | Company | Personal |
|---|---|---|
| Fee | US$25 once | US$25 once |
| Needs | A registered company, a D-U-N-S number, a website | Your ID, a real Android phone |
| Waiting | D-U-N-S: up to 30 days | At least 12 testers for 14 days in a row |
| [What the public sees](https://support.google.com/googleplay/android-developer/answer/13628312) | Company name, address, email, phone | Your legal name, country and email. The full address only if the app earns money on Google Play |
| Fits a points app | Yes | Risky, if Google calls it a financial service |

**Advice: a company account, in the name of whoever will own the club's system.**

## Three traps

1. **The key.** When Google asks about signing, give it **our own key**. If Google makes a new one, the Play version is expected not to install over the
   APK version. Members would have to remove the app first. Once chat exists, that erases their chats.
2. **The app's id,** `club.anchorclub.anchorclub_mobile`, can't change after the first upload.
3. **Chat changes the answers.** With chat, Google asks for terms, reporting, blocking and moderation. See
   [step 10](2-step-by-step.md#step-10-when-chat-is-added).

## If we never use Google Play

Members can install the APK file. Google is also starting to check the developers of apps outside its store:

- It began on 30 September 2026 in four countries, **Singapore included**. Malaysia isn't named. The rest of the world follows in 2027
  ([guide](https://developer.android.com/developer-verification/guides.md.txt)).
- Google's newest dated answer (15 July 2026) says an app installed directly from a file is
  [not affected yet](https://developer.android.com/developer-verification/guides/faq.md.txt). Other Google pages are less clear. **So test the
  file on a normal phone in Singapore first.**
- Being checked outside Google Play costs US$25. A checked Google Play account already counts.

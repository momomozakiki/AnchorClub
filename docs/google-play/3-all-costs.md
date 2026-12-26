# 3. All costs

Every fee for the whole app to work, not only Google Play. **US dollars, before tax.** Read on the companies' own price pages on
**25 December 2026**, unless it says "not confirmed". Prices change, so open the link before you pay.

## In total

Without the lawyer, with a `.com` address:

| Choice | First year | Each year after |
|---|---|---|
| **Smallest:** Google Play, free database | about **$37** | about **$12** |
| **Advised:** Google Play, paid database | about **$337** | about **$312** |
| **Advised, plus iPhone** | about **$436** | about **$411** |

How it adds up: Google $25 once + address $11.81 a year + database $25 x 12 = $300 a year + Apple $99 a year.

**Why the paid database is advised:** the free one has no automatic backups, and it stops after a week without use. If something breaks, members' points
could be lost.

## To have the Android app working

| What | What it is for | Fee | Starts | Price page |
|---|---|---|---|---|
| Google Play account | The app in the store | **$25 once** | stage 22 | [Google](https://support.google.com/googleplay/android-developer/answer/6112435) |
| Database and login: Supabase Pro | Members, points, News, later chat. Daily backups kept 7 days | **$25 a month** | stage 11 | [Supabase](https://supabase.com/pricing) |
| Web address, `.com` | The website, the app file, the privacy page | **$11.81 a year** | stage 10 | [Porkbun](https://porkbun.com/products/domains) |
| Website hosting: Cloudflare | Keeps the website online | **$0** | stage 10 | [Cloudflare](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/) |
| Sign-up emails: Resend | "Confirm your email" | **$0** up to 3,000 a month and 100 a day. Then $20 a month | stage 10 | [Resend](https://resend.com/pricing) |
| Lawyer or adviser | Points, privacy, chat | **Ask for a quote** | any time | - |

Other addresses: `.club` $15.96 and `.app` $14.93 a year. `.sg` and `.com.my`: not confirmed.

## Free today, while testing

| What | Fee | Its limits |
|---|---|---|
| Supabase Free | $0 | [2 projects, 500 MB database, 5 GB traffic a month](https://supabase.com/pricing). No automatic backups. Stops after 1 week without use |
| GitHub Pages, today's website | $0 | [Its rules](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits) don't allow running an online business or handling passwords. Our site has a login, so stage 10 moves it |
| GitHub, for the code | $0 | Free while the repository is public |

## For chat, later

| What | Fee | Starts | Price page |
|---|---|---|---|
| Alerts on the phone: Firebase | $0 | stage 16 | [Firebase](https://firebase.google.com/pricing) |
| Test database | $0 in a free organisation of its own. About $10 a month if it sits beside the paid one | stage 12 | [Supabase](https://supabase.com/docs/guides/platform/manage-your-usage/compute) |
| Traffic for photos and voice | Included up to 250 GB a month. Then $0.09 a GB | stage 18 | [Supabase](https://supabase.com/pricing) |

The chat plan expects a club of 200 people to stay well inside the paid plan ([how it was worked out](../chat/checks.md)). Those numbers are guesses.

## For iPhone, later

| What | Fee | Starts | Price page |
|---|---|---|---|
| Apple developer account | **$99 a year** | stage 23 | [Apple](https://developer.apple.com/programs/enroll/) |
| Building without a Mac: Codemagic | $0 for 250 minutes a month, for a personal account. Then $0.095 a minute | stage 23 | [Codemagic](https://docs.codemagic.io/billing/pricing/) |
| An iPhone to test on | $0 if you can borrow one | stage 23 | - |

Voice messages are planned to be tested between Android and iPhone, so they need this part too.

## Optional

| What | Fee | Price page |
|---|---|---|
| WhatsApp alert for each new sign-up: Formspree. **Switched off today** | $0 up to 50 a month. Then $15 a month, or $10 a month paid yearly. That WhatsApp is in the free plan isn't confirmed | [Formspree](https://formspree.io/plans) |
| Stop robot sign-ups: Turnstile | $0 | [Cloudflare](https://developers.cloudflare.com/turnstile/plans/) |
| D-U-N-S number, for a company account | $0 | [Google](https://support.google.com/googleplay/android-developer/answer/13628312) |
| Developer check for apps outside Google Play | $25, only if we never open a Google Play account | [Google](https://developer.android.com/developer-verification/guides/faq.md.txt) |
| Our own address for the database | $10 a month. Not needed | [Supabase](https://supabase.com/pricing) |

## Not in these totals

- **Tax.** Supabase adds tax by billing address. The rates for Singapore and Malaysia, and tax on the other fees, aren't confirmed.
- **A share for Google.** [Google takes a fee](https://support.google.com/googleplay/android-developer/answer/112622) on things sold through the app. We sell nothing in it. This changes if we ever do.
- **Business use of Cloudflare's free plan.** No ban was found, but their terms weren't read. Read them before stage 10.
- **The earlier private cost plan** linked in the main [README](../../README.md). It couldn't be opened for this page. Compare the two.

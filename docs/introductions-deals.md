# Introductions between members, and deal records

**What you get:** a member or the staff bring two members together. Both must say yes before either sees how to reach the other. If they do business, they can
record the deal, both confirm it, and staff note the club's commission. On the website and in the phone app. **Built and tested on 26 December 2026.**
Live since that day: [go-live-features.md](go-live-features.md).

The owner's rule (26 December 2026): "club will not join the contract or collect any money". So the app only records. The contract is between the two
members, they pay each other directly, and the club sends its invoice outside the app. No points are given for an introduction or a deal.

## What each person can do

| Who | Can |
|---|---|
| Member | Introduce two other members; ask the owner of a member company for an introduction; say yes or no; choose which contact details to share; stop sharing later; say thank you once; record a deal with somebody they met this way; confirm it, or say what is wrong |
| Staff (admins, Super Admins, Developer) | Introduce two members for the club; see who introduced whom and what each answered, without the contact details; stop an introduction with a reason (website) |
| Super Admin, Developer | See every deal; record, correct, settle and cancel one; note the commission and the invoice; save the list as a file for Excel (website); turn **Introductions** and **Deal records** off, each by itself, under **Settings > Features** |

Admins don't see deals at first, because the amounts are private. A Super Admin can allow it with "See every deal and its amount, and note commission and invoices" under
**Settings > Permissions**. Both switches start **on**, as every feature does.

## How it works

```
 Somebody starts it           Each of the two                     Together
 ┌──────────────────┐   asks  ┌─────────────────────────┐  both   ┌──────────────────────────┐
 │ staff, a member, ├────────►│ reads who asks and why, │  yes    │ see each other's name    │
 │ or a member who  │         │ then yes or no within   ├────────►│ and the contact details  │
 │ asks a company   │         │ 30 days                 │         │ each of them typed       │
 └──────────────────┘         └───────────┬─────────────┘         └───────────┬──────────────┘
                                          │ no, or no answer                  │ if they do business
                                          ▼                                   ▼
                               it ends. Nobody is told        one records the deal, the other confirms.
                               who said no                    Staff note the commission and the invoice
```

- **Before both say yes**, each sees only what the starter knew: a company name, or the name that was typed. Never the whole name or a contact detail.
- **Contact details** are typed at the yes. They start with what is in the account, and the member changes or empties them. At least one is needed. A later
  change of the account doesn't change them.
- **By Card ID**, the starter types the number and at least two of the names on the card, so nobody can go through the numbers to find names.
- A deal belongs to one introduction. The other member confirms what the first one typed. After any correction both confirm again.
- Tables: `introductions`, `introduction_sides`, `deals`, `deal_changes`, `deal_currencies`. All closed: everybody goes through functions, so the database
  decides, not the screen.
- Four permissions: `introductions.use`, `introductions.manage`, `deals.use`, `deals.manage`.
- In the menu it is one entry with three tabs: **Companies**, **Introductions**, **Deals**. A number shows what waits for the member.

## When something changes

| What happens | Introductions | Deals |
|---|---|---|
| **Introductions** is turned off | No new one and no yes. A no, a stop and the list still work, and those who met still see each other | Go on |
| **Deal records** is turned off | Go on | No new one from a member. One already recorded can still be confirmed or corrected. Staff go on |
| 30 days pass without both answers | It ends, and what was typed to share is deleted | - |
| Somebody stops sharing | Both sides' details are deleted for good | Kept |
| A member is suspended | They can do nothing and their details are hidden | Kept. Staff can settle it for them |
| A member has a temporary password | Nothing until they choose their own | Same |
| An account is deleted | Their side and their details are deleted | The deal keeps the name, for the club's books |

## Logic and flow check

Looked at before building, then tried on the finished work.

| What could go wrong | What was done |
|---|---|
| Somebody collects contact details by asking everybody | Nothing shows before both say yes. At most 10 waiting and 20 a day for each member |
| A member asks again and again after a no | 90 days pause for the same two. Not for staff, nor for the one who said no |
| The starter puts a phone number or email into the reason, so the yes means nothing | Refused, with the reason |
| "Not now" makes bad blood | The others read "Not this time". Only staff see who answered what |
| Both answer at the same moment, or a double tap | One at a time in the database, and each new one has a one-time key |
| Two introductions of the same two run side by side | One at a time |
| A deal with an amount rounded wrong | Amounts are kept exactly as typed. Too many decimals is refused, never rounded |
| Totals in several currencies added together | Never. Each currency has its own total |
| One side confirms, then the other changes the amount | Each version has a number (`rev`). The answer is refused and the new one shows |
| A confirmed deal is changed later | Only staff can, with a reason. Both confirm again, the commission is cleared and the history keeps everything |
| Staff note a commission on their own deal | Somebody else must, unless it is a Super Admin, or a club with one person in charge would be stuck |
| A deal dated before the introduction, or in the future | Refused |
| Text that Excel would run as a formula, in the saved file | Made harmless |
| The website or the app is newer than the database | The feature stays hidden |
| Step 014, 018 or 019 is run again | Run the later ones again after it. Their last lines say what to do |

## Decisions, with the reason

| Decided | Why |
|---|---|
| A member can ask a company's owner directly, without staff in between | The company chose to be found, and the owner still says yes or no |
| A "thank you" is words, once, without points | The owner said no points here, and points for bringing business would need rules of their own |
| The one who introduced never sees the deal | It is the business of the two members and the club |
| Staff type the commission; the app works out nothing | The rate stands in the club's agreement, and it differs by kind of deal |
| Members don't see the commission in the app | The invoice tells them. A half-finished number would only raise questions |
| No minimum, no list of allowed kinds of deals | The club decides which deals it takes a commission for. The switch is there for the rest |
| Staff work with it on the website only | It is desk work, like companies and rewards |
| Nothing is sent by WhatsApp or email | A number in the menu and a line on Home show what waits. Alerts come with [stage 16](roadmap.md#stage-16-alerts) |

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database, over Supabase's own login and API programs, with fake members | `supabase/tests/run_introduction_tests.sh` (Docker) | 141 of 141 |
| Older database tests, and every app call against the database | The other `supabase/tests/run_*.sh` and `test_golive.sh` | All pass |
| Going live from step 016 and all the way back | `supabase/tests/rehearse_golive_features.sh` (Docker) | 28 of 28, and 37 of 37 with the calls of the older website and app after each step |
| The database tests of 017 to 020 again with new tables open at first, as the live project makes them | `OPEN_DEFAULTS=1` before each command | All pass |
| Website rules, pages and demo mode, both switches in both positions | `bun test tests/`, `npm run build` | 128 of 128 |
| The built website against a local Supabase, clicked through in a simulated page: before and after 020, from the first question to the invoice, both switches off and on | Not in the repository | 39 of 39 |
| Phone app | `cd mobile && flutter analyze && flutter test` | No issues, 192 of 192 |

**Not tested:** a real phone, and the new phone screens against a real database.

## The way back

To only stop new ones, turn **Introductions** or **Deal records** off under Settings > Features. Nothing is lost.
To remove it, run `supabase/undo/020_introductions_deals.sql`. What was recorded stays in closed tables, so running 020 again brings it back.
If 019, 018 and 017 are to go too, undo 020 first, then 019, 018 and 017.

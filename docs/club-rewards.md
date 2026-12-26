# Club rewards and partner offers

**What you get:** the club gives points for a reason from its own list, and a member swaps points for a reward from the club or an offer from a partner
the club approved, on the website and in the phone app. **Built and tested on 26 December 2026. Not live yet:** see [Putting it live](#putting-it-live).

Points are free, have no money value and are used up when they are swapped. Nobody receives them, a partner included. The app takes no payment: a member
who buys something from a partner pays the partner directly.

## What each person can do

| Who | Can |
|---|---|
| Member | Swap points for a reward or an offer with the points PIN; show its code or QR at the counter; cancel a club reward until it is used; mark a partner's offer as used in front of the partner |
| Owner of a member company that is a partner | Check a member's code for their own offers and confirm it, without seeing who the member is; see what was used with them |
| Staff (admins, Super Admins, Developer) | Confirm any code (website or app); cancel one with a reason, which gives the points back; add and change rewards, partners, offers and the reasons for giving points (website) |
| Super Admin, Developer | Turn **Club rewards** and **Partner offers** off, each by itself, under **Settings > Features**; choose who may do what under **Settings > Permissions** |

Both switches start **on**, as every feature does.

## How it works

```
 Staff                     Member                          At the counter
 ┌──────────────────┐      ┌──────────────────────┐        ┌─────────────────────────┐
 │ gives points for │      │ Use points:          │        │ staff, or the partner,  │
 │ a reason on the  ├─────►│ picks a reward,      │  code  │ checks the code, hands  │
 │ list             │      │ enters the PIN       ├───────►│ it over and confirms    │
 └──────────────────┘      │ (points are used up) │        │ (once, never twice)     │
 ┌──────────────────┐      └──────────┬───────────┘        └─────────────────────────┘
 │ adds rewards,    │                 │ club reward, not used yet
 │ partners, offers │                 ▼
 └──────────────────┘        cancel: points come back
```

- A swap makes a code of 8 characters (`ABCD-EFGH`). Its words, price and last day are copied at that moment, so a later change doesn't touch it.
- Tables: `point_reasons`, `partners`, `rewards`, `reward_claims`. All closed: everybody goes through functions, so the database decides, not the screen.
- Each swap and each return is one line in the points history (`reward_spend`, `reward_return`), and the balance check counts the used points.
- The PIN, the points history, the one-time keys, the permissions and the switches are the ones that were there already.

## How it fits with My offers

A member meets one place, **Rewards and offers**, with two parts:

| Part | What it is | Points |
|---|---|---|
| **Use points** | Rewards from the club and offers from partners | Used up |
| **My offers** | The promo codes for the member's element, as before | None. The page says so |

## Giving points

- Staff choose a reason from the list, by QR and from the member list. The first list: "Helped the club", "Came to a club event", "Used a club service",
  "Bought from a partner or member company". Staff change it under **Settings > Reasons for giving points**. A reason can have a usual number of points.
- The last one covers a member who bought from a provider: the member pays the provider outside the app, and staff may then give the member points.
- Taking points back, and giving stock to an admin, still ask for typed words.
- Nobody can give points to themselves, as before. An admin gives from their stock, as before.

## When something changes

| What happens | What a member has already | New swaps |
|---|---|---|
| Staff change the words or the price | Stays as it was | The new price. Somebody who still sees the old one is told to look again |
| Staff turn a reward or a partner off | Can still be used | Stopped |
| A feature is turned off | Can still be used, and the member keeps the way to it | Stopped |
| A partner's company is hidden, taken down or deleted, or its owner is suspended | Can still be used: staff confirm it or the member presses Use now | Stopped |
| The last day passes | "Ended". Points don't come back by themselves; staff can give them back | The place is free for somebody else |
| The member is suspended, or their points are on hold | Can't be used or cancelled until that ends | Stopped |
| **Pause all transfers** in the app | Can still be used, and staff can still cancel. A member's own cancel waits until the pause ends | Stopped |

## Logic and flow check

Looked at before building, then tried on the finished work.

| What could go wrong | What was done |
|---|---|
| A double tap, or the same swap from two phones | Each try has a one-time key, and the database takes one request of a member at a time. 8 at once: one swap |
| The answer gets lost after the swap | Trying again gives the same code and takes nothing more. Tried on the website and in the app |
| Two members want the last one | The reward is locked first, then the balance. 9 requests for the last one: one gets it |
| The balance goes below zero | Refused by the database. 8 swaps at once with points for one: one swap |
| A price changes while somebody looks at it | Each version has a number (`rev`). The swap is refused and the new price shows |
| A code is used twice | It is locked while it is confirmed. The second one reads when it was used |
| Somebody guesses codes | 31 to the power of 8 codes, only staff and partners can check one, and tries are limited each minute |
| Staff confirm or cancel their own reward | An admin can't. A Super Admin and the Developer can, or a club with one person in charge would be stuck |
| A member uses a partner's offer, then cancels for the points | Only staff can cancel a partner's offer |
| Points come back twice | A cancelled one can't be cancelled again |
| A partner learns who the member is | The partner sees the offer, never the name or Card ID |
| "No limit" shows as "None left" | Found by clicking through the built website, and repaired |
| A member uses their last one while the feature is off, and the page disappears before the partner sees "Used" | Found the same way. The page stays |
| An older app, which knows no reasons, tops up by QR | Works, and the history says "No reason chosen (older app)" |
| Step 014 or 018 is run again | Run 019 again after it. Its last lines say `OK` or `RUN 019 AGAIN` |
| The website or the app is newer than the database | The feature stays hidden, and a top-up asks for typed words as before |

**A fault that was there before:** the database refused every change of the points settings that came from the app, so **Pause all transfers** and the
limits could not be changed. The API Supabase puts in front of the database refuses a change without a `where`. Seen on a local copy made of Supabase's own programs;
the live project was not touched, so it is not confirmed there. Step 019 repairs it.

## Decisions, with the reason

| Decided | Why |
|---|---|
| Points are used up at the swap, not at the counter | Then a code is always paid for, and nobody can swap the same points twice |
| A partner may have no login | "Use now" lets the member mark an offer as used while the partner watches |
| Club rewards are confirmed by staff only | They hand it over, so they know it was handed over |
| Ended ones don't give points back by themselves | A last day would mean nothing. Staff can be kind |
| One for each member and 30 days to use it, unless staff type something else | Safe numbers to start from. No amount of points is filled in: the club decides those |
| Days are counted in Singapore time | The club's day, also Malaysia's |
| Nothing is deleted, only turned off | The history keeps its names, and a mistake can be undone |
| "Confirm sale" is a reason on the list, not a button for the partner | Only the club gives points |
| Staff add rewards and cancel on the website, and confirm in both | Setting up is desk work, like News and companies. Scanning needs the phone |
| The member sets the points PIN on the website too | Before, only the app could, and iPhone members have no app |
| No red dot for a reward that is ready | It would stay on for weeks. Home says how many are ready |

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database, over Supabase's own login and API programs, with fake members | `supabase/tests/run_reward_tests.sh` (Docker) | 123 of 123 |
| Older database tests, and every app call against the database | The other `supabase/tests/run_*.sh` and `test_golive.sh` | All pass |
| Website rules, pages and demo mode, both switches in both positions | `bun test tests/`, `npm run build` | 114 of 114 |
| The built website against a local Supabase, clicked through in a simulated page: before and after 019, reasons, partners, swap, lost answers, counter, cancel, both switches off and on | Not in the repository | 26 of 26 |
| Phone app | `cd mobile && flutter analyze && flutter test` | No issues, 175 of 175 |
| The phone app's own code against a local Supabase, before and after 019 | Not in the repository | Pass |

**Not tested:** a real browser, a real phone (so not one real scan of a reward's QR), and the live project.

## Putting it live

Only when the owner says so, after the new look, [step 017](feature-switches.md#putting-it-live) and [step 018](member-companies.md#putting-it-live).

1. **Database:** Supabase, project anchorclub-sg > SQL Editor > paste `supabase/migrations/019_club_rewards.sql` > **Run**. It must show six lines with
   `OK`. It is safe to run again.
2. **Website:** merge this branch right after. In between, a top-up on the old website needs one of the four reasons typed exactly; the message lists them.
3. **App:** build 0.6.0 when the owner asks for an APK. Older apps go on working, except **Admin > Top up** from the member list, which needs the same typed reason.
4. **Try it:** add a reward, give a TEST member points for a reason, swap, and confirm the code as staff.

**To hide it:** turn **Club rewards** and **Partner offers** off under Settings > Features. Nothing is lost.

**The way back:** run `supabase/undo/019_club_rewards.sql`. The feature is gone and any reason can be typed again. What was swapped stays in closed tables and in the
history, so running 019 again brings it back. If 018 and 017 are to go too, undo 019 first, then 018, then 017.

# Member companies

**What you get:** a member lists their company and its services, staff check it, and other members find it by profession or service and contact it with
one tap, on the website and in the phone app. **Live since 26 December 2026:** see [go-live-features.md](go-live-features.md).

There are no points and no payment in it. A member company can also become a partner with offers for points: [club-rewards.md](club-rewards.md).
A customer deals with the company directly, and the club takes no part in the sale.

## What each person can do

| Who | Can |
|---|---|
| Member | Search by profession, service or name; open a company; call, WhatsApp, email or open its website |
| Member with a company | List up to 5, change, hide, show again and delete them, and read why staff sent one back |
| Staff (admins, Super Admins, Developer) | On the website: approve, send back with a reason, take down with a reason, and read who did what |
| Super Admin, Developer | Turn the whole feature off under **Settings > Features**; choose who may use it or check companies under **Settings > Permissions** |

It starts **on**, as every feature does.

## How it works

```
 Owner               Staff (website)              Other members
 ┌───────────────┐   ┌─────────────────────┐      ┌───────────────────────┐
 │ types it,     │   │ Approve             ├─────►│ find it, open it,     │
 │ sends it      ├──►│                     │      │ contact the company   │
 └──────▲────────┘   │ Send back (reason) ─┤      └───────────────────────┘
        └────────────┼─────────────────────┘             ▲
   changes it and sends it again                         │
                                                         │
 An approved company that is changed ── the approved version stays here
 until staff approve the new words.
```

- `companies.live` is the version members see. `companies.draft` is what the owner sent and staff haven't approved.
- The tables are closed. Everybody goes through functions, so the database decides what each person gets, not the screen.
- The list holds no contact details. They come when one company is opened.
- The types of business and their search words are in the table `company_fields` ("lawyer" finds Legal). A new type is one row there.

## Who sees which contact details

| Detail | Other members | Staff who check |
|---|---|---|
| What the owner typed for this company (phone, WhatsApp, email, website, contact person) | Yes, when they open it | Yes |
| The owner's registered name and Card ID | **No** | Yes |
| The owner's own account phone and email | **No** | Only staff who may see the Clients page |

A box left empty isn't shown, and nothing is filled in from the member's account. At least one way to reach the company is needed.

## When something changes

| What happens | What members see |
|---|---|
| The owner changes the name, words, services, type, area or adds a website | The approved version, until staff approve the change |
| The owner changes the phone, WhatsApp or email | The new one at once |
| The owner removes any contact detail | It is gone at once |
| The owner changes the contact person's name | The old name is gone at once, the new one waits |
| The owner hides or deletes the company | It is gone at once |
| Staff send a change back | The approved version stays. The owner reads the reason |
| Staff take a company down | It is gone. The owner reads the reason and can send it again |
| The owner is set back to waiting or rejected on the Clients page (this is how a member is suspended) | It is gone at once, and comes back by itself when they are approved again |
| The owner's account is deleted | It is deleted with the account |
| The feature is turned off | Nobody sees any company, and nobody can list one. Everything typed is kept. Staff can still check |

## Logic and flow check

Looked at before building, then tried on the finished work.

| What could go wrong | What was done |
|---|---|
| An edit takes a good company off the list for days | The approved version stays on view while the edit waits |
| Somebody gets a harmless text approved, then swaps it | New words are never shown before a check. Only phone, WhatsApp and email change at once, and they are checked for their form |
| A wrong or private number stays on view until staff have time | Changing and removing it works at once |
| Staff approve a version the owner changed a second ago | Each version has a number (`rev`). Staff are told to look again |
| Staff approve their own company | An admin can't. A Super Admin and the Developer can, or a club with one person in charge would be stuck |
| A double tap lists the company twice | One company name per owner, and the database takes one request of a person at a time |
| A dangerous website link | Only `http` and `https`, and staff see it first |
| Hidden characters that make a name look like another one | They are taken out |
| Somebody copies all phone numbers from the list | The list has none; they come one company at a time. A patient member can still open each one |
| Staff are flooded with changes | At most 60 changes of one company in a day |
| "lawyers", "LAWYER" and "café" find something else than "lawyer" and "cafe" | Capitals, accents and a last "s" don't matter. The website and the app share one list of search examples in their tests |
| Running step 014 again puts back a lock that doesn't know companies | Run 018 again after it. Its last lines say `OK` or `RUN 018 AGAIN` |
| The website or the app is newer than the database | The feature stays hidden and everything else works |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Up to 5 companies for each member | The owner of the club has more than one company. A limit keeps the list useful |
| Two permissions: `companies.use` for members, `companies.check` for staff | The switch belongs to the first one only, so staff can go on checking while it is off |
| 24 fixed types of business, up to 3 for each company | Members look for a profession first. Free typing would give "Law", "Legal" and "Lawyer" |
| Members must use a + and the country code | WhatsApp and calls from abroad need it, and members are from several countries |
| Staff check on the website only | The same as News and promo codes. It works on a phone too |
| Home in the app has one wide row for it, and the bottom bar is unchanged | The four tiles are full, and chat will take a place in the bar later |
| A red dot tells staff that companies wait. No message to the owner | The app has no alerts yet (stage 16). The owner reads the answer in My companies |
| The history says who did what and when, never the contact details | Enough to answer a complaint, without keeping what somebody removed |
| "Works in" is free text | "Singapore and Johor" fits no list |

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database, over Supabase's own login and API programs, with fake members | `supabase/tests/run_company_tests.sh` (Docker) | 75 of 75 |
| Older database tests | The other `supabase/tests/run_*.sh` and `test_golive.sh` | All pass |
| Website rules, search and demo mode | `bun test tests/`, `npm run build` | 96 of 96 |
| The built website against a local Supabase, clicked through in a simulated page: list, send back, approve, find, contact, hide, take down, switch off and on, before and after 018 | Not in the repository | 41 of 41 |
| Phone app | `cd mobile && flutter analyze && flutter test` | No issues, 154 of 154 |
| The phone app's own code against the same local Supabase: list, find, open, remove a phone, hide, suspended owner, switch off and on, delete, and a password after a reset | Not in the repository | Pass |

**Not tested:** a real browser, a real phone (so not one real tap that opens WhatsApp or a call), and the live project.

## Putting it live

Done on 26 December 2026, together with the other steps: [go-live-features.md](go-live-features.md). For another project:

1. **Database:** Supabase, project anchorclub-sg > SQL Editor > paste `supabase/migrations/018_member_companies.sql` > **Run**. It must show four lines with
   `OK`. It is safe to run again.
2. **Website:** merge this branch.
3. **App:** build 0.5.0 when the owner asks for an APK.
4. **Try it:** list a company as one TEST member, approve it as staff, and find it as another TEST member, on the website and the phone.

**To hide it:** turn **Member companies** off under Settings > Features. Nothing is lost.

**The way back:** run `supabase/undo/018_member_companies.sql`. The feature is gone, and what members typed is kept in closed tables, so running 018 again
brings it back. If 017 is to go too, run the undo of 018 first, then the one of 017.

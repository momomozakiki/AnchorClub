# Point transfers by QR (phone app)

Members move points to each other in the AnchorClub phone app (`mobile/`, Flutter).
The database decides everything; the app only shows codes, scans them and asks for confirmation.
Full research and plan: the Claude Doc "AnchorClub QR point transfers: research, plan and check".

## How it works for members
- **Receive**: I enter an amount and the app shows a one-time QR code (10 minutes by default).
  The other member scans it, sees my name, Earth Card ID No. and the amount, and confirms with their 6-digit points PIN.
- **Send**: I enter an amount and my PIN. The points leave my balance at once and wait in a one-time QR code
  (30 minutes by default). Whoever scans it first collects them, unless I lock it to one Earth Card ID No.
  When it expires or I cancel it, the points come back to me.
- Like Touch 'n Go's Money Packet: a code works once, can't be collected by its maker, expires and refunds by itself.
- **History** shows every movement with the balance after it.

## Points balance
The transferable balance is its own number. It starts at 0 for every member. From database step 013 only a Super Admin
creates points, and admins top up members from a top-up stock a Super Admin gives them: see [topups.md](topups.md).
From database step 015 an element (the membership tier) adds no points; it decides which promo codes a member gets.

## Security (all in `supabase/migrations/009_points_transfers.sql`)
- Members can't write any points table. Every change goes through database functions that check who is calling.
- Each transfer locks the code, then both balances in a fixed order, so two scans or two taps can't spend the same points twice.
- Balances can't go below 0 and can only change together with a history line. History can't be edited or deleted,
  not even from the Supabase dashboard.
- A code is 24 random bytes. The database keeps only its SHA-256 hash, so a database leak doesn't leak working codes.
- Paying or making a Send code needs the 6-digit PIN (stored with bcrypt). Wrong PINs lock it after 5 tries for 15 minutes.
  Setting a PIN needs the login password.
- Limits: most per transfer, most sent per 24 hours, open codes per member, actions per minute. Whoever has the permission "Change points limits"
  changes them in the app: Super Admins at first.
- Each request has a one-time key, so a retry on a bad connection never pays twice.
- Admins can freeze a member's points, clear a PIN, top up from their stock (never their own points; see topups.md), and run a check that
  all points add up. Every admin action is logged.
- Transfers can be switched off for everyone with one setting. It stops swapping points for rewards too. It works through the app from step 019.

## Legal points
### Malaysia
Points must stay closed loyalty points: not bought with money, not cashed out, no ringgit value.
Under the Financial Services Act 2013, issuing e-money needs Bank Negara Malaysia's approval, and limited-purpose
e-money (including stored rewards) is exempt under conditions published from 2 January 2025.
A lawyer should confirm that member-to-member transfers fit those conditions before launch. It is in [the roadmap](roadmap.md#things-with-waiting-time) and blocks nothing: points between members have
an [on/off switch](feature-switches.md).

### Singapore
The Payment Services Act 2019 decides what is a payment service. The Monetary Authority of Singapore says that it
[doesn't intend to regulate common loyalty programmes](https://ask.gov.sg/mas/questions/clx8ktis400bzryozdeghrztg) (read on 26 December 2026): points can
count as "limited purpose" and are then left out. It looks at how a programme is presented, and whether anything in it conflicts with bringing customers to
the issuer or the shops it names.

How the app is built to stay a loyalty programme: points are free, only the club gives them, they are used only with the club or partners it approved, they are used up
when swapped, and nobody gets money for them ([club-rewards.md](club-rewards.md)). Points sent between members are the open point, and they have their own switch.
This is a reading of the page, not legal advice.

## Going live (owner's decision)
When each step comes: [roadmap.md](roadmap.md). Which database steps are live: [check first](roadmap.md#check-what-is-live).

1. Run `supabase/migrations/009_points_transfers.sql` once in the Supabase SQL Editor (safe to run again).
2. Build the app with the project's address and publishable key:
   run `mobile\scripts\build_apk.ps1` (see [mobile/README.md](../mobile/README.md#build-the-apk)).
3. Test on two phones with two test members before giving it to members.

## Tests
- Database: `supabase/tests/run_points_tests.sh` on a throwaway local Postgres (never the live project).
  92 checks: every flow, wrong PINs, expired, used and cancelled codes, limits, admin rights,
  15 phones collecting one code at once (one wins), 8 full-balance payments at once (one succeeds).
  It also checks that every app call matches a database function.
- App: `cd mobile && flutter analyze && flutter test`.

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

## Points balance and membership points
The transferable balance is its own number. It starts at 0 for every member. From database step 013 only the Super Admin
creates points, and admins top up members from a top-up stock the Super Admin gives them: see [topups.md](topups.md).
The membership points per type (Fire 1,000,000 and so on) stay as they are and are not moved by transfers.
This is the first thing for the owner to confirm before going live.

## Security (all in `supabase/migrations/009_points_transfers.sql`)
- Members can't write any points table. Every change goes through database functions that check who is calling.
- Each transfer locks the code, then both balances in a fixed order, so two scans or two taps can't spend the same points twice.
- Balances can't go below 0 and can only change together with a history line. History can't be edited or deleted,
  not even from the Supabase dashboard.
- A code is 24 random bytes. The database keeps only its SHA-256 hash, so a database leak doesn't leak working codes.
- Paying or making a Send code needs the 6-digit PIN (stored with bcrypt). Wrong PINs lock it after 5 tries for 15 minutes.
  Setting a PIN needs the login password.
- Limits: most per transfer, most sent per 24 hours, open codes per member, actions per minute. Admins change them in the app.
- Each request has a one-time key, so a retry on a bad connection never pays twice.
- Admins can freeze a member's points, clear a PIN, top up from their stock (never their own points; see topups.md), and run a check that
  all points add up. Every admin action is logged.
- Transfers can be switched off for everyone with one setting.

## Legal point (Malaysia)
Points must stay closed loyalty points: not bought with money, not cashed out, no ringgit value.
Under the Financial Services Act 2013, issuing e-money needs Bank Negara Malaysia's approval, and limited-purpose
e-money (including stored rewards) is exempt under conditions published from 2 January 2025.
A lawyer should confirm that member-to-member transfers fit those conditions before launch.

## Going live (owner's decision)
1. Run `supabase/migrations/009_points_transfers.sql` once in the Supabase SQL Editor (safe to run again).
2. Build the app with the project's address and publishable key:
   `flutter build apk --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_KEY=...`
3. Test on two phones with two test members before giving it to members.

## Tests
- Database: `supabase/tests/run_points_tests.sh` on a throwaway local Postgres (never the live project).
  92 checks: every flow, wrong PINs, expired, used and cancelled codes, limits, admin rights,
  15 phones collecting one code at once (one wins), 8 full-balance payments at once (one succeeds).
  It also checks that every app call matches a database function.
- App: `cd mobile && flutter analyze && flutter test`.

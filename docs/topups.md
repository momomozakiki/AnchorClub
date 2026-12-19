# Super Admin and top-ups

Database step `supabase/migrations/013_super_admin_topups.sql`. Tests: `supabase/tests/run_points_tests.sh`
(the 92 transfer checks and the top-up checks in `test_topups.py`, on a throwaway local Postgres).
How QR transfers work: [points-transfers.md](points-transfers.md).

## Roles
- **Super Admin (SA):** one account. Only the SA creates points. Set only in the Supabase SQL Editor:
  `update public.profiles set is_super_admin = true where member_no = 1;`
  The website, the phone app and the password-reset Edge Function can't set or clear it, and only one SA can exist.
  Admins can't reject the SA, remove the SA's admin access or reset the SA's password.
- **Admin:** tops up members from their **top-up stock**, which only the SA gives.
- **Member:** as before.

## Balances
- **Points balance:** every member's own points (spent and moved by QR), as before.
- **Top-up stock:** admins only. It can only be used to top up members: it can't be spent, paid by QR or moved
  into the admin's own points.
- The SA has no balance: every SA top-up creates new points, saved as created by the SA.

## Flows
In every QR top-up the person receiving shows the code and the person giving scans it and enters their 6-digit points PIN.
Points only ever land with whoever made the code, so a leaked screenshot can't send points to the wrong person.

| From | To | How |
|---|---|---|
| SA | admin's stock | Admin: home > "Ask the Super Admin for top-up stock" shows a code. SA scans and confirms. Or SA: admin screen (app) or the admin's details (website) > Give top-up stock. |
| Admin | member | Member: Receive shows a code. Admin scans, picks "Top up from stock" and confirms. Or the member's details (website) / admin screen (app) > Top up. |
| SA | member | Same as admin to member; the SA's top-up creates the points. |

Taking back: an admin can take back only the points they themselves topped up to that member (they return to that
admin's stock), so removing points can't fill an admin's stock from other members. The SA can remove any points
(they are deleted) and take stock back from an admin. An admin holding stock can't lose admin access or be deleted
until the SA takes it back.

## One balance (membership type points)
Members have one points figure: their **points balance**. A membership type is worth a number of points
(Admin Settings; only the SA changes them), and those points go into the balance:
- When a member is approved, their type's points are added.
- When they move up to a type worth more, the difference is added. Moving down takes nothing away, and moving back
  up adds only what was never added before, so changing types back and forth can't make points.
- An admin's approval or type change takes those points from their top-up stock, and is refused when the stock is
  too small. The SA's creates them. Nobody changes their own type.
- Members who were approved before this (the 8 live members) get nothing by themselves. Their type's points can be
  added once at go-live from the SQL Editor (`select public._pt_credit_type(id) from public.profiles where status = 'approved';`),
  if the owner wants that.

## Settings
Only the SA changes point limits or switches transfers back on. Any admin can switch transfers off in an emergency.

## Record and balance check
Every movement is one line in `point_ledger`: who gave (`actor_id`), to whom, how much, which balance
(`account`: `points` or `stock`), when, and the QR code. Lines can't be edited or deleted. Admins can read every line,
including the SA's. The balance check (`points_admin_audit`) proves:
points created by the SA, less deleted = all balances + all stock + points held in open Send codes,
and each balance and each stock equals its own history.

## Security check (December 2026)
| Risk | Before 013 | With 013 |
|---|---|---|
| Any admin creates unlimited points | Yes, with no PIN | Only the SA; admins are limited to their stock |
| Someone gets into the SA account | n/a | Unlimited points could be made. Use a strong password and two-step login on the SA account; every SA top-up needs the PIN and is visible to all admins |
| Someone makes themselves SA | n/a | Only the database owner can set it; tested from the website, the app and the Edge Function's role |
| Dishonest admin | Could create any amount | Can top up a friend or a fake member they approve, but only up to their stock |
| Forged or reused QR | Protected | Same: 32 random characters, only a fingerprint stored, one use, short expiry |
| Double tap, two phones at once | Protected | Same one-time keys and row locks; 8 top-ups at once from one stock: exactly one goes through |
| PIN guessing | 5 wrong tries lock for 15 minutes | Same |
| Any admin changes limits | Yes | SA only |
| Old test admin accounts | Could create points | Can't create points; still worth removing |
| Members paying money for top-ups | n/a | Points paid for with money may count as e-money under Bank Negara rules; a lawyer should check before that starts |

## Going live (owner's decision)
Roles and permissions (`docs/roles-permissions.md`) go live in the same release.
1. Run `supabase/migrations/013_super_admin_topups.sql` once in the SQL Editor (safe to run again; 009 refuses to run after it).
2. Run `supabase/migrations/014_roles_permissions.sql` (roles, permissions, Earth Card ID 0, the five elements).
3. Optional, can't be undone: `supabase/go-live/1_backup_and_remove_test_accounts.sql` keeps only Earth Card ID No.
   00000001 and 00000004 and removes every other account, after copying them to the private schema `backup_2026_12_19`.
4. Run `supabase/go-live/2_roles_ids_points.sql`: 00000001 becomes the Developer (ID 00000000), 00000004 a Super Admin
   (ID 00000001), and each other approved member's membership type points go into their balance once. Super Admins have
   no element and get no membership points. Safe to run again.
   Steps 2 to 4 are rehearsed by `supabase/tests/test_golive.sh` on a local copy shaped like the live project.
5. Deploy the Edge Function `admin-reset-password` (it now checks the "Reset a member's password" permission).
6. Merge the website change. Each Super Admin sets a points PIN in the phone app (needed for every top-up).
7. Build the phone app on your computer (`cd mobile && flutter analyze && flutter test`).

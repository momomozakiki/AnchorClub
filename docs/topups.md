# Super Admin and top-ups

Database step `supabase/migrations/013_super_admin_topups.sql`. Tests: `supabase/tests/run_points_tests.sh`
(the 92 transfer checks and the top-up checks in `test_topups.py`, on a throwaway local Postgres).
How QR transfers work: [points-transfers.md](points-transfers.md).

## Roles
- **Super Admin (SA):** only an SA creates points. Since database step 014 there can be **more than one**, and the **Developer** (the owner) can do
  everything an SA can ([roles-permissions.md](roles-permissions.md)). Set only in the Supabase SQL Editor, at go-live with
  `supabase/go-live/2_roles_ids_points.sql`. The website, the phone app and the password-reset Edge Function can't set or clear it.
  Admins can't reject the SA, remove the SA's admin access or reset the SA's password.
- **Admin:** tops up members from their **top-up stock**, which only an SA gives.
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

## Reasons
From database step 019, giving points to a member needs a reason from the club's list, by QR too. Taking points back, and stock for an admin, still need
typed words. See [club-rewards.md](club-rewards.md#giving-points).

## One balance
Members have one points figure: their **points balance**. Points come only from top-ups (and transfers between
members). From database step 015 an element (金 Gold, 木 Wood, 水 Water, 火 Fire, 土 Earth) is the membership tier and
**adds no points**: approving a member or changing their element changes no balance and uses no stock, and the
"points for each element" setting is gone. Nobody changes their own element.
(From 013 to 015 an element's points went into the balance once. Whether anybody received any live isn't confirmed: see
[Check what is live](roadmap.md#check-what-is-live).)

## Settings
Who may change point limits follows the permission `points.limits` ("Change points limits"): Super Admins, unless somebody ticks it for admins. Switching transfers back on needs it too. Any admin with
"Pause all transfers" can switch transfers off in an emergency.

## Record and balance check
Every movement is one line in `point_ledger`: who gave (`actor_id`), to whom, how much, which balance
(`account`: `points` or `stock`), when, and the QR code. Lines can't be edited or deleted. Admins can read every line,
including the SA's. The balance check (`points_admin_audit`) proves:
points created by the SA, less deleted = all balances + all stock + points held in open Send codes + points used up for rewards and offers (step 019),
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
| Any admin changes limits | Yes | By permission, SA only at first |
| Old test admin accounts | Could create points | Can't create points; still worth removing |
| Members paying money for top-ups | n/a | Points paid for with money may count as e-money under Bank Negara rules; a lawyer should check before that starts ([roadmap](roadmap.md#things-with-waiting-time)) |

## Going live (owner's decision)
**Which of these steps are live isn't confirmed.** Check first: [roadmap.md, Check what is live](roadmap.md#check-what-is-live).

Roles and permissions (`docs/roles-permissions.md`) go live in the same release.
1. Run `supabase/migrations/013_super_admin_topups.sql` once in the SQL Editor (safe to run again; 009 refuses to run after it).
2. Run `supabase/migrations/014_roles_permissions.sql` (roles, permissions, Earth Card ID 0, the five elements).
3. **Deletes accounts.** Optional, can't be undone, and not to be run once real members have joined: `supabase/go-live/1_backup_and_remove_test_accounts.sql` keeps only Earth Card ID No.
   00000001 and 00000004 and removes every other account, after copying them to the private schema `backup_2026_12_19`.
4. Run `supabase/go-live/2_roles_ids_points.sql`: 00000001 becomes the Developer (ID 00000000), 00000004 a Super Admin
   (ID 00000001), and each other approved member's membership type points go into their balance once, but only if
   015 hasn't been run yet (after 015 it adds nothing). Super Admins have no element and get no membership points. Safe to run again.
   Steps 2 to 4 are rehearsed by `supabase/tests/test_golive.sh` on a local copy shaped like the live project.
5. Deploy the Edge Function `admin-reset-password` (it now checks the "Reset a member's password" permission).
6. Merge the website change. Each Super Admin sets a points PIN in the phone app (needed for every top-up).
7. Build the phone app on your computer (`cd mobile && flutter analyze && flutter test`).
8. Later database steps, in order: `supabase/migrations/015_elements_as_tier.sql`, then `supabase/go-live/3_remove_sample_promos.sql` (removes the
   three sample promo codes), then `supabase/migrations/016_member_card.sql` (display name and card design, see `docs/roles-permissions.md`). Run 016
   before shipping an app version that uses them. Then `supabase/migrations/017_feature_switches.sql` ([feature-switches.md](feature-switches.md)),
   `018_member_companies.sql` ([member-companies.md](member-companies.md)) and `019_club_rewards.sql` ([club-rewards.md](club-rewards.md)).

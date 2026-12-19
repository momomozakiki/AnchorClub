# Roles and permissions

Database step `supabase/migrations/014_roles_permissions.sql`. The plan, with the full list and the reasons for each
lock, is the "AnchorClub role permissions plan" doc.

## Roles

| Role | Who | What makes it different |
|---|---|---|
| Developer | The owner, Earth Card ID No. 00000000 | Always has every permission (locked). Changes the Super Admin, Admin and Member columns. One at most. |
| Super Admin | 00000001 at go-live | Creates points and gives admins top-up stock. Changes the Admin and Member columns, for permissions they hold. More than one allowed. |
| Admin | Others with admin access | Works from top-up stock. Changes no columns. |
| Member | Every other approved account | Member features only. |

Developer and Super Admin are set only in the Supabase SQL Editor (`is_developer`, `is_super_admin`), never from the
site, the app or an Edge Function, so nobody can make themselves one. Each change is in the member change log.

## Permissions

30 permissions in five groups (Members, Points, News, Promo codes, Settings), shown on Settings → Permissions.
The list is `public.permission_keys`; which role has which is `public.role_permissions`, read and changed only through
`permissions_grid()`, `permissions_save(changes, reason)` and `permissions_reset(reason)`. Every save needs a reason and
is written to `public.permission_changes`.

Locked cells (`_perm_lock`):
- The Developer has everything.
- Only the Developer and Super Admins create points and open the Permissions page.
- Members never get admin features; they can be given or refused only "Send and gift points by QR".
- Everyone reads News and uses My offers.
- Super Admins and members don't ask for top-up stock.

Every database function and row rule checks `has_perm(key)`, so hiding a button is never the only guard. The site and
the phone app hide what the signed-in person can't use (`my_permissions()`, and `points_my().permissions`).
"Export the Clients list" is a screen setting: anyone who can see the list could copy it.

Defaults follow what each role could do before 014, with two changes: giving admin access and changing points limits
are Super Admin only until someone ticks them on for admins.

## Earth Card ID 0

IDs may be 0 to 99999999. The owner can move an ID in the SQL Editor after
`select set_config('anchorclub.renumber', 'on', true);` in the same transaction. Each move is logged as `card_id`.

## The five elements

Membership types are 金 Gold, 木 Wood, 水 Water, 火 Fire and 土 Earth (Wind was renamed Gold). New members start at Gold.
Points start at 1,000,000, 3,000,000, 7,000,000, 10,000,000 and 12,000,000; 014 sets them only the first time it runs.
The Developer and Super Admins have no element: they create any element's points, so they show "All elements (Super
Admin)", their type can't be set, and no membership points are added to their own balance. Element statistics should
leave them out. If one stops being a Super Admin, an admin sets their element and its points are added then.

## Tests

`supabase/tests/run_points_tests.sh` runs `test_permissions.py` (68 checks) with the points and top-up tests;
`supabase/tests/test_golive.sh` rehearses the go-live steps; `tests/permissions.test.ts` checks that the site's copy of
the list matches the database step.

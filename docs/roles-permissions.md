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

47 permissions (46 before 033, 45 before 032, 44 before 030, 42 before 024, 30 before database step 015, 28 before 017, 29 before 018, 31 before 019, 36 before 020, 40 before 023) in seven groups (Members, Points, News, Offers and rewards, Member companies, Settings), shown on Settings → Permissions.
The list is `public.permission_keys`; which role has which is `public.role_permissions`, read and changed only through
`permissions_grid()`, `permissions_save(changes, reason)` and `permissions_reset(reason)`. Every save needs a reason and
is written to `public.permission_changes`.

On a PC the page is one table with a column per role. On a phone it shows one role at a time: role buttons at the top
(the roles you can change first, opening on Admin), then each permission's text with one tick box at the right, and the
reason beside any box that can't change. Nothing scrolls sideways.

Locked cells (`_perm_lock`):
- The Developer has everything.
- Only the Developer and Super Admins create points and open the Permissions page. Deleting accounts starts the same way, but can be ticked for admins.
- Members never get admin features; they can be given or refused only "Send and gift points by QR" and, from step 018, using
  [member companies](member-companies.md), and from step 019 swapping points for [club rewards and partner offers](club-rewards.md), and from step 020
  [introductions and their own deals](introductions-deals.md), and from step 023 using [chat](chat-server.md), and from step 033 [writing to other members](chat-menu.md). After re-running 014, run 017 to 020 again.
- Everyone reads News and uses My offers, while those features are on.
- Super Admins and members don't ask for top-up stock.

A permission can also belong to a feature with an on/off switch. While that is off, nobody has it: [feature-switches.md](feature-switches.md).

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
From 015 the element is the membership tier: it decides which promo codes a member gets, and it adds no points
(the 014 points per element and their setting are gone). The Developer and Super Admins have no element: they have
all five, so they show "All elements (Super Admin)", their element can't be set, and they can use any active promo
code. Element statistics should leave them out. If one stops being a Super Admin, an admin sets their element then.

015 also removes two permissions, "Change a member's tier" and "Points for each membership type", leaving 28, and
rewords three: "Change a member's element", "Use promo codes for their element on My offers" and "See, add and turn
promo codes on or off, and choose their elements".

## Member card: display name and card design

Database step `supabase/migrations/016_member_card.sql`, run after 015 (safe to run again; run it again if 013, 014
or 015 is ever re-run).

- **Display name** (`profiles.display_name`, optional): 1 to 30 characters, no hidden or text-direction characters, no
  "Earth Card". Set with `set_display_name(new_name)`; extra spaces are removed, and empty goes back to the registered
  name. Points screens, history and admin lists keep showing the **registered** name, so nobody can pose as someone else.
  The planned chat will show the display name, with the registered name one tap away ([chat.md](chat.md), D15). Changes of the display name aren't logged yet
  ([roadmap.md](roadmap.md#stage-7-safety-fixes), stage 7).
- **Card design** (`profiles.card_design`, default `deep_sky`): `deep_sky`, `open_sky`, `my_element`, `clean_white` or
  `earth_night`. Set with `set_card_design(new_design)`. Accounts with no single element (Super Admin) can't choose
  `my_element`; the app shows `deep_sky` if the element goes away later.

**Registered name:** from this step members (admins and Super Admins too) can't change their own registered name after
joining; only the database owner can, in the SQL Editor. They can still change their phone. Run 016 again after
re-running any earlier step or `schema.sql`.

Members can't write either column directly. Tests: `supabase/tests/run_member_card_tests.sh`.

## Tests

`supabase/tests/run_points_tests.sh` runs `test_permissions.py` (90 checks, with promo codes by element) with the points and top-up tests;
`supabase/tests/test_golive.sh` rehearses the go-live steps; `tests/permissions.test.ts` checks that the site's copy of
the list matches the database step.

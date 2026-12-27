# Feature switches

**What you get:** one on/off switch for each feature, on the website under **Settings > Features**. It works for everybody at once, on the website and
in the phone app, without a new app version. **Live since 26 December 2026:** see [go-live-features.md](go-live-features.md).

Every switch starts **on** (the owner, 26 December 2026: "Default turn on all the features first for testing purposes").

## The switches

| Switch | When it is off | What goes on |
|---|---|---|
| **News** | Members can't see News | Staff still write posts, with a note that members can't see them |
| **My offers** | Members can't see or redeem promo codes | Staff still prepare codes. Codes already redeemed are kept |
| **Points between members** | Nobody can send points to another member | Top-ups, balances, History, and collecting a Send code made before |
| **Member companies** (step 018) | Members can't see or list companies | Staff still check companies. Everything typed is kept: [member-companies.md](member-companies.md) |
| **Club rewards** (step 019) | Nobody can swap points for a club reward | A reward somebody already has can still be used. Staff still prepare rewards: [club-rewards.md](club-rewards.md) |
| **Partner offers** (step 019) | Nobody can swap points for a partner's offer | Same |
| **Introductions** (step 020) | No new introduction, and no yes to one that waits | Those who met still see each other. A no and a stop still work: [introductions-deals.md](introductions-deals.md) |
| **Deal records** (step 020) | Members can't record a new deal | One already recorded can be confirmed or corrected. Staff go on |
| **Chat** (step 023) | Nobody can write or receive messages | Chats stay on the phones, waiting messages wait up to 30 days: [chat-server.md](chat-server.md) |
| **Photos and documents** (step 028) | Nobody can send a photo or document, or change a group's picture | Files that are on their way still arrive. What is on a phone can be opened: [chat-files.md](chat-files.md) |
| **Voice messages** (step 029) | Nobody can send a voice message | Those that are on their way still arrive, and all can be played: [chat-voice.md](chat-voice.md) |
| **Club chat and one to one** (step 030) | Members can't write to the club, staff can't write to one person | What was written stays on the phones. Groups go on: [chat-direct.md](chat-direct.md) |
| **Members write to each other** (step 033) | Members don't see each other in chat, and can't write to each other | What was written stays on the phones. Groups, the club chat and staff go on: [chat-menu.md](chat-menu.md) |
| **Editing chat messages** (step 031) | Nobody can edit a message they sent | What was edited stays edited: [chat-more.md](chat-more.md) |
| **Names in chat messages** (step 031) | Nobody can mention somebody with @ | The words go on as plain text |
| **Pinned message in groups** (step 031) | Staff can't pin a message | A pinned one stays until staff take it away |
| **Chat alerts** (step 025) | Phones don't show "New message" while the app is closed | Chat goes on. Who had them turned on has them again: [chat-alerts.md](chat-alerts.md) |
| **Asking for an account to be deleted** (step 032) | Both pages tell members to ask the club | Who asked already stays on the staff list: [close-account.md](close-account.md) |
| **Two-step login** (step 022) | Staff log in with their password alone | Phones and recovery codes are kept. Only the Developer and Super Admins turn it: [two-step-login.md](two-step-login.md) |

Points have a second, bigger switch: **Pause all transfers** in the phone app (Admin). It stops every QR code at once, top-ups and swaps too. It is for an emergency.
The database refused this switch until step 019: [club-rewards.md](club-rewards.md#logic-and-flow-check).

### Look at these before real members join

The owner has decided the starting positions. This list is only a reminder of which switch has an open point. The points themselves are in
the owner's club guide of 26 December 2026.

| Switch | Open point |
|---|---|
| Points between members | The guide says "off at launch": Singapore's rules for loyalty points don't fit points sent between members |
| Club rewards, partner offers | Points must stay free and be used only with the club or partners it names |
| Introductions, deal records | Some kinds of deals need a licence before the club may take a commission |
| Who holds the switches | Super Admins can turn them too. The Developer can take that away under Settings > Permissions |

## How it works

```
 Settings > Features            the database                       everybody
 ┌──────────────────┐   ┌──────────────────────────┐   ┌─────────────────────────┐
 │ News      [ On ] │   │ has_perm('news.read')    │   │ website: menu and page  │
 │ My offers [ Off] ├──►│ 1. is its feature on?    ├──►│ phone app: tile and row │
 │ Points    [ On ] │   │ 2. has this role the     │   │ are gone, and the       │
 └──────────────────┘   │    permission?           │   │ database refuses too    │
   asks for a reason    └──────────────────────────┘   └─────────────────────────┘
```

It uses the [permissions](roles-permissions.md) that were already there, not a second system:

- `features` holds the switches. `permission_keys.feature` says which feature a permission belongs to.
- `has_perm()` looks at the switch **first**, so off is off for the Developer too. Everything that checks a permission follows at once.
- `my_permissions()` and `points_my()` leave the permission out. The website and the app hide what isn't in that list.
- A change needs a reason. Who, when and why go to `permission_changes`, with `feature` as the role.
- `features.manage` ("Turn features on or off") decides who may turn them: the Developer and Super Admins at first.

### Older apps and open pages

| Who | What happens |
|---|---|
| App 0.4.0 and later | Hides the feature. While My offers is off, its place in the bar shows History |
| App 0.3.0 and 0.3.1 | Shows it dimmed, and a tap says "You don't have permission". The database refuses |
| Apps before 0.3.1 | They still use the old Ireland database, which has no switches |
| A page or app that was already open | Keeps showing it until it is opened again or refreshed. Any action is refused |

## Logic and flow check

Tried on a throwaway database before building, then again on the finished work.

| What could go wrong | What was done |
|---|---|
| The Developer always has every permission, so off would not count for them | The switch is checked before that rule |
| News and promo codes could be **read** without their permission | Both row rules now ask for it |
| Staff could no longer prepare a feature that is off | Only the member's permission belongs to the switch, never the staff's |
| Turning off points also stopping top-ups | Only `points.send` belongs to the switch. A top-up uses another permission |
| Points stuck in a Send code | It can still be collected or cancelled, and it expires by itself (30 minutes) |
| After login a member lands on My offers | They land on Home while it is off |
| A member types the PIN and only then hears no | The app says so before it asks for the PIN |
| Running step 010 or 015 again puts back their old rules | Run 017 again after them. Its last lines say `OK` or `RUN 017 AGAIN` |
| Running 017 again turning things back on | It keeps every switch as it is |
| The website going live before the database step | It works as before, without the Features page |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Two positions, on and off. No "staff only" | Smallest that works, and today's members are all testers. A third can be added later |
| Super Admins hold the switches, admins don't | Same people as the Permissions page |
| The switches are on the website only | It works on a phone too, and needs no new app |
| Off refuses new Send codes but lets the last ones finish | Nobody loses points. Pause is there when everything must stop |
| Asks for a reason | It changes what every member sees, so somebody will ask why |

## Tests

| What | How | Result on 26 December 2026 |
|---|---|---|
| Database, both positions of each switch, over Supabase's own login and API programs | `supabase/tests/run_feature_tests.sh` (Docker) | 48 of 48 |
| Older database tests | The other `supabase/tests/run_*.sh` and `test_golive.sh` | All pass |
| Website rules and pages | `bun test tests/`, `npm run build` | 72 of 72 |
| The built website against a local Supabase, clicked through in a simulated page: before and after 017, turning, refused, back on | Not in the repository | 23 of 23 |
| Phone app | `cd mobile && flutter analyze && flutter test` | No issues, 124 of 124 |

**Not tested:** a real browser, a real phone, the app talking to a real database with the switches, and the live project.

## Putting it live

Done on 26 December 2026, together with the other steps: [go-live-features.md](go-live-features.md). For another project (each part works without the others):

1. **Database:** Supabase, project anchorclub-sg > SQL Editor > paste `supabase/migrations/017_feature_switches.sql` > **Run**. It must show six lines with
   `OK`. Nobody notices anything, because every switch is on.
2. **Website:** merge this branch, after the new look.
3. **App:** build 0.4.0 as in [mobile/README.md](../mobile/README.md#build-the-apk) and install it over the old one.
4. **Try it:** turn My offers off, look with a member's login on the website and the phone, and turn it on again.

**The way back:** run `supabase/undo/017_feature_switches.sql`. Every feature is on again and nothing else changes. The website and the app can stay.

## Adding a switch for a new feature

In that feature's database step:

1. One row in `features` (key, name, what is lost while it is off, order). It starts on.
2. A permission for what a **member** does, with `feature` set to that key. A separate one for staff, without it.
3. Every function and row rule checks `has_perm()` with that permission.
4. In `src/domain/features.ts` one line for demo mode. The Features page itself needs no change.
5. The website and the app show the feature only when `my_permissions()` has the member's permission.
6. Say what happens to things already started, and test both positions.

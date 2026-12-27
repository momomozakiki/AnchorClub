# AnchorClub: free membership site

> **Going live?** [Go-live cost and handover plan](https://claude.ai/artifact/FfcTho1N58btnxR3YK3VVR) (private: only the repository owner can open it). Costs, domain options and a handover checklist.

> **What comes next?** [Roadmap](docs/roadmap.md): every stage in order. [Google Play and all costs](docs/google-play/README.md).

Clients register → their details go into a real Postgres database → you get a WhatsApp message (once it is set up, see 2b) →
each client sees only the promo codes for their element (金 Gold, 木 Wood, 水 Water, 火 Fire or 土 Earth), which is their
membership tier. There's also an admin page for searching clients, changing elements, managing promos and exporting a CSV.

**Cost of this test set-up: $0.** No server to rent or maintain. What the finished app costs: [all costs](docs/google-play/3-all-costs.md).

| Piece | Service (free tier) | Job |
|---|---|---|
| Website | Cloudflare: https://anchorclub.kbsim2004.workers.dev | Serves the static React site. The old GitHub Pages address sends visitors there |
| Database + login | Supabase (Postgres + Auth) | Stores clients/promos, hashes passwords, **enforces the promo-by-element rules** |
| WhatsApp alert | Formspree + its WhatsApp plugin | Forwards each new registration to your phone. **Off until** `VITE_FORMSPREE_FORM_ID` is filled in; it is empty in `.env.production` today |
| WhatsApp chat | WhatsApp click-to-chat link (`wa.me`) | The Join button also opens WhatsApp with the member's details pre-filled; they tap Send. Admins change the number on the Admin page (stored in `site_settings`) |

Stack: React + TypeScript + Tailwind CSS (Vite). Rules live in `supabase/schema.sql` as Postgres Row Level Security.

## 1. Try it right now (demo mode, zero setup)

```bash
npm install
npm run dev        # open the URL it prints
```
With no `.env`, the site runs in **demo mode**: data is kept in your browser only. Demo logins:
`admin@demo.test / admin1234` (Developer, ID 00000000), `super@demo.test / admin1234` (Super Admin),
`helper@demo.test / admin1234` (admin with top-up stock),
`wood@demo.test / member1234`, `water@demo.test / member1234`. In demo mode any 6 digits work as the points PIN.
The live site never includes demo mode: when `.env.production` has the Supabase values, `npm run build`
leaves the demo code and these logins out (a check on every pull request makes sure of it).

## 2. Make it real (about 20 minutes)

**a. Database (Supabase)**
1. Create a free project at supabase.com.
2. SQL Editor → paste all of `supabase/schema.sql` → Run.
3. New members wait for an admin to approve them before they can log in. They see a message saying so, and if
   they try to register again they're told they already have an account. Approve or reject them on the
   **Clients** page (waiting members are listed first). Approving also confirms their email.
   Turn off Authentication → Sign In / Providers → Email → *Confirm email*: the admin approval is the gate, and
   Supabase's built-in email sender only delivers to members of your Supabase team, a couple of emails an hour.
   It still works with it on, but members would be asked for a link most of them never receive.
4. Project Settings → API: copy the **Project URL** and **anon public key**.
5. Forgotten passwords: the site sends no email, so a member messages the admin on WhatsApp (the Log in page links
   there). The admin checks the message comes from the phone number on that member's row, then uses **Reset password**
   on the Clients page. Set it up once as described in **Admin password reset** below.

**b. WhatsApp notification (Formspree)**
1. Create a free form at formspree.io; copy its id (the part after `/f/`).
2. In that form's Plugins, enable **WhatsApp** and verify your number with the 6-digit code.

**c. Configure and run**
```bash
cp .env.example .env    # fill in the three values
npm run dev
```
Register yourself on the site, then approve yourself and make yourself admin in the Supabase SQL Editor:
```sql
update public.profiles set status = 'approved', is_admin = true where email = 'you@example.com';
update auth.users set email_confirmed_at = now() where email = 'you@example.com' and email_confirmed_at is null;
```

**d. Publish for free (GitHub Pages)**
1. Push this folder to a new **public** GitHub repo (Pages on private repos needs a paid GitHub plan).
2. Settings → Pages → Source: **GitHub Actions**.
3. Fill in `.env.production` (Supabase URL, publishable/anon key, Formspree id). These are public values; never put the `secret`/`service_role` key there.
4. Push to `main`; `.github/workflows/deploy.yml` builds and publishes it to `https://<you>.github.io/<repo>/`.
5. In Supabase → Authentication → URL Configuration, set the Site URL to that address.
6. In a copy of this project, take the `env:` part with `VITE_MOVED_TO` out of `deploy.yml`, or your pages will send visitors to the club's website.

**The club's own website is on Cloudflare** since 27 December 2026, and follows `main`. GitHub Pages only sends visitors on:
[docs/cloudflare-hosting.md](docs/cloudflare-hosting.md).

## Admin password reset
**Reset password** on the admin Clients page gives a member a random temporary password (shown once to the admin,
with a WhatsApp message ready to send, and never saved). At their next login the member sees only **Set a new
password** until they choose their own, and they're logged out on every phone and computer (a page already open
stays logged in until its login token runs out, 1 hour by default). Each reset, and the member's change, shows in
**Recent changes**.
Admins can't reset their own password (use **Profile → Change password**) or another admin's (the main admin
resets one in Supabase → Authentication → Users).

Setting another member's password needs the project's secret key, which must never be in the website. So the reset
runs in a small Supabase Edge Function, which Supabase gives the key to itself. Free plan: 500,000 calls a month.
One-time setup:
1. SQL Editor → paste all of `supabase/migrations/006_password_reset.sql` → Run, then the same with
   `supabase/migrations/007_reset_logs_out.sql` (both already in `schema.sql` for new projects).
2. Edge Functions → **Deploy a new function** → **Via Editor**. Name it exactly `admin-reset-password`, replace the
   sample code with all of `supabase/functions/admin-reset-password/index.ts`, and click **Deploy function**.
   Leave **Verify JWT** (JWT verification) on.
   (With the Supabase CLI instead: `supabase functions deploy admin-reset-password`.)
3. On the live site, reset a test member's password, log in as them with the temporary password, and check you're
   asked to choose a new one.

Until both steps are done, the button says the reset isn't set up yet, and nothing else on the site changes.
If only 007 is missing, the reset still works and the pop-up says the member may still be logged in elsewhere.

**Already set up before 007?** Run step 1 for `007_reset_logs_out.sql` only, then open Edge Functions →
`admin-reset-password` → **Code**, replace it with the new `index.ts` and click **Deploy**.

## Managing admins
The first admin is set once with the SQL command above. After that, open **Admin** on the site and use the
**Admin** switch next to any approved member. The database refuses removing your own admin access or the last admin.
The **Recent changes** box at the bottom of the Clients page shows the last 50 sign-ups, approvals, element,
nationality, name, admin and password changes and who made them ("In Supabase" means it was edited in the Supabase dashboard).

The Clients page shows members as a **Table** (one row each) or as compact **Cards**. Both only show: nothing can be
changed there by a stray tap. **Columns** (or pressing and holding a table heading) picks what both show, such as
Points balance, Nationality, Phone or Email; the name always stays on the left while a phone slides the table sideways.
Tap a heading to sort. The layout and columns are kept on each phone or computer. Points balance is the QR transfer
balance, read with the admin read right from `009_points_transfers.sql`.

Tap a member to open their **full details** on a page of its own (Back returns to Clients), grouped into Member details, Points, Membership and Account. It opens
read-only. **Edit details** turns Nationality and Membership into lists and shows what will change ("Membership: 金 Gold →
木 Wood"); nothing is saved until **Save changes**, and **Cancel** or closing (which asks first) drops the changes. Save
writes only what changed, refuses if another admin changed the same field meanwhile, and says what was saved or what
failed. **Approve**, **Reject**, **Make admin**, **Remove admin** and **Reset password** are separate actions that ask once
in the pop-up. Every change is in Recent changes.
Tests for the column, sort, phone and nationality rules: `bun test tests/`.

**Sign-up** asks for nationality and the phone as a country code plus the number. Singapore and its neighbours
(Singapore, Malaysia, Indonesia, Vietnam, Thailand, Philippines, Brunei, Cambodia, Laos, Myanmar, Timor-Leste) come
first in both lists, then every country A to Z; the phone code starts at Singapore and follows the nationality chosen.
The phone is saved as, for example, `+65 8316 6156`. Nationality is a two-letter code (`SG`), shown as the country name
and kept for membership statistics; admins can change it, and each change is in Recent changes. Database rule tests:
`supabase/tests/run_nationality_tests.sh` on a throwaway local Postgres (never the live project).

## Database updates
If you ran `schema.sql` before a new feature was added, run the matching file from `supabase/migrations/` once
in the SQL Editor (e.g. `002_admin_switch.sql` for the admin switch, `003_site_settings.sql` for the editable WhatsApp number,
`004_confirm_email.sql` for the admin Confirm button on the Clients page, `005_approval_and_change_log.sql` for admin
approval and the change log; members who already exist stay approved, `006_password_reset.sql` for the admin
Reset password button, which also needs the Edge Function described above, `007_reset_logs_out.sql` so a reset
also logs the member out everywhere, `008_earth_card_and_membership.sql` for Earth Card ID numbers and
membership types; members who already exist are numbered in the order they joined and start as Fire),
`009_points_transfers.sql` for point transfers in the phone app (see `docs/points-transfers.md`),
`010_news.sql` for the News & Affairs page, `011_security_hardening.sql` for the security fixes,
`012_nationality.sql` for members' nationality (members who already exist start empty; admins set it on the Clients page),
`013_super_admin_topups.sql` for the Super Admin and top-ups (see `docs/topups.md`), then `014_roles_permissions.sql` for
roles, permissions, Earth Card ID 0 and the five elements (see `docs/roles-permissions.md`), then the go-live steps in `supabase/go-live/`,
then `015_elements_as_tier.sql` (the element is the membership tier, promo codes by element) and go-live step
`3_remove_sample_promos.sql`, then `016_member_card.sql` for the display name and card design members choose in the phone app
(see `docs/roles-permissions.md`), then `017_feature_switches.sql` for the on/off switches (see `docs/feature-switches.md`), then `018_member_companies.sql`
for member companies and their services (see `docs/member-companies.md`), then `019_club_rewards.sql` for rewards, partner offers and reasons for giving points
(see `docs/club-rewards.md`), then `020_introductions_deals.sql` for introductions and deal records (see `docs/introductions-deals.md`),
then `021_safety_fixes.sql` for the safety fixes (see `docs/safety-fixes.md`), then `022_two_step_login.sql` for two-step login for staff
(see `docs/two-step-login.md`; locked out? `supabase/rescue/`), then `023_chat.sql` for chat on the server (see `docs/chat-server.md`),
then `024_chat_care.sql` for reports, stops and the chat rules (see `docs/chat-care.md`), then `025_chat_alerts.sql` for "New message" on closed phones
(see `docs/chat-alerts.md`), then `026_phone_app.sql` for the phone app page and its update notice (see `docs/first-member-app.md`), then `027_chat_trial.sql`
for chat's trial group (see `docs/chat-trial.md`), then `028_chat_files.sql` for photos and documents in chat (see `docs/chat-files.md`), then `029_chat_voice.sql` for voice messages (see `docs/chat-voice.md`), then `030_chat_direct.sql` for the club chat and one to one (see `docs/chat-direct.md`), then `031_chat_more.sql` for editing, names and the pinned message (see `docs/chat-more.md`), then `032_close_account.sql` for asking for an account to be deleted (see `docs/close-account.md`), then `033_chat_members.sql` for members who write to each other (see `docs/chat-menu.md`). The order, the checks
and the way back: `docs/go-live-features.md` for 017 to 020, `docs/go-live-stages.md` for 021 to 025, `docs/go-live-chat-files.md` for 026 to 032, `docs/chat-menu.md` for 033.

## Earth Card ID No. and elements (membership tiers)
- Every member has an **Earth Card ID No.**, shown on their own Profile page as `[ Earth Card ID No. 00000001 ]`
  next to their member UUID. Admin pages show the same number with the short label **Card ID** (`Card ID : 00000001`). The database gives the next number at sign-up. Members can't choose or change it; only the owner can
  move one, in the SQL Editor (database step 014). The Developer is 00000000. A number is not given out again after a
  member is deleted, except once at go-live, when the test accounts are removed and numbering starts again after 00000001.
- Every member has one **element**, which is their membership tier: 金 Gold, 木 Wood, 水 Water, 火 Fire or 土 Earth
  (database step 014; before it the types were Fire, Wind, Wood, Water and Earth). New members start as 金 Gold; admins change it on the Clients page, and each change is in Recent changes.
  The old Basic / Silver / Gold tier is gone (database step 015); old tier lines stay in Recent changes.
- Each **promo code** lists the elements it is for (one to five; new codes are for all five until the admin unticks some).
  A member sees and uses a code only when their element is on its list. A Super Admin has all elements, so they can use any code.
  Admins choose the elements when they add a code, and change them with **Change elements** on Admin → Promo codes.
- An element **adds no points**. Points come only from top-ups (see `docs/topups.md`).

## News & Affairs 多管闲事
The **News** tab shows announcements to every approved member, pinned posts first, then the newest. Admins see
**New post** there, and **Edit**, **Pin to top** and **Delete** on each post. Posts are plain text (up to 120
characters for the title and 5,000 for the text); web addresses become links. The database fills in who posted
and when, and only admins can post, change or delete (`010_news.sql`). The News tab shows a red dot when there is
a post the member hasn't seen yet on that phone or computer.
Visitors who aren't logged in and members waiting for approval don't see the news.

Rule tests on a throwaway local database (never the live project): `supabase/tests/run_news_tests.sh`.

## Member companies
Members list their companies and services under **Companies**, staff check them there, and other members search by profession,
service or name and contact the company directly. It has its own switch. What members see, who decides, and why:
[docs/member-companies.md](docs/member-companies.md). It needs `018_member_companies.sql`; without it the menu doesn't show it.

## Club rewards and partner offers
Members swap points for a reward or an offer, and staff or the partner confirm the code: [docs/club-rewards.md](docs/club-rewards.md). It needs
`019_club_rewards.sql`; without it the menu doesn't show it.

## Introductions and deal records
Members and staff bring two members together, both say yes before they see how to reach each other, and a deal that follows can be recorded and confirmed.
The club joins no contract and collects no money: [docs/introductions-deals.md](docs/introductions-deals.md). It needs `020_introductions_deals.sql`;
without it the menu doesn't show it.

## Logging out
**Log out** ends the login on this browser only, so the phone app stays logged in. **Profile → Log out everywhere** ends every
login of the member, for example after losing a phone (a page already open can work on until its login token runs out, 1 hour by default).

## Colours and logos
All logos and page pictures follow one colour theme, written down in [docs/brand/colours.md](docs/brand/colours.md).
The News logo is `src/assets/news-logo.svg` (Three Blessings: Love, Peace and Joy around the Earth); the other
ideas and the script that drew them are in `docs/brand/news-logo-ideas/`.
The website's icon (browser tab, phone home screen) is the phone app's logo, Earth and heart anchor: `public/anchorclub-icon.svg`
and the PNG sizes beside it. When it changes, give the files new names, or browsers go on showing the old one.

## Chat
A group chat for members in the phone app, with chats and files kept on each person's phone. Agents and developers: read
[docs/chat.md](docs/chat.md) first for the decisions, rules, data, flows, voice messages and security.
When each part is built: [docs/roadmap.md](docs/roadmap.md).
[docs/chat/](docs/chat/README.md) has the decisions, checks, test programs, weak points and sources behind it.

## Point transfers (phone app)
Members can move points to each other by QR code in the Flutter phone app in `mobile/`.
It needs `009_points_transfers.sql`. How it works and how it is kept safe: [docs/points-transfers.md](docs/points-transfers.md).

## Free-tier limits to know (check each provider's current pricing page)
- **Formspree Free:** 50 submissions/month. After that, alerts stop but registration still works, because the
  notification is fire-and-forget.
- **Supabase Free:** projects are paused after a period of inactivity (about a week). Unpause from the dashboard.
- **Custom domain:** optional and costs only the domain itself (~$10/yr). Every step: [docs/own-address.md](docs/own-address.md).

## How it's built (layers)
```
src/ui/        presentation: pages + Tailwind components
src/domain/    business rules: promos by element, eligibility, validation (no framework imports)
src/data/      data access: Backend interface, Supabase + demo implementations, WhatsApp notifier
supabase/      the real security boundary: tables, constraints, RLS policies, triggers,
               and functions/admin-reset-password (the one step that needs the secret key)
```

## Security notes
- The anon key is public by design; **Row Level Security** is what stops a client from reading others' data,
  changing their own element, seeing or redeeming promos for another element, or creating promos. All of this is tested.
- Passwords are handled by Supabase Auth (hashed); the app never stores or sends them. Temporary passwords from an
  admin reset are made in the Edge Function, shown once to the admin, and never stored or logged.
- Registration is refused at the database level unless the consent box is ticked; `consent_at` records it.
- `src/ui/pages.tsx` → `Privacy` is a **template**. Have it reviewed before collecting real customer data.

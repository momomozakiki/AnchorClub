# AnchorClub security check, 19 December 2026

Scope: the live site's code (React, GitHub Pages), the Flutter phone app in `mobile/`, the live
Supabase database (project `eeqctpkymuyeldxgiedi`: row rules, table rights, every function, triggers,
the `admin-reset-password` Edge Function, storage), Supabase's own Security Advisor, the repository
and its full history, and npm dependencies.

Nothing live was changed. Live checks were read-only queries, or queries run as a member or a visitor
(`set local role`) that only read. Fixes are in `supabase/migrations/011_security_hardening.sql`,
tested on a local copy of the database with `supabase/tests/run_security_tests.sh` (44 checks).

**Since then (25 December 2026):** the findings below stay as written on 19 December. The fixes for M2, L1 and L2 are in the code (011, 016); whether they are
live isn't confirmed. One more gap was found next to L2: the phone app never asks for the new password. When the open points are done: H1 stages 1
and 8, M1 and L3 stage 10, L4 stage 11 of the [roadmap](../roadmap.md).
**26 December 2026:** 011 and 016 are live. Step 021 closes the gap next to L2 in the database too: [safety-fixes.md](../safety-fixes.md).

## Summary

| # | Level | Finding | Fix |
|---|-------|---------|-----|
| H1 | High | Three admin accounts, one of them the old "testing" account, and no two-step login | Owner: remove "testing" |
| M1 | Medium | Anyone can sign up with someone else's email address | Owner: check by WhatsApp before approving; Confirm email later |
| M2 | Medium | A member can rename themselves to look like another member on the points screens | 011 + website check |
| L1 | Low | Table and function rights are wider than the site needs (not open today) | 011 |
| L2 | Low | "Must change password" after a reset can be skipped | 011 + Edge Function |
| L3 | Low | No security headers (GitHub Pages can't send them) | At go-live, Cloudflare |
| L4 | Low | Leaked-password check is off | Needs Supabase Pro |
| I1 | Info | A Send (gift) QR code is like cash until it expires | Optional app change |

## What held up

- A member sees only their own profile, balance and history. Run as a member: 1 profile, 0 change-log
  rows, 0 admin-log rows. A visitor who is not logged in sees only the WhatsApp number.
- Every admin function refuses members (`points_admin_*`, `set_member_*`, `admin_*`; for example
  `points_admin_accounts()` run as a member: "Only admins can see all balances").
- A member cannot raise their own role, status, tier or type: they may only update `name` and `phone` (from database step 016: only `phone`).
- Point transfers: codes are one-time, 32 random characters, stored only as a SHA-256 fingerprint;
  rows are locked in a fixed order, so the same points can't be spent twice; the PIN locks for
  15 minutes after 5 wrong tries; setting a PIN needs the login password; history can't be edited or
  deleted; balances only change inside `_pt_post()`.
- News: only approved admins can post, edit, pin or delete; posts are shown as plain text with
  http/https links only, so no HTML or script in a post can run.
- The CSV export guards against spreadsheet formulas.
- The Edge Function checks the caller is an approved admin, won't reset an admin's password, and never
  stores the temporary password.
- No secret keys in the repository or in any of its 49 commits (only the public publishable key).
- `npm audit`: 0 known vulnerabilities. No storage buckets. Workflows run on `pull_request` with no secrets.

## Findings

### H1. Three admins, including the old "testing" account, and no two-step login (High)

**What an attacker could do:** anyone who gets into any admin account can read every member's name,
email and phone, export them, add points to any account, and reset any member's password (the admin
is shown the temporary password), then clear that member's PIN and spend their points.

**Proof:** read-only query: 3 admins (the main admin, "testing", Gallen Tan), all approved; "testing"
last signed in on 14 Dec 2026; `auth.mfa_factors` is empty, so nobody uses two-step login.

**Fix (owner, Supabase dashboard / Clients page):** take Admin off "testing" on the Clients page, then
delete the user in Supabase > Authentication > Users (it has 0 points). Later: two-step login for
admins (Supabase TOTP is free; needs a small website change).
**Built on 26 December 2026**, database step 022: [two-step-login.md](../two-step-login.md). It closes this finding once every staff member uses it.

### M1. Anyone can sign up with someone else's email (Medium)

**What an attacker could do:** register with a real customer's email address. The real person then
can't register, and if an admin approves the sign-up, the attacker has an account in that person's name.

**Proof:** "Confirm email" is off on purpose (admin approval is the gate), and `set_member_status()`
marks the email confirmed when an admin approves. There is no CAPTCHA on sign-up.
(The live Auth settings could not be read from here, so this rests on the project notes and the code.)

**Fix:** before approving, check the member by WhatsApp on the phone number they gave. Turn Confirm
email back on once the client's email sender is set up (already in the future plan). Optional:
Supabase CAPTCHA (Cloudflare Turnstile, free) to stop bot sign-ups; it needs a small website change.

### M2. A member can pose as another member on the points screens (Medium)

**What an attacker could do:** change their own name through the API (the website doesn't need to
offer it) to, say, `Gallen Tan (Earth Card ID No. 00000001)`, or hide text-direction characters in it.
The Pay and Collect screens show `name (Earth Card ID No. …)`, so a payer could be fooled about who
they are paying.

**Proof:** members may update `profiles.name`; the only check on it is 2–100 characters
(`profiles_name_check`); `_pt_label()` builds the label as `name || ' (Earth Card ID No. ' || … || ')'`.

**Fix (011):** a check on names that refuses invisible and text-direction characters and the words
"Earth Card"; the Register form gives the same message. All 7 current names pass.

**Closed (016):** `supabase/migrations/016_member_card.sql` stops members changing their registered name after joining.
It takes effect once 016 is run on the live project.

### L1. Rights wider than the site needs (Low)

Today's row rules block all of these, so none is open now. Each is one future mistake away from a hole.

- Visitors hold insert/delete/truncate rights on `profiles`, `promo_codes`, `promo_redemptions`.
- Members hold truncate rights on tables, can insert profile rows (blocked only by having no row rule),
  and can set their own `redeemed_at` time on a promo redemption.
- 6 functions can be called by visitors over the API, 4 of them trigger functions
  (Supabase advisor "Public Can Execute SECURITY DEFINER Function").
- `_pt_err` and `_pt_pin_message` have no fixed search_path (advisor warning).

**Proof:** `information_schema.role_table_grants`, `has_column_privilege`, and the advisor results.

**Fix (011):** takes those rights away, and adds a second lock on `profiles`: a request made straight
from the website may only change name and phone, even if an UPDATE right is granted by mistake later (016: phone only).
Admin buttons and the Edge Function still work (tested). `rls_auto_enable()` is Supabase's own helper
and is left alone; called over the API it does nothing.

### L2. "Must change password" can be skipped (Low)

**What could happen:** after an admin reset, a member can call `finish_password_change()` directly and
keep the temporary password, which the admin and the WhatsApp chat have seen.

**Fix (011 + Edge Function):** the Edge Function records the temporary password's hash (never the
password); `finish_password_change()` refuses until the password is different.

### L3. No security headers (Low)

GitHub Pages can't send a Content-Security-Policy or anti-framing header, so another site could show
the admin pages inside a frame. The live headers could not be checked from here. **Fix at go-live:**
put Cloudflare in front of the client's domain (already suggested) and add the headers there. Not
changed in this PR because it needs testing in a real browser.

### L4. Leaked-password check is off (Low)

Supabase's check against known leaked passwords is a Pro plan feature. On the free plan, set the
password minimum to 8 characters in Supabase (still on the owner's list).

### I1. A Send code works like cash until it expires (Info)

Anyone who sees a photo of a Send QR code can collect it first, unless the sender locked it to a
member's Earth Card ID No. Codes expire after 30 minutes. Option: have the app ask for the receiver's
ID No. by default.

## Owner's list (Supabase dashboard)

1. Take Admin off "testing", then delete it in Authentication > Users.
2. Authentication > Providers > Email: password minimum 8 characters.
3. Optional: CAPTCHA protection (needs a small website change too).
4. Privacy notice review (from the go-live plan).

## Applying 011

1. Supabase > SQL Editor: run `supabase/migrations/011_security_hardening.sql` (safe to re-run).
2. Redeploy the `admin-reset-password` Edge Function from `supabase/functions/admin-reset-password/index.ts`.
3. Merge the PR so the Register form shows the name message.

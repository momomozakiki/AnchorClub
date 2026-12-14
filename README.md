# AnchorClub: free marine membership site

Clients register → their details go into a real Postgres database → you get a WhatsApp message →
each client sees only the promo codes their tier (Basic / Silver / Gold) allows. There's also an admin page for
searching clients, changing tiers, managing promos and exporting a CSV.

**Total cost: $0.** No server to rent or maintain.

| Piece | Service (free tier) | Job |
|---|---|---|
| Website | GitHub Pages (or Cloudflare Pages / Netlify) | Serves the static React site |
| Database + login | Supabase (Postgres + Auth) | Stores clients/promos, hashes passwords, **enforces tier rules** |
| WhatsApp alert | Formspree + its WhatsApp plugin | Forwards each new registration to your phone |
| WhatsApp chat | WhatsApp click-to-chat link (`wa.me`) | The Join button also opens WhatsApp with the member's details pre-filled; they tap Send. Admins change the number on the Admin page (stored in `site_settings`) |

Stack: React + TypeScript + Tailwind CSS (Vite). Rules live in `supabase/schema.sql` as Postgres Row Level Security.

## 1. Try it right now (demo mode, zero setup)

```bash
npm install
npm run dev        # open the URL it prints
```
With no `.env`, the site runs in **demo mode**: data is kept in your browser only. Demo logins:
`admin@demo.test / admin1234`, `silver@demo.test / member1234`, `gold@demo.test / member1234`.

## 2. Make it real (about 20 minutes)

**a. Database (Supabase)**
1. Create a free project at supabase.com.
2. SQL Editor → paste all of `supabase/schema.sql` → Run.
3. Keep Authentication → Sign In / Providers → Email → *Confirm email* on, so nobody can log in with someone else's email.
   Supabase's built-in email sender only delivers to members of your Supabase team, a couple of emails an hour,
   so most members won't get the link until you add your own SMTP. Meanwhile an admin can confirm a member on the
   **Clients** page: unconfirmed members show a *Not confirmed* tag and a **Confirm** button.
4. Project Settings → API: copy the **Project URL** and **anon public key**.

**b. WhatsApp notification (Formspree)**
1. Create a free form at formspree.io; copy its id (the part after `/f/`).
2. In that form's Plugins, enable **WhatsApp** and verify your number with the 6-digit code.

**c. Configure and run**
```bash
cp .env.example .env    # fill in the three values
npm run dev
```
Register yourself on the site, then make yourself admin in the Supabase SQL Editor:
```sql
update public.profiles set is_admin = true where email = 'you@example.com';
```

**d. Publish for free (GitHub Pages)**
1. Push this folder to a new **public** GitHub repo (Pages on private repos needs a paid GitHub plan).
2. Settings → Pages → Source: **GitHub Actions**.
3. Fill in `.env.production` (Supabase URL, publishable/anon key, Formspree id). These are public values; never put the `secret`/`service_role` key there.
4. Push to `main`; `.github/workflows/deploy.yml` builds and publishes it to `https://<you>.github.io/<repo>/`.
5. In Supabase → Authentication → URL Configuration, set the Site URL to that address.

## Managing admins
The first admin is set once with the SQL command above. After that, open **Admin** on the site and use the
**Admin** switch next to any member. The database refuses removing your own admin access or the last admin.

## Database updates
If you ran `schema.sql` before a new feature was added, run the matching file from `supabase/migrations/` once
in the SQL Editor (e.g. `002_admin_switch.sql` for the admin switch, `003_site_settings.sql` for the editable WhatsApp number,
`004_confirm_email.sql` for the admin Confirm button on the Clients page).

## Free-tier limits to know (check each provider's current pricing page)
- **Formspree Free:** 50 submissions/month. After that, alerts stop but registration still works, because the
  notification is fire-and-forget.
- **Supabase Free:** projects are paused after a period of inactivity (about a week). Unpause from the dashboard.
- **Custom domain:** optional and costs only the domain itself (~$10/yr). GitHub Pages supports it for free.

## How it's built (layers)
```
src/ui/        presentation: pages + Tailwind components
src/domain/    business rules: tiers, eligibility, validation (no framework imports)
src/data/      data access: Backend interface, Supabase + demo implementations, WhatsApp notifier
supabase/      the real security boundary: tables, constraints, RLS policies, triggers
```

## Security notes
- The anon key is public by design; **Row Level Security** is what stops a client from reading others' data,
  upgrading their own tier, seeing or redeeming higher-tier promos, or creating promos. All of this is tested.
- Passwords are handled by Supabase Auth (hashed); the app never stores or sends them.
- Registration is refused at the database level unless the consent box is ticked; `consent_at` records it.
- `src/ui/pages.tsx` → `Privacy` is a **template**. Have it reviewed before collecting real customer data.

# Website hosting on Cloudflare

Cloudflare replaces **GitHub Pages** only. The code stays on GitHub, and members, logins and points stay in Supabase.

**The website's address since 27 December 2026: https://anchorclub.kbsim2004.workers.dev** (the owner chose the free address and said yes to the move).
The old address, https://momomozakiki.github.io/AnchorClub/, shows "AnchorClub has moved" and goes to the same page at the new one after 6 seconds.

Cloudflare follows `main`: every merge publishes there and on GitHub Pages at once, with the same Singapore database (`andtpmncxiasfsxetgwi`).
Preview builds for other branches are off. Part A is done. Left for the owner: what remains of part B (logging in works), and step 4 of part C.

## A. Connect the repo (done on 26 December 2026)

Kept for another project. The production branch is `main` now.

The Cloudflare account, its terms and the sign-in are the owner's to do. Names of buttons are from Cloudflare's guides, so a
screen may look a little different.

1. Sign in at dash.cloudflare.com and open **Workers & Pages**.
2. Choose **Create application**, then **GitHub**. When GitHub asks what Cloudflare may see, pick **Only select repositories** and **anchorclub**.
3. Select **anchorclub** and fill in:

   | Setting | Value |
   |---|---|
   | Name | `anchorclub` (must be exactly this) |
   | Git branch (production branch) | `claude/cloudflare-hosting-vgojgp` |
   | Build command | leave empty; the deploy command builds and checks the site itself |
   | Deploy command | `npx wrangler deploy` |
   | Preview builds for other branches | off |

   No secrets or variables are needed.
4. Choose **Save and Deploy**. The test address looks like `https://anchorclub.<your-name>.workers.dev`.

**If the form doesn't ask for a branch,** the first build uses `main`, which has no Cloudflare setup yet. Cloudflare may then open a
pull request on GitHub with its own setup: close it, don't merge it. In the project go to **Settings > Build > Branch control**,
pick the branch above and turn **Enable Preview Builds** off. The next push to that branch builds the right version.

## B. Test the new address

**This address uses the real database in Singapore.** Anything saved there is really saved. Do each check on a phone and a computer.

- [ ] Home page: pictures show and the YouTube video plays, also full screen.
- [ ] Log in as a member: offers, News and Profile open.
- [ ] Log in as an admin: Clients opens, and **CSV export** downloads a file.
- [ ] The WhatsApp link at the bottom opens WhatsApp.
- [ ] Register one test member: WhatsApp opens with the details filled in. Reject or delete the test member afterwards.
- [ ] Reset that test member's password as an admin, and use **Copy** on the temporary password.
- [ ] Refresh a page while logged in: you stay logged in.

If something doesn't work, press F12 on a computer and look in **Console** for a line with "Content Security Policy". It names what was blocked.

## C. Switch over (done on 27 December 2026, with the free address)

**The address:** the free `workers.dev` one, the owner's choice. Cloudflare advises an own domain for a business site. If the club buys one
later, follow [own-address.md](own-address.md#what-you-do): members then change address once more.

1. Done: the branch is merged into `main`. GitHub Pages also publishes that build, and works as before.
2. Done: Cloudflare's production branch is `main`. Each update to `main` goes there by itself.
3. Done on 27 December 2026: in Supabase, project **anchorclub-sg**, **Authentication > URL Configuration**:
   - **Site URL:** `https://anchorclub.kbsim2004.workers.dev/`
   - **Redirect URLs:** the same address beside the old one.

   The site itself sends no login emails today, so this matters only for links in emails that Supabase sends.
4. **The owner's:** change the address wherever it is shared: WhatsApp messages, the YouTube page, printed QR codes.
5. Done: the old address sends visitors on. The new address is written in `.github/workflows/deploy.yml`, so nothing needs setting on GitHub.
   **Keep GitHub Pages on:** it does the forwarding. Turned off, old links and printed QR codes would stop working.
6. Done: a phone app built from now on opens the new address. Version 0.19.0 and older open the old one and are sent on. The website's address in
   the database (staff can set it on the website, **Settings > Phone app**) is empty, so it needs no change.

**Why the new site can't forward to itself:** only the GitHub Pages workflow sets the address, and the page never forwards to the address it is
already on. `tests/address.test.ts` checks both.

Members log in once more at the new address, because a browser keeps logins per address. Their accounts and points don't change.

## D. Go back

- **The whole move:** on GitHub, open the pull request "The website moves to its Cloudflare address", press **Revert** and merge that into `main`.
  The old address is the website again once the publish is done. The Cloudflare address keeps working beside it, with the same data. Set the Supabase Site URL back too.
- **One bad update on Cloudflare:** **Deployments**, the three-dot menu on the last good version, **Rollback**. Then fix `main`, or the next update brings the problem back.
- **Leave Cloudflare:** do the first point, share the GitHub Pages address again, and only then delete the Cloudflare project.

---

## How it is built

| File | Job |
|---|---|
| `wrangler.jsonc` | Tells Cloudflare to serve `dist/`, and to run the build and its check before every deploy |
| `public/_headers` | The security headers |
| `scripts/check-live-build.mjs` | Stops the deploy if the build has demo logins or a secret key, lacks the Supabase settings, or doesn't fit the security headers |
| `tests/liveBuild.test.ts` | Tests of that check (`bun test tests/`) |
| `.node-version` | Node 22, the same as the GitHub workflows (Cloudflare's default is 24) |
| `package.json` | `npm run build:cloudflare`, and Cloudflare's tool `wrangler` at a fixed version |

`.github/workflows/deploy.yml` publishes the old address, with the "has moved" page in front.

**Workers, not Pages.** Cloudflare has two products that can host this site. Both are free for it. Workers static assets is the one
Cloudflare adds new features to. Pages has one advantage: it accepts a domain whose nameservers are elsewhere. If the
nameservers can't be moved, use Pages instead: the same `_headers` file works there, with build command `npm run build:cloudflare` and output folder `dist`.

### Logic and flow check, before coding

| Question | Answer |
|---|---|
| Do page addresses work? | Yes. Pages are `#login`, `#news` and so on, so the server only ever sends `/`. |
| Can a demo version go live? | No. The check runs inside the deploy command, so no dashboard setting can skip it. |
| Does login work from a new address? | Supabase and the password-reset function accept any address. |
| Would the popup for WhatsApp break? | The register form opens a blank tab, then points it to WhatsApp. `same-origin-allow-popups` keeps that working. |
| Would YouTube break? | Its player needs to know which site shows it, so the referrer is cut to the site address and not removed. |
| Can unfinished work leak? | Preview addresses are off, because every branch uses the live database. |
| Can old and new files mix after an update? | A long cache time was tried and removed: Cloudflare also put it on "not found" answers, which could leave a browser stuck. |

### Security headers

This closes L3 in `docs/reviews/security-check-2026-12.md`: the site is on Cloudflare since 27 December 2026.

| Header | What it does here |
|---|---|
| Content-Security-Policy | Scripts and styles only from the site; data only to Supabase and Formspree; frames only from YouTube's privacy-enhanced player |
| `frame-ancestors`, X-Frame-Options | No other site can show AnchorClub inside a frame |
| Permissions-Policy | Camera, microphone, location, payment and USB are off; the website uses none of them |
| Strict-Transport-Security | Browsers use https only, for one year |
| X-Content-Type-Options, Referrer-Policy, Cross-Origin-Opener-Policy | Standard protections, set so the WhatsApp tab and YouTube still work |

**Change `public/_headers` in the same update when the website starts to use:**
- another Supabase project, or a Supabase address on an own domain (the build check covers the first)
- pictures or files from Supabase storage: add the address to `img-src`, or `media-src` for sound and video
- the camera (a QR scanner) or the microphone (voice messages): change `camera=()` or `microphone=()` to `(self)`
- web fonts, maps, analytics, a CAPTCHA or any other outside service

### Checked against `feat/app-redesign` (25 December 2026)

No clash today. That branch changes the phone app, database steps and documents, and none of the website's code. The phone app talks to
Supabase directly, so these headers don't touch it. The planned chat is phone-first; if it comes to the website, voice messages and files need the changes above.

### What was tested

- Build, type check, lint and 74 tests pass, 11 of them for the new check (again on 26 December 2026, with the Singapore address).
- Cloudflare's own tool ran the full build and check as a trial deploy, without publishing. With the live settings taken away it refused.
- Served on Cloudflare's local server: the page, script and icon load with all headers, and unknown addresses, `_headers` and `.env.production` answer 404.
- Every outside address in the built site was compared with the Content-Security-Policy.

**Not tested yet:** a real browser, the live Supabase login and YouTube under these headers, and Cloudflare's dashboard. Part B covers them.

### Sources

- https://developers.cloudflare.com/workers/ci-cd/builds/
- https://developers.cloudflare.com/workers/ci-cd/builds/build-branches/
- https://developers.cloudflare.com/workers/static-assets/headers/
- https://developers.cloudflare.com/workers/static-assets/migration-guides/migrate-from-pages/
- https://developers.cloudflare.com/workers/configuration/routing/workers-dev/
- https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/
- https://supabase.com/docs/guides/auth/redirect-urls

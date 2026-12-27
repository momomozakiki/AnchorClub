# The club's own web address, and emails (stage 10)

**What it is:** everything that is ready for the day the club has its own address (such as `anchorclub.club`), and the steps only the owner can do.
**Built and tested on 26 December 2026.** Nothing of it shows until you do the steps. Hosting itself: [cloudflare-hosting.md](cloudflare-hosting.md).

**Since 27 December 2026 the website is on Cloudflare's free address,** https://anchorclub.kbsim2004.workers.dev, and the old GitHub address leads there. This page is for the
day the club buys its own. The free address keeps working beside the own one: `MOVED_TO` changes only where the GitHub address leads.

## What is ready

| Part | What it does | Turned on by |
|---|---|---|
| "AnchorClub has moved" | The old GitHub address says where the club is now, and goes to the same page there after 6 seconds | On since the move to the free address. The variable `MOVED_TO` on GitHub sends it to an own address instead |
| Confirm your email | A new member gets an email with one button. The website says so, thanks them after the press, and can send it again | **Confirm email** in Supabase |
| The email's text | In the club's words: [email/confirm-your-email.html](email/confirm-your-email.html) | pasted into Supabase |

An admin still approves every member, as today. Approving somebody who never pressed the button confirms them too.

## What you do

**Money:** the address costs about US$12 to 16 a year ([costs](google-play/3-all-costs.md)). The email sender is free for a small club.

1. **Decide in whose name** the address is bought: yours, the client's or a company's. Moving it later is possible, but a nuisance.
2. **Buy it.** Before paying, check that its **nameservers can be changed**: Cloudflare needs that.
3. **Cloudflare > Add a domain,** free plan. It shows two nameservers: type them in where you bought the address. It can take a day.
4. **Cloudflare > Workers & Pages > anchorclub > Settings > Domains & Routes > Add > Custom domain:** the address. Open it: the club's website shows.
5. **Part B** of [cloudflare-hosting.md](cloudflare-hosting.md#b-test-the-new-address) on the new address.
6. **Supabase > Authentication > URL Configuration:** Site URL = the new address with `/` at the end. Redirect URLs: the same, and keep the older ones.
7. **GitHub > the repository > Settings > Secrets and variables > Actions > Variables > New:** `MOVED_TO` = `https://` and the new address. Then
   **Actions > Deploy to GitHub Pages > Run workflow.** The GitHub address now points to the club's own.
8. **Emails:** make an account at an email sender (Resend is the one in the cost list), add the address there, and copy the records it shows into Cloudflare > DNS.
9. **Supabase > Authentication > Emails > SMTP Settings:** type in what the sender gives you: host, port, user, password, and `no-reply@` your address.
   **The password goes only there,** not in a chat and not in this repository.
10. **Supabase > Authentication > Emails > Confirm signup:** subject `Confirm your email`, and paste the text of the file above.
11. **Supabase > Authentication > Sign In / Providers > Email:** turn **Confirm email** on. Join with an address of your own that isn't a member yet: that is the test.

Tell Claude the address after step 2, and it does the parts that are not yours: the links in the documents and in the phone app.

## Logic and flow check

| Found | Done |
|---|---|
| The link in the email brings its answer behind the `#`, where this website keeps its page names. The member would have seen the home page and no word | It is read first, and the page says "your email is confirmed" |
| "Your membership is waiting for approval" was shown to somebody who only hadn't pressed the link | They are told to look for the email, with a button to send it again |
| Supabase's own sender [gives 2 emails an hour, only to the project's team](https://supabase.com/docs/guides/auth/auth-smtp) | So **Confirm email** stays off until step 9 is done. Afterwards the limit is 30 an hour, which can be raised |
| The old address must not take a login along to the new one | Only page names go along, never what an email link brought. Members log in once more |
| Email links would lead to the old address | They lead to whatever address the member joined on, if it is in Redirect URLs (step 6) |

## Decisions, with the reason

| Decided | Why |
|---|---|
| **No CAPTCHA** (item 26, optional) | Tried on Supabase's own login service: once it is on, **every** login without it is refused, not only joining. The phone app would be locked out. An admin approves each member anyway |
| "Forgot password" stays with WhatsApp and an admin | Your decision of 15 December 2026. With a real sender, a reset by email can be added later |
| The old address goes on by itself, with a page in between | Members see that the address changed and save the new one |

## Tests

| What | Where | Result on 26 December 2026 |
|---|---|---|
| Joining, the email, its button, used twice, sent again, an unknown address, approval without the press: the website's own code, Supabase's own login service, a mailbox on this computer | `supabase/tests/run_email_tests.sh` | 12 of 12 |
| The moved page: same page, only https, never a login | `tests/address.test.ts` | Pass |

**Not tested:** a real address, a real sender, and how the email looks in Gmail or Outlook.

## The way back

Delete the variable `MOVED_TO` and run the workflow again: the GitHub address leads to the free Cloudflare address again. Turn **Confirm email** off: joining is as today.

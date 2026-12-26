// The website's own code with "Confirm email" on, against Supabase's own login service and a mailbox in a folder. Run by run_email_tests.sh.
import { readdirSync, readFileSync } from 'node:fs'
import { config } from '../../src/config'
import { makeSupabaseBackend } from '../../src/data/supabaseBackend'
import { MSG } from '../../src/data/types'
import { emailLink } from '../../src/domain/emailLink'

const SITE = 'https://anchorclub.example/'
Object.assign(config, { supabaseUrl: `http://127.0.0.1:${process.env.GATE_PORT}`, supabaseAnonKey: 'public', siteAddress: SITE })
const box = process.env.MAILBOX!, pw = 'Test-pass-1234'
let bad = 0
const check = (name: string, ok: boolean, detail?: unknown) => { if (!ok) bad++; console.log(ok ? 'PASS' : 'FAIL', name, ok ? '' : JSON.stringify(detail ?? '')) }
const refused = async (p: Promise<unknown>) => { try { await p; return '' } catch (e) { return (e as Error).message } }
/** Quoted-printable, as mail programs read it. */
const plain = (s: string) => s.replace(/=\r?\n/g, '').replace(/=([0-9A-F]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16)))
async function mails(n: number) {
  for (let i = 0; i < 100 && readdirSync(box).length < n; i++) await Bun.sleep(50)
  return readdirSync(box).sort().map((f) => plain(readFileSync(`${box}/${f}`, 'latin1')))
}
const linkIn = (mail: string) => mail.match(/href="([^"]+\/verify[^"]+)"/)![1].replaceAll('&amp;', '&')
/** Presses the link as a browser does, and looks at where it leads. */
async function press(link: string) {
  const u = new URL(link)
  const r = await fetch(`http://127.0.0.1:${process.env.AUTH_PORT}/verify${u.search}`, { redirect: 'manual' })
  return new URL(r.headers.get('location') ?? 'about:blank')
}

const site = makeSupabaseBackend()
const person = (email: string) => ({ name: 'New Person', email, phone: '+65 8222 2222', password: pw, nationality: 'SG', consent: true })
const joined = await site.register(person('new@demo.test'))
check('joining sends an email, and nobody is logged in', joined.profile === null && joined.mail === true && (await site.currentProfile()) === null, joined)
const first = (await mails(1))[0]
check('it goes to them, with the club\'s own words', /^To: <?new@demo\.test/m.test(first) && first.includes('Confirm your email') && first.includes('AnchorClub'), first.slice(0, 600))
check('logging in before says what to do', (await refused(site.login('new@demo.test', pw))) === MSG.confirmFirst)
await Bun.sleep(1100) // the test server allows one email a second for an address
const twice = await site.register(person('new@demo.test'))
const newest = (await mails(2))[1]
check('joining again before pressing the link sends a new one, and makes no second member', twice.mail === true && linkIn(newest) !== linkIn(first), twice)
const at = await press(linkIn(newest))
check('the link leads to the website, which says thank you', at.origin + '/' === SITE && emailLink(at.hash) === 'confirmed', at.href.slice(0, 80))
check('then an admin has to approve them, as before', (await refused(site.login('new@demo.test', pw))) === MSG.stillWaiting)
check('the link works once', emailLink((await press(linkIn(newest))).hash) === 'expired')

await site.register(person('lost@demo.test'))
const before = readdirSync(box).length
await Bun.sleep(1100)
check('the email can be sent again', (await refused(site.resendConfirmation('lost@demo.test'))) === '' && (await mails(before + 1)).length === before + 1)
check('for an address nobody registered: the same answer, and no email', (await refused(site.resendConfirmation('nobody@demo.test'))) === '' && (await Bun.sleep(300), readdirSync(box).length === before + 1))
check('joining with a confirmed address is noticed', (await refused(site.register(person('new@demo.test')))) === MSG.alreadyRegistered)
const admin = makeSupabaseBackend()
await admin.login('boss@demo.test', pw)
const all = await admin.listClients(), lost = all.find((c) => c.email === 'lost@demo.test')!
check('each person is one member', all.length === 3, all.map((c) => c.email))
await admin.setStatus(lost.id, 'approved')
check('approving somebody without the click confirms them too', (await site.login('lost@demo.test', pw)).status === 'approved')
console.log(bad ? `${bad} failed` : 'All email checks passed')
process.exit(bad ? 1 : 0)

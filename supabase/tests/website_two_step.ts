// The website's own code against a throwaway local project: setting two-step login up, the code, a lost phone, a new password.
// Run by run_two_step_tests.sh with GATE_PORT and SECRETS from there.   bun supabase/tests/website_two_step.ts
import { createHmac } from 'node:crypto'
import { config } from '../../src/config'
import { makeSupabaseBackend } from '../../src/data/supabaseBackend'
import { twoStepScreen } from '../../src/domain/twoStep'

Object.assign(config, { supabaseUrl: `http://127.0.0.1:${process.env.GATE_PORT}`, supabaseAnonKey: 'public' })
let bad = 0
const check = (name: string, ok: boolean, detail?: unknown) => { if (!ok) bad++; console.log(ok ? 'PASS' : 'FAIL', name, ok ? '' : JSON.stringify(detail ?? '')) }
const refused = async (p: Promise<unknown>) => { try { await p; return '' } catch (e) { return (e as Error).message } }
/** What an authenticator app shows. */
function totp(secret: string, step = 0) {
  let bits = ''
  for (const c of secret) bits += 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c).toString(2).padStart(5, '0')
  const key = Buffer.from(bits.match(/.{8}/g)!.map((b) => parseInt(b, 2)))
  const n = Buffer.alloc(8); n.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30000) + step))
  const h = createHmac('sha1', key).update(n).digest(), o = h[19] & 15
  return String((h.readUInt32BE(o) & 0x7fffffff) % 1e6).padStart(6, '0')
}
const [email, pw] = ['dev@demo.test', process.env.PW!]
const site = makeSupabaseBackend()

let me = await site.login(email, pw)
check('at first the login is as before', twoStepScreen(me) === null && me.permissions!.includes('permissions.manage'), me)
const first = await site.startTwoStep('Phone')
check('the QR code is a picture the page may show', first.qr.startsWith('data:image/svg+xml') && decodeURIComponent(first.qr).includes('</svg>') && /^[A-Z2-7]{32}$/.test(first.secret), first.qr.slice(0, 80))
const again = await site.startTwoStep('Phone')
check('starting twice is fine', again.id !== first.id)
check('a wrong first code says so and changes nothing', (await refused(site.verifyTwoStep('000000', again.id))).startsWith('Wrong code') && !(await site.currentProfile())!.twoStep!.setUp)
await site.verifyTwoStep(totp(again.secret), again.id)
me = (await site.currentProfile())!
check('set up: the recovery codes come next', twoStepScreen(me) === 'codes' && me.permissions!.includes('permissions.manage'), me)
const codes = await site.newRecoveryCodes()
check('ten codes, and nothing is left to do', codes.length === 10 && twoStepScreen(await site.currentProfile()) === null)

const other = makeSupabaseBackend() // another browser: this program keeps its login only in memory
let you = await other.login(email, pw)
check('another browser: the code is asked, and only a member is behind it', twoStepScreen(you) === 'code' && !you.permissions!.includes('clients.view') && you.permissions!.includes('news.read'), you)
check('wrong code', (await refused(other.verifyTwoStep('123456'))).startsWith('Wrong code'))
check('changing the password asks for the code first', (await refused(other.changePassword(pw, 'Another-pass-1'))).startsWith('Type the code'))
check('the staff page of two-step login is closed', (await refused(other.twoStepStaff())).includes('Only the Developer'))
await other.verifyTwoStep(totp(again.secret, 1))
you = (await other.currentProfile())!
check('the right code opens everything', twoStepScreen(you) === null && you.permissions!.includes('permissions.manage'), you)
check('wrong old password', (await refused(other.changePassword('nope-nope-1', 'Another-pass-1'))) !== '')
await other.changePassword(pw, 'Another-pass-1')
check('a new password, and the login with the code goes on', (await other.currentProfile())!.twoStep!.done)
await other.changePassword('Another-pass-1', pw)

const staff = (await other.twoStepStaff())!
check('the staff list', staff.canRequire && !staff.required && staff.staff.some((p) => p.me && p.setUp && p.codesLeft === 10) && staff.staff.some((p) => !p.setUp), staff)
await other.requireTwoStep(true, 'Everybody now')
const boss = makeSupabaseBackend()
check('required: somebody without it is asked to set it up', twoStepScreen(await boss.login('boss@demo.test', pw)) === 'set_up')

const lost = makeSupabaseBackend()
await lost.login(email, pw)
check('a wrong recovery code', (await refused(lost.recoverTwoStep('AAAA-2222'))).includes('wrong'))
check('the lost phone: a recovery code', (await lost.recoverTwoStep(codes[3])) === 9)
check('then a new phone, at once', twoStepScreen(await lost.currentProfile()) === 'set_up')
const phone = await lost.startTwoStep('New phone')
await lost.verifyTwoStep(totp(phone.secret), phone.id)
you = (await lost.currentProfile())!
check('and everything is back, with nine codes left', twoStepScreen(you) === null && you.twoStep!.codesLeft === 9 && you.permissions!.includes('permissions.manage'), you)
check('the only phone stays while it is required', (await refused(lost.removePhone(you.twoStep!.phones[0].id))).includes('required'))
await lost.requireTwoStep(false, 'Tests are over')
await lost.removePhone(you.twoStep!.phones[0].id)
check('stopped: as in the beginning', !(await lost.currentProfile())!.twoStep!.setUp)
check('the change log tells it', (await lost.listChanges())!.filter((c) => c.field === 'two_step').length >= 4)
const member = makeSupabaseBackend()
check('a member never hears of it', (await member.login('amy@demo.test', pw)).twoStep === null)
console.log(bad ? `${bad} failed` : 'website: all passed')
process.exit(bad ? 1 : 0)

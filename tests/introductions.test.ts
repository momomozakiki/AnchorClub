import { beforeEach, describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import { DEMO_CURRENCIES } from '../src/data/demoIntroductions'
import type { Profile } from '../src/data/types'
import { opensDeals, opensIntroductions } from '../src/domain/features'
import { addAmounts, contactProblem, dealProblems, dealsCsv, dealWords, groupOf, introductionWords, moneyText, personWays, readAmount, startContact, tellsContact, waitingText, whyProblem, type DealContent, type Introduction } from '../src/domain/introductions'
import { earthCardNo } from '../src/domain/membership'
import { BottomNav } from '../src/ui/nav'

const sql = readFileSync(new URL('../supabase/migrations/020_introductions_deals.sql', import.meta.url), 'utf8')
const SGD = DEMO_CURRENCIES[0], JPY = DEMO_CURRENCIES.find((c) => c.code === 'JPY')!

test('the demo has the same currencies as the database step', () => {
  const rows = [...sql.matchAll(/\('([A-Z]{3})', '([^']+)', (\d), \d+\)/g)].map((m) => ({ code: m[1], label: m[2], decimals: Number(m[3]) }))
  expect(rows.length).toBe(18)
  expect(DEMO_CURRENCIES).toEqual(rows)
})

describe('amounts stay exact', () => {
  test('read as typed, or refused; never rounded', () => {
    const read = (t: string, c = SGD) => { const r = readAmount(t, c); return 'amount' in r ? r.amount : null }
    expect(['12500', '12,500.5', '0.01', ' 007.10 ', '123456789012345.67'].map((t) => read(t))).toEqual(['12500.00', '12500.50', '0.01', '7.10', '123456789012345.67'])
    expect(['', '-5', '12.345', '1.234,50', '12,34', '1e5', 'SGD 5', '1234567890123456'].map((t) => read(t))).toEqual(Array(8).fill(null))
    expect([read('150000', JPY), read('100.5', JPY), 'amount' in readAmount('5', undefined)]).toEqual(['150000', null, false])
  })
  test('shown with commas, and added to the last cent', () => {
    expect([moneyText('1234567.89', 'SGD'), moneyText('150000', 'JPY'), moneyText('0.05')]).toEqual(['SGD 1,234,567.89', 'JPY 150,000', '0.05'])
    expect([addAmounts(['0.10', '0.20'], 2), addAmounts(['9007199254740993', '1'], 0), addAmounts([], 2)]).toEqual(['0.30', '9007199254740994', '0.00'])
  })
})

test('words that give a phone number or an email address away are refused, years and amounts are not', () => {
  for (const t of ['Call him on 8123 4567', 'ben@work.example', '+65-8123-4567', 'WhatsApp 6581234567']) expect([t, tellsContact(t)]).toEqual([t, true])
  for (const t of ['Built 2026-2027 for 1,500,000 dollars', 'Since 2026-12-26', 'on 26/12/2026, 3000 sq ft', 'unit 04-64']) expect([t, tellsContact(t)]).toEqual([t, false])
  expect(whyProblem('Hi')).toContain('few words')
})
test('contact details: at least one, in the right form, and only safe links', () => {
  expect(contactProblem({})).toContain('at least one')
  expect(contactProblem({ phone: '8123 4567' })).toContain('+')
  expect(contactProblem({ email: 'a@b.example' })).toBeNull()
  expect(startContact({ phone: '8123 4567', email: 'a@b.example' })).toEqual({ phone: '', whatsapp: '', email: 'a@b.example' })
  expect(personWays({ whatsapp: '+65 8123 4567', email: 'a@b.example' }).map((w) => w.href)).toEqual(['https://wa.me/6581234567?text=Hi%2C%20we%20were%20introduced%20on%20AnchorClub.', 'mailto:a@b.example'])
})
test('the menu words', () => expect([waitingText({ introductions: 1, deals: 0, any: true }), waitingText({ introductions: 2, deals: 1, any: true })]).toEqual(['1 introduction waits for you.', '2 introductions and 1 deal wait for you.']))

const day = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(Date.now())
const deal = (x: Partial<DealContent> = {}): DealContent => ({ what: 'Kitchen renovation', amount: '12,500.50', currency: 'SGD', day, seller: 'me', ...x })
test('the deal form says what to mend, box by box', () => {
  expect(dealProblems(deal(), DEMO_CURRENCIES, day)).toEqual({})
  expect(Object.keys(dealProblems(deal({ what: '', amount: '0', day: '2999-01-01', seller: '' }), DEMO_CURRENCIES, day)).sort()).toEqual(['amount', 'day', 'seller', 'what'])
  expect(dealProblems(deal({ day: '2026-01-01' }), DEMO_CURRENCIES, day, '2026-12-01').day).toContain('before the introduction')
})

describe('demo mode follows the database rules', () => {
  beforeEach(() => resetDemoData())
  const as = (who: 'admin' | 'super' | 'helper' | 'wood' | 'water') => demo.login(`${who}@demo.test`, who === 'wood' || who === 'water' ? 'member1234' : 'admin1234')
  const key = () => crypto.randomUUID()
  const mine = async () => (await demo.myIntroductions())!.list
  const menu = (me: Profile, business?: { introductions: number; deals: number; any: boolean }) => renderToStaticMarkup(createElement(BottomNav, { me, path: '/', dots: { business } }))
  const WOOD = { phone: '+65 8000 0001' }, WATER = { email: 'gia@work.example' }
  /** Sam Wood and Gia Water, by Hana from the staff. */
  async function introduced() {
    await as('helper')
    await demo.startIntroduction({ card: '2', name: 'sam wood' }, { card: '00000003', name: 'Gia Water' }, 'Both work on shop houses.', null, key())
    await as('wood'); const [i] = await mine(); await demo.acceptIntroduction(i.id, WOOD)
    await as('water'); await demo.acceptIntroduction(i.id, WATER)
    return i.id
  }

  test('no contact detail before both said yes, and exactly what was typed after', async () => {
    await as('helper')
    const k = key()
    for (let n = 0; n < 2; n++) await demo.startIntroduction({ card: '2', name: 'sam wood' }, { card: '3', name: 'Gia Water' }, 'Both work on shop houses.', null, k)
    expect((await mine()).length).toBe(1)
    await as('wood')
    let [i] = await mine()
    expect([i.state, i.other, i.name, i.contact, introductionWords(i).tag]).toEqual(['answer', 'Gia Water', undefined, undefined, 'Your answer?'])
    expect(await demo.introductionsMe()).toEqual({ introductions: 1, deals: 0, any: true })
    expect(await demo.acceptIntroduction(i.id, WOOD)).toBe('open')
    await as('water')
    ;[i] = await mine()
    expect(JSON.stringify(i)).not.toContain('8000')
    expect(await demo.acceptIntroduction(i.id, WATER)).toBe('met')
    expect((await mine())[0].contact).toEqual(WOOD)
    await as('wood')
    expect((await mine())[0].contact).toEqual(WATER)
    await demo.thankFor(i.id, 'Great match')
    await as('helper')
    ;[i] = await mine()
    expect([i.contact, i.thanks]).toEqual([undefined, [{ who: 'Sam Wood', words: 'Great match' }]])
    expect(JSON.stringify(await demo.allIntroductions(''))).not.toContain('8000')
  })

  test('asked from a company page; a no is never shown as a no, and holds for a while', async () => {
    await as('wood')
    const c = (await demo.listCompanies())!.companies.find((x) => x.name === 'Clearwater Legal')!
    expect(demo.startIntroduction({ me: true }, { company: c.id }, 'I need a contract.', {}, key())).rejects.toThrow('at least one')
    await demo.startIntroduction({ me: true }, { company: c.id }, 'I need a contract.', WOOD, key())
    expect(JSON.stringify(await mine())).not.toContain('Gia')
    await as('water')
    const [i] = await mine()
    expect([i.from, i.kind]).toEqual(['Sam Wood', 'asked'])
    await demo.closeIntroduction(i.id)
    expect(introductionWords((await mine())[0]).text).toContain('You said no')
    await as('wood')
    const words = introductionWords((await mine())[0])
    expect([words.tag, /said no/.test(words.text)]).toEqual(['Not this time', false])
    expect(demo.startIntroduction({ me: true }, { company: c.id }, 'I need a contract.', WOOD, key())).rejects.toThrow('not long ago')
    expect(demo.startIntroduction({ card: '3', name: 'Somebody Else' }, { card: '1', name: 'Gail Super' }, 'They should meet.', null, key())).rejects.toThrow('No member')
    expect(demo.allIntroductions('')).rejects.toThrow('permission')
    await as('helper')
    expect((await demo.allIntroductions('sam'))!.list[0].how).toBe('no')
  })

  test('a deal: recorded, said to be wrong, corrected, confirmed, commission, invoiced', async () => {
    const intro = await introduced()
    await as('wood')
    const k = key()
    for (let n = 0; n < 2; n++) await demo.saveDeal(null, intro, deal(), k)
    let home = (await demo.myDeals())!
    expect([home.deals.length, home.pairs[0].other, home.deals[0].amount, dealWords(home.deals[0]).tag]).toEqual([1, 'Gia Water', '12500.50', 'Waiting'])
    await as('water')
    let [d] = (await demo.myDeals())!.deals
    expect([d.state, d.i_sold]).toEqual(['confirm', false])
    await demo.answerDeal(d.id, d.rev, 'wrong', 'It was 11,500')
    await as('wood')
    ;[d] = (await demo.myDeals())!.deals
    expect((await demo.introductionsMe()).deals).toBe(1)
    await demo.saveDeal(d, intro, deal({ amount: '11500' }), key())
    expect(demo.saveDeal(d, intro, deal({ amount: '1' }), key())).rejects.toThrow('changed')
    await as('water')
    ;[d] = (await demo.myDeals())!.deals
    await demo.answerDeal(d.id, d.rev, 'confirm', '')
    ;[d] = (await demo.myDeals())!.deals
    expect([d.state, d.history.map((h) => h.action)]).toEqual(['confirmed', ['recorded', 'wrong', 'corrected', 'confirmed']])
    expect(demo.answerDeal(d.id, d.rev, 'wrong', 'Too late')).rejects.toThrow('ask the club')
    await as('helper')
    expect(demo.allDeals('', '')).rejects.toThrow('permission') // an admin doesn't see amounts at first
    await as('super')
    let s = (await demo.allDeals('', ''))!.deals[0]
    expect([groupOf(s), s.introduced_by]).toEqual(['invoice', 'Hana Helper (Earth Card ID No. 00000005)'])
    expect(demo.manageDeal(s.id, s.rev, { action: 'commission', amount: '11500.01', from: 1, basis: '' })).rejects.toThrow('more than the deal')
    await demo.manageDeal(s.id, s.rev, { action: 'commission', amount: '575', from: 1, basis: '=5% by the agreement' })
    s = (await demo.allDeals('', ''))!.deals[0]
    await demo.manageDeal(s.id, s.rev, { action: 'invoiced', invoice_no: 'AC-1', day })
    const all = (await demo.allDeals('', ''))!
    expect([groupOf(all.deals[0]), all.totals]).toEqual(['invoiced', [{ currency: 'SGD', confirmed: '11500.00', to_invoice: '0.00', invoiced: '575.00' }]])
    const csv = dealsCsv(all.deals, earthCardNo).split('\r\n')
    expect(csv[1]).toContain('"11500.00","SGD","Sam Wood","00000002","Gia Water","00000003","confirmed","575.00","Sam Wood","\'=5% by the agreement","AC-1"')
    expect(csv[0].split(',').length).toBe(csv[1].split('","').length)
    await as('water')
    // The amount as a value, not the digits: an id or a time has "575" in it now and then.
    const mineNow = JSON.stringify(await demo.myDeals())
    expect(mineNow).toContain('"11500.00"')
    expect(mineNow).not.toMatch(/"575(\.\d+)?"|\b575\.00\b|:575[,}]|by the agreement|commission|invoice/i)
    home = (await demo.myDeals())!
    expect(home.can_record).toBe(true)
  })

  test('Introductions off and on: nothing new, those who met stay', async () => {
    const intro = await introduced()
    await as('admin')
    await demo.setFeature('introductions', false, 'Not ready')
    expect(demo.startIntroduction({ card: '2', name: 'Sam Wood' }, { card: '5', name: 'Hana Helper' }, 'They should meet.', null, key())).rejects.toThrow('open to you')
    const wood = await as('wood')
    expect((await mine()).find((i) => i.id === intro)!.contact).toEqual(WATER)
    expect((await demo.myIntroductions())!.can_start).toBe(false)
    expect([opensIntroductions(wood), opensIntroductions(wood, { any: true }), opensDeals(wood)]).toEqual([false, true, true])
    await as('admin')
    await demo.setFeature('introductions', true, 'Ready')
    expect(opensIntroductions(await as('wood'))).toBe(true)
  })

  test('Deal records off and on: no new one, a waiting one can be confirmed', async () => {
    const intro = await introduced()
    await as('wood')
    await demo.saveDeal(null, intro, deal(), key())
    await as('admin')
    await demo.setFeature('deal_records', false, 'Not ready')
    const water = await as('water')
    expect(demo.saveDeal(null, intro, deal({ what: 'Another' }), key())).rejects.toThrow('open to you')
    const [d] = (await demo.myDeals())!.deals
    await demo.answerDeal(d.id, d.rev, 'confirm', '')
    expect([opensDeals(water), opensDeals(water, { any: true })]).toEqual([false, true])
    await as('admin')
    await demo.setFeature('deal_records', true, 'Ready')
    await as('water')
    await demo.saveDeal(null, intro, deal({ what: 'Another' }), key())
    expect((await demo.myDeals())!.deals.length).toBe(2)
  })

  test('the menu: one place, with a dot when something waits, also while Member companies is off', async () => {
    let me = await as('wood')
    expect(menu(me)).not.toContain('waiting for your answer')
    expect(menu(me, { introductions: 1, deals: 0, any: true })).toContain('(waiting for your answer)')
    await as('admin')
    await demo.setFeature('companies', false, 'Not ready')
    me = await as('wood')
    expect([menu(me).includes('#introductions'), menu(me).includes('#companies')]).toEqual([true, false])
    await as('admin')
    for (const f of ['introductions', 'deal_records']) await demo.setFeature(f, false, 'Not ready')
    me = await as('wood')
    expect([menu(me).includes('#introductions'), menu(me).includes('#deals'), menu(me, { introductions: 0, deals: 0, any: true }).includes('#introductions')]).toEqual([false, false, true])
  })
})

test('an introduction that is over never says who said no', () => {
  const i: Introduction = { id: '1', kind: 'member', why: 'x', created_at: '', answer_by: '', mine: false, state: 'over', over: 'not_ahead', other: 'Ben' }
  expect(introductionWords(i).text).not.toContain('no')
})

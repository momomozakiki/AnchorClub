import { beforeEach, describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import { CLOSE_DAYS, inTheWay, typedCard } from '../src/domain/closeAccount'
import { DeleteAccountPage } from '../src/ui/closeAccount'

const sql = readFileSync(new URL('../supabase/migrations/032_close_account.sql', import.meta.url), 'utf8')
const member = () => demo.login('member@demo.test', 'member1234').catch(() => demo.login('wood@demo.test', 'member1234'))

describe('asking for an account to be deleted', () => {
  beforeEach(() => resetDemoData())

  test('the days are those of the database', () => {
    const days = [...sql.matchAll(/interval '(\d+) days'/g)].map((m) => Number(m[1]))
    expect(new Set(days)).toEqual(new Set([CLOSE_DAYS]))
  })
  test('what is in the way, the most important first', () => {
    const c = { staff: true, code: true, points: 5000, ready: false, from: '2027-01-02' }, day = (d: string) => d
    expect(inTheWay(c, day)).toContain('staff')
    expect(inTheWay({ ...c, staff: false }, day)).toContain('Send code')
    expect(inTheWay({ ...c, staff: false, code: false }, day)).toContain('5,000 points')
    expect(inTheWay({ ...c, staff: false, code: false, points: 0 }, day)).toContain('2027-01-02')
    expect(inTheWay({ ...c, staff: false, code: false, points: 0, ready: true }, day)).toBeNull()
  })
  test('the card number as staff type it', () => {
    expect(['00000012', ' 12 ', '', 'x', '123456789', '1e3', '-1'].map(typedCard)).toEqual([12, 12, null, null, null, null, null])
  })
  test('ask, take back, and staff wait 7 days', async () => {
    await member()
    expect((await demo.myClosing())!.asked).toBeNull()
    await demo.askClosing(' Moving away ')
    const mine = await demo.myClosing()
    expect(Date.parse(mine!.from!) - Date.parse(mine!.asked!)).toBe(CLOSE_DAYS * 86_400_000)
    await expect(demo.closings()).rejects.toThrow('permission')
    await demo.login('admin@demo.test', 'admin1234')
    const [c] = (await demo.closings())!.asked
    expect([c.note, c.ready]).toEqual(['Moving away', false])
    await expect(demo.closeAccount(c.id, c.card)).rejects.toThrow()
    await expect(demo.closeAccount(c.id, c.card + 1)).rejects.toThrow('Earth Card')
    await expect(demo.askClosing('')).rejects.toThrow('staff')
    await member()
    await demo.stopClosing()
    expect((await demo.myClosing())!.asked).toBeNull()
  })
  test('the page opens without a login, and says how to ask', () => {
    const page = renderToStaticMarkup(createElement(DeleteAccountPage, { me: null, waNumber: '6580000000' }))
    for (const words of ['Delete your AnchorClub account', 'What goes', 'What stays', 'wa.me/6580000000', '#login']) expect(page).toContain(words)
  })
})

// Run: bun test tests/   (rewards and offers; supabase/tests/test_rewards.py checks the same on the real database)
import { beforeEach, describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import { DEMO_REASONS } from '../src/data/demoRewards'
import type { Profile } from '../src/data/types'
import { opensRewards } from '../src/domain/features'
import { Refusal, RequestKey, RequestKeys } from '../src/domain/requestKey'
import { dayText, emptyReward, pinProblem, rewardProblems, showCode, whyNotSwap, type CounterClaim, type Reward } from '../src/domain/rewards'
import { BottomNav } from '../src/ui/nav'

const as = async (who: 'admin' | 'super' | 'helper' | 'wood' | 'water') => demo.login(`${who}@demo.test`, who === 'wood' || who === 'water' ? 'member1234' : 'admin1234')
const PIN = '135790'
const key = () => crypto.randomUUID()
const reward = async (title: string) => (await demo.rewardsHome())!.rewards.find((r) => r.title === title)!
const swap = async (title: string, k = key()) => { const r = await reward(title); return demo.swapReward(r.id, r.rev, PIN, k) }
const UMBRELLA = 'Club umbrella', COFFEE = 'One free coffee', RENO = '10% off a small renovation'
const menu = (me: Profile, open = 0) => [...renderToStaticMarkup(createElement(BottomNav, { me, path: '/', mine: { open, counter: null } })).matchAll(/href="([^"]*)"/g)].map((m) => m[1])

describe('one-time keys', () => {
  test('a new key after a clear answer, the same one after a lost answer', () => {
    const k = new RequestKey()
    const first = k.value
    k.after('network'); expect(k.value).toBe(first)
    k.after('server'); expect(k.value).toBe(first)
    k.after('not_admin'); expect(k.value).toBe(first) // may come before the key was looked at
    k.after(null); expect(k.value).not.toBe(first)
    const next = k.value
    k.after('not_enough'); expect(k.value).not.toBe(next)
  })
  test('other details are another try', async () => {
    const keys = new RequestKeys()
    const used: string[] = []
    const lost = async (k: string) => { used.push(k); throw new Refusal('network', 'lost') }
    await keys.run(['a', 1], lost).catch(() => {})
    await keys.run(['a', 1], lost).catch(() => {})
    await keys.run(['a', 2], lost).catch(() => {})
    expect(used[1]).toBe(used[0])
    expect(used[2]).not.toBe(used[0])
  })
})

describe('words and forms', () => {
  const r: Reward = { id: 'x', rev: 1, title: 'T', about: null, how_to_use: null, points: 300, partner: null, partner_about: null, company_id: null, left: 2, per_member: 1, mine_left: 1, last_day: null, use_by: '2027-01-25' }
  test('why not', () => {
    expect(whyNotSwap(r, 300)).toBeNull()
    expect(whyNotSwap(r, 299)).toBe('You need 1 more points')
    expect(whyNotSwap({ ...r, left: 0 }, 300)).toBe('None left')
    expect(whyNotSwap({ ...r, mine_left: 0 }, 300)).toBe('You’ve had this one')
  })
  test('days and codes', () => { expect(dayText('2027-01-05')).toBe('5 Jan 2027'); expect(showCode('ABCDEFGH')).toBe('ABCD-EFGH') })
  test('the reward form', () => {
    expect(rewardProblems({ ...emptyReward(), title: 'Cap', points: '50' }, '2026-12-26')).toEqual({})
    expect(Object.keys(rewardProblems({ ...emptyReward(), title: 'C', points: '0', stock: '-1', per_member: '0', valid_days: '', last_day: '2026-12-25' }, '2026-12-26'))).toEqual(['title', 'points', 'stock', 'per_member', 'valid_days', 'last_day'])
  })
  test('the PIN rules of the database', () => {
    expect([pinProblem('135790'), pinProblem('12345')]).toEqual([null, 'The PIN must be 6 digits.'])
    for (const p of ['111111', '123456', '654321']) expect(pinProblem(p)).toContain('harder')
  })
  test('the reasons are those of the database step', () => {
    const sql = readFileSync(new URL('../supabase/migrations/019_club_rewards.sql', import.meta.url), 'utf8')
    for (const l of DEMO_REASONS) expect(sql).toContain(`'${l}'`)
  })
})

describe('swapping points (demo data)', () => {
  beforeEach(() => resetDemoData())

  test('once and not twice, and the points come off once', async () => {
    await as('wood')
    const k = key()
    const a = await swap(UMBRELLA, k)
    expect(a.balance).toBe(1700)
    expect((await swap(UMBRELLA, k)).claim.id).toBe(a.claim.id) // the same try again
    expect(await demo.myPointsBalance()).toBe(1700)
    expect(swap(UMBRELLA)).rejects.toThrow('already')
    expect((await reward(UMBRELLA)).left).toBe(19)
  })
  test('refused: too few points, an old price, a bad PIN', async () => {
    await as('wood')
    const r = await reward(UMBRELLA)
    expect(demo.swapReward(r.id, r.rev + 1, PIN, key())).rejects.toThrow('changed')
    expect(demo.swapReward(r.id, r.rev, '1', key())).rejects.toThrow('PIN')
    await swap(RENO) // 1500 of 2500
    await swap(UMBRELLA) // 800
    expect(swap(COFFEE)).rejects.toThrow('You need 300 points and have 200.')
  })
  test('a member cancels a club reward, not a partner offer; staff do that with a reason', async () => {
    await as('wood')
    const u = (await swap(UMBRELLA)).claim, c = (await swap(COFFEE)).claim
    await demo.cancelReward(u.id, null)
    expect(await demo.myPointsBalance()).toBe(2200)
    expect(demo.cancelReward(u.id, null)).rejects.toThrow('cancelled')
    expect(demo.cancelReward(c.id, null)).rejects.toThrow('ask the club')
    await as('helper')
    expect(demo.cancelReward(c.id, '')).rejects.toThrow('Say why')
    await demo.cancelReward(c.id, 'Shop closed')
    await as('wood')
    expect(await demo.myPointsBalance()).toBe(2500)
    expect((await demo.rewardsHome())!.mine.find((x) => x.id === c.id)!.note).toBe('Shop closed')
  })
  test('at the counter: staff see who, confirm once', async () => {
    await as('wood')
    const u = (await swap(UMBRELLA)).claim
    await as('helper')
    expect((await demo.lookAtCode(showCode(u.code).toLowerCase())).who).toContain('Sam Wood')
    expect((await demo.confirmCode(`ACRW1.${u.code}`)).state).toBe('used')
    expect(demo.confirmCode(u.code)).rejects.toThrow('Already used')
    expect(((await demo.recentClaims('sam')) as CounterClaim[]).length).toBe(1)
  })
  test('a partner owner confirms only their own offers, without the name, and never their own swap', async () => {
    await as('water')
    const u = (await swap(UMBRELLA)).claim, r = (await swap(RENO)).claim
    expect(demo.lookAtCode(r.code)).rejects.toThrow('permission')
    await as('wood') // owns Woodgrain Interiors
    expect((await demo.rewardsMe()).counter).toBe('partner')
    expect(demo.lookAtCode(u.code)).rejects.toThrow('isn’t for one of your offers')
    const seen = await demo.lookAtCode(r.code)
    expect([seen.who, seen.why_not]).toEqual([null, null])
    const own = (await swap(RENO)).claim
    expect(demo.confirmCode(own.code)).rejects.toThrow('yours')
    await demo.confirmCode(r.code)
    expect(Object.keys((await demo.recentClaims(''))[0])).toEqual(['id', 'title', 'points', 'state', 'used_at'])
  })
  test('Use now is only for partner offers', async () => {
    await as('water')
    const u = (await swap(UMBRELLA)).claim, c = (await swap(COFFEE)).claim
    expect(demo.useRewardNow(u.id)).rejects.toThrow('staff')
    expect((await demo.useRewardNow(c.id)).state).toBe('used')
    expect(demo.useRewardNow(c.id)).rejects.toThrow('Already used')
  })
  test('a changed offer leaves what somebody has as it was', async () => {
    await as('water')
    const c = (await swap(COFFEE)).claim
    await as('admin')
    const r = (await demo.rewardsDesk())!.rewards.find((x) => x.title === COFFEE)!
    await demo.saveReward(r.id, r.rev, { ...emptyReward(), title: 'Half a coffee', points: '900' })
    expect(demo.saveReward(r.id, r.rev, { ...emptyReward(), title: 'Later', points: '1' })).rejects.toThrow('Somebody else')
    await as('water')
    const mine = (await demo.rewardsHome())!.mine.find((x) => x.id === c.id)!
    expect([mine.title, mine.points]).toEqual([COFFEE, 300])
  })
})

describe('the two switches, in both positions (demo data)', () => {
  beforeEach(() => resetDemoData())
  const set = async (club: boolean, partners: boolean) => { await as('admin'); await demo.setFeature('club_rewards', club, 'Testing'); await demo.setFeature('partner_offers', partners, 'Testing') }

  test('each hides only its own part, and a swap is refused', async () => {
    await as('wood')
    const u = await reward(UMBRELLA)
    await set(false, true)
    await as('wood')
    expect((await demo.rewardsHome())!.rewards.map((r) => r.title)).toEqual([COFFEE, RENO])
    expect(demo.swapReward(u.id, u.rev, PIN, key())).rejects.toThrow('open')
    await set(true, false)
    await as('wood')
    expect((await demo.rewardsHome())!.rewards.map((r) => r.title)).toEqual([UMBRELLA])
  })
  test('both off: gone from the menu, but not for somebody who still has one', async () => {
    let me = await as('wood')
    expect(menu(me)).toContain('#rewards')
    const c = (await swap(COFFEE)).claim
    await set(false, false)
    me = await as('wood')
    expect(opensRewards(me)).toBe(false)
    expect(menu(me)).toEqual(['#', '#news', '#companies', '#account'])
    expect(menu(me, (await demo.rewardsMe()).open)).toEqual(['#', '#news', '#companies', '#rewards'])
    expect((await demo.useRewardNow(c.id)).state).toBe('used')
    await set(true, true)
    expect(menu(await as('wood'))).toContain('#rewards')
  })
})

describe('reasons for giving points (demo data)', () => {
  beforeEach(() => resetDemoData())
  test('giving needs one from the list, taking back needs words', async () => {
    const me = await as('helper')
    const id = (await demo.listClients()).find((c) => c.email === 'wood@demo.test')!.id
    expect(demo.topUpPoints(id, 10, 'Because I like Sam', PIN, key())).rejects.toThrow('from the list')
    expect((await demo.topUpPoints(id, 10, DEMO_REASONS[0], PIN, key())).balance).toBe(2510)
    expect((await demo.topUpPoints(id, -10, 'Typed twice', PIN, key())).balance).toBe(2500)
    expect(demo.topUpPoints(me.id, 10, DEMO_REASONS[0], PIN, key())).rejects.toThrow('your own')
  })
  test('staff change the list; one always stays on', async () => {
    await as('wood')
    expect(demo.pointReasons()).rejects.toThrow('permission')
    await as('helper')
    await demo.savePointReason(null, 'Helped at the gala', 50, true)
    const all = (await demo.pointReasons())!
    expect(all.at(-1)).toEqual({ id: 5, label: 'Helped at the gala', usual_points: 50, on: true })
    for (const r of all.slice(0, 4)) await demo.savePointReason(r.id, r.label, null, false)
    expect(demo.savePointReason(5, 'Helped at the gala', 50, false)).rejects.toThrow('at least one')
    expect(demo.savePointReason(null, 'helped at the GALA', null, true)).rejects.toThrow('already')
  })
})

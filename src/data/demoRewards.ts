import type { PermissionKey } from '../domain/permissions'
import { Refusal } from '../domain/requestKey'
import { pinProblem, rewardProblems, REWARD_LIMITS, type Claim, type CounterClaim, type ManagedReward, type Partner, type PointReason, type RewardsBackend } from '../domain/rewards'
import type { DemoCompany } from './demoCompanies'

// Demo mode for rewards and partner offers: the rules of database step 019, over the browser's own storage.

type DemoReward = Omit<ManagedReward, 'used' | 'open'>
interface DemoPartner { id: string; name: string; about: string | null; company_id: string | null; member_company: boolean; is_active: boolean }
interface DemoClaim {
  id: string; code: string; rewardId: string; memberId: string; partnerId: string | null
  words: Pick<Claim, 'title' | 'about' | 'how_to_use' | 'partner' | 'partner_about'>
  points: number; state: 'open' | 'used' | 'cancelled'; swapped_at: string; use_by: string
  used_at: string | null; used_by: string | null; cancelled_at: string | null; cancelled_by: string | null; note: string | null
  /** The one-time key of the swap: the same key again gives the same answer. */
  key: string
}
/** Optional in the demo's storage: older demo data may not have it. */
export interface DemoRewards { reasons: PointReason[]; partners: DemoPartner[]; rewards: DemoReward[]; claims: DemoClaim[] }
interface Store { rewardsDesk?: DemoRewards; companies?: DemoCompany[]; pointBalances?: Record<string, number> }

type User = { id: string; email: string; name: string; memberNo: number | null; isSuperAdmin: boolean }
/** What this file needs from the rest of the demo. */
interface Desk<Db extends Store> {
  load(): Promise<Db>
  save(db: Db): void
  me(db: Db): Promise<User>
  need(db: Db, key: PermissionKey): Promise<User>
  holds(db: Db, user: User, key: PermissionKey): boolean
  /** Null when the account is gone. */
  owner(db: Db, id: string): (User & { approved: boolean }) | null
  passwordFits(db: Db, id: string, password: string): Promise<boolean>
}

/** A day in Singapore, some days from now. */
const day = (plus = 0) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(Date.now() + plus * 86_400_000)
const line = (t: string) => t.trim().replace(/\s+/g, ' ')
const LETTERS = '23456789ABCDEFGHJKMNPQRSTUVWXYZ'
const newCode = () => [...crypto.getRandomValues(new Uint8Array(8))].map((b) => LETTERS[b % 31]).join('')
const readCode = (t: string) => t.toUpperCase().replace(/^\s*ACRW1\./, '').replace(/[\s-]/g, '')

export const DEMO_REASONS = ['Helped the club', 'Came to a club event', 'Used a club service', 'Bought from a partner or member company']

export function demoRewardsData(company: DemoCompany | undefined): DemoRewards {
  const reward = (r: Partial<DemoReward> & Pick<DemoReward, 'title' | 'points'>): DemoReward => ({
    id: crypto.randomUUID(), rev: 1, partner_id: null, about: null, how_to_use: null, stock: null, per_member: 1, valid_days: 30, last_day: null, is_active: true, ...r })
  const partner: DemoPartner = { id: crypto.randomUUID(), name: 'Harbour Coffee', about: '12 Example Road, open every day 8 am to 6 pm', company_id: null, member_company: false, is_active: true }
  const member: DemoPartner | null = company?.live ? { id: crypto.randomUUID(), name: company.live.name, about: null, company_id: company.id, member_company: true, is_active: true } : null
  return {
    reasons: DEMO_REASONS.map((label, i) => ({ id: i + 1, label, usual_points: null, on: true })),
    partners: [partner, ...(member ? [member] : [])],
    rewards: [
      reward({ title: 'Club umbrella', points: 800, about: 'Blue, with the club name on it.', how_to_use: 'Collect it at the club office.', stock: 20 }),
      reward({ title: 'One free coffee', points: 300, partner_id: partner.id, how_to_use: 'Show the code before you pay.', per_member: null }),
      ...(member ? [reward({ title: '10% off a small renovation', points: 1500, partner_id: member.id, about: 'For jobs up to $5,000.', how_to_use: 'Show the code when you ask for a quote.' })] : []),
    ],
    claims: [],
  }
}

export function demoRewards<Db extends Store>(desk: Desk<Db>): RewardsBackend {
  const data = (db: Db) => (db.rewardsDesk ??= demoRewardsData(db.companies?.find((c) => c.live && !c.hidden)))
  const companyOf = (db: Db, p: DemoPartner) => db.companies?.find((c) => c.id === p.company_id)
  const nameOf = (db: Db, p: DemoPartner) => companyOf(db, p)?.live?.name ?? p.name
  /** A member company is a partner only while members can see that company. */
  function onView(db: Db, p: DemoPartner) {
    const c = companyOf(db, p)
    return p.is_active && (!p.member_company || !!(c?.live && !c.hidden && desk.owner(db, c.ownerId)?.approved))
  }
  const ran = (c: DemoClaim) => c.state === 'open' && c.use_by < day()
  const held = (db: Db, rewardId: string, who?: string) => data(db).claims.filter((c) => c.rewardId === rewardId && (!who || c.memberId === who) && (c.state === 'used' || (c.state === 'open' && !ran(c))))
  const view = (c: DemoClaim): Claim => ({
    ...c.words, id: c.id, code: c.code, points: c.points, swapped_at: c.swapped_at, use_by: c.use_by, used_at: c.used_at, cancelled_at: c.cancelled_at, note: c.note,
    state: ran(c) ? 'ended' : c.state, own_cancel: c.state === 'open' && !ran(c) && !c.partnerId, use_now: c.state === 'open' && !ran(c) && !!c.partnerId,
  })
  const label = (db: Db, id: string) => { const u = desk.owner(db, id); return u ? `${u.name} (Earth Card ID No. ${String(u.memberNo ?? 0).padStart(8, '0')})` : 'Deleted account' }
  const partnersOf = (db: Db, by: User) => data(db).partners.filter((p) => companyOf(db, p)?.ownerId === by.id).map((p) => p.id)
  const counter = (db: Db, by: User) => (desk.holds(db, by, 'rewards.confirm') ? 'staff' as const : partnersOf(db, by).length ? 'partner' as const : null)
  function whyNot(db: Db, c: DemoClaim): string | null {
    if (c.state === 'used') return 'Already used.'
    if (c.state === 'cancelled') return 'This was cancelled and the points were given back.'
    if (ran(c)) return 'Its last day has passed.'
    if (!desk.owner(db, c.memberId)?.approved) return 'This member can’t use rewards right now. Please ask the club.'
    return null
  }
  const notYourOwn = (c: DemoClaim, by: User) => (c.memberId === by.id && !by.isSuperAdmin ? 'This one is yours, so someone else must confirm it.' : null)
  /** The swap behind a code, for whoever may confirm it. */
  function find(db: Db, by: User, code: string): DemoClaim {
    const who = counter(db, by)
    if (!who) throw new Refusal('not_admin', 'You don’t have permission to confirm rewards.')
    const c = data(db).claims.find((x) => x.code === readCode(code))
    if (!c || (who === 'partner' && !(c.partnerId && partnersOf(db, by).includes(c.partnerId))))
      throw new Refusal('not_found', who === 'staff' ? 'No reward has this code. Check the 8 characters.' : 'This code isn’t for one of your offers.')
    return c
  }
  function markUsed(db: Db, by: User, c: DemoClaim) {
    const why = whyNot(db, c)
    if (why) throw new Refusal('used', why)
    Object.assign(c, { state: 'used', used_at: new Date().toISOString(), used_by: by.email })
    desk.save(db)
    return view(c)
  }

  return {
    async rewardsHome() {
      const db = await desk.load()
      const by = await desk.me(db)
      const club = desk.holds(db, by, 'rewards.use'), partners = desk.holds(db, by, 'partner_offers.use')
      const d = data(db)
      const rewards = d.rewards.filter((r) => r.is_active && (!r.last_day || r.last_day >= day())).flatMap((r) => {
        const p = d.partners.find((x) => x.id === r.partner_id)
        if (p ? !partners || !onView(db, p) : !club) return []
        const { id, rev, title, about, how_to_use, points, per_member, last_day } = r
        return [{ id, rev, title, about, how_to_use, points, per_member, last_day, partner: p ? nameOf(db, p) : null, partner_about: p?.about ?? null, company_id: p?.company_id ?? null,
          left: r.stock === null ? null : Math.max(0, r.stock - held(db, id).length), mine_left: per_member === null ? null : Math.max(0, per_member - held(db, id, by.id).length),
          use_by: [day(r.valid_days), last_day ?? '9999-12-31'].sort()[0] }]
      })
      const mine = d.claims.filter((c) => c.memberId === by.id).map(view)
      mine.sort((a, b) => Number(b.state === 'open') - Number(a.state === 'open') || b.swapped_at.localeCompare(a.swapped_at))
      return { club, partners, counter: counter(db, by), balance: db.pointBalances?.[by.id] ?? 0, pin_set: true, rewards: rewards.sort((a, b) => a.points - b.points || a.title.localeCompare(b.title)), mine }
    },
    async rewardsMe() {
      const db = await desk.load()
      const by = await desk.me(db)
      return { open: data(db).claims.filter((c) => c.memberId === by.id && c.state === 'open' && !ran(c)).length, counter: counter(db, by) }
    },
    async swapReward(id, rev, pin, key) {
      const db = await desk.load()
      const by = await desk.me(db)
      const d = data(db)
      const bal = db.pointBalances ??= {}
      const again = d.claims.find((c) => c.key === key && c.memberId === by.id)
      if (again) return { balance: bal[by.id] ?? 0, claim: view(again) }
      const r = d.rewards.find((x) => x.id === id)
      const p = d.partners.find((x) => x.id === r?.partner_id)
      if (!r || !desk.holds(db, by, r.partner_id ? 'partner_offers.use' : 'rewards.use')) throw new Refusal('not_open', 'This isn’t open right now.')
      if (!r.is_active || (r.last_day && r.last_day < day()) || (p && !onView(db, p))) throw new Refusal('gone', 'This isn’t offered any more.')
      if (r.rev !== rev) throw new Refusal('changed', 'This changed while you were looking. Check it again first.')
      if (r.stock !== null && held(db, id).length >= r.stock) throw new Refusal('none_left', 'There are none left.')
      if (r.per_member !== null && held(db, id, by.id).length >= r.per_member) throw new Refusal('limit', 'You’ve already had the most for each member.')
      if ((bal[by.id] ?? 0) < r.points) throw new Refusal('not_enough', `You need ${r.points} points and have ${bal[by.id] ?? 0}.`)
      if (!/^\d{6}$/.test(pin)) throw new Refusal('wrong_pin', 'Wrong PIN.') // the demo has no PINs: any 6 digits are accepted
      bal[by.id] -= r.points
      const c: DemoClaim = {
        id: crypto.randomUUID(), code: newCode(), rewardId: r.id, memberId: by.id, partnerId: r.partner_id, points: r.points, state: 'open', key,
        words: { title: r.title, about: r.about ?? undefined, how_to_use: r.how_to_use ?? undefined, partner: p && nameOf(db, p), partner_about: p?.about ?? undefined },
        swapped_at: new Date().toISOString(), use_by: [day(r.valid_days), r.last_day ?? '9999-12-31'].sort()[0],
        used_at: null, used_by: null, cancelled_at: null, cancelled_by: null, note: null,
      }
      d.claims.push(c)
      desk.save(db)
      return { balance: bal[by.id], claim: view(c) }
    },
    async useRewardNow(id) {
      const db = await desk.load()
      const by = await desk.me(db)
      const c = data(db).claims.find((x) => x.id === id && x.memberId === by.id)
      if (!c) throw new Refusal('not_found', 'This isn’t there any more.')
      if (!c.partnerId) throw new Refusal('staff_only', 'Club staff confirm this one. Show them the code.')
      return markUsed(db, by, c)
    },
    async cancelReward(id, reason) {
      const db = await desk.load()
      const by = await desk.me(db)
      const staff = desk.holds(db, by, 'rewards.confirm')
      const c = data(db).claims.find((x) => x.id === id && (staff || x.memberId === by.id))
      if (!c) throw new Refusal('not_found', 'This isn’t there any more.')
      if (c.state === 'cancelled') throw new Refusal('cancelled', whyNot(db, c)!)
      const why = line(reason ?? '')
      if (!(c.memberId === by.id && view(c).own_cancel)) {
        if (!staff) throw new Refusal('staff_only', 'Please ask the club to cancel this one.')
        const own = notYourOwn(c, by)
        if (own) throw new Refusal('own_reward', own)
        if (why.length < 3 || why.length > REWARD_LIMITS.cancelReason) throw new Refusal('bad_reason', 'Say why, so the member can read it (3 to 100 characters).')
      }
      Object.assign(c, { state: 'cancelled', cancelled_at: new Date().toISOString(), cancelled_by: by.email, note: why || null })
      const bal = db.pointBalances ??= {}
      bal[c.memberId] = (bal[c.memberId] ?? 0) + c.points
      desk.save(db)
    },
    async lookAtCode(code) {
      const db = await desk.load()
      const by = await desk.me(db)
      const c = find(db, by, code)
      const staff = counter(db, by) === 'staff'
      return { ...view(c), why_not: whyNot(db, c) ?? notYourOwn(c, by), who: staff ? label(db, c.memberId) : null, used_by: staff ? c.used_by : null }
    },
    async confirmCode(code) {
      const db = await desk.load()
      const by = await desk.me(db)
      const c = find(db, by, code)
      const own = notYourOwn(c, by)
      if (own) throw new Refusal('own_reward', own)
      return markUsed(db, by, c)
    },
    async recentClaims(text) {
      const db = await desk.load()
      const by = await desk.me(db)
      const who = counter(db, by)
      if (!who) throw new Refusal('not_admin', 'You don’t have permission to see this.')
      if (who === 'partner') {
        const mine = partnersOf(db, by)
        return data(db).claims.filter((c) => c.state === 'used' && c.partnerId && mine.includes(c.partnerId)).reverse().map((c) => ({ id: c.id, title: c.words.title, points: c.points, state: c.state, used_at: c.used_at }))
      }
      const q = line(text).toLowerCase()
      const all: CounterClaim[] = [...data(db).claims].reverse().map((c) => ({ ...view(c), who: label(db, c.memberId), me: c.memberId === by.id, used_by: c.used_by, cancelled_by: c.cancelled_by }))
      return all.filter((c) => !q || c.code === readCode(q) || c.title.toLowerCase().includes(q) || c.who!.toLowerCase().includes(q))
    },
    async rewardsDesk() {
      const db = await desk.load()
      await desk.need(db, 'rewards.manage')
      const d = data(db)
      return {
        today: day(),
        rewards: d.rewards.map((r) => { const mine = d.claims.filter((c) => c.rewardId === r.id); return { ...r, used: mine.filter((c) => c.state === 'used').length, open: mine.filter((c) => c.state === 'open' && !ran(c)).length } })
          .sort((a, b) => Number(b.is_active) - Number(a.is_active) || a.title.localeCompare(b.title)),
        partners: d.partners.map((p): Partner => ({ ...p, name: nameOf(db, p), on_view: onView(db, p) })),
        companies: (db.companies ?? []).filter((c) => c.live && !c.hidden && desk.owner(db, c.ownerId)?.approved && !d.partners.some((p) => p.company_id === c.id)).map((c) => ({ id: c.id, name: c.live!.name })),
      }
    },
    async saveReward(id, rev, c) {
      const db = await desk.load()
      await desk.need(db, 'rewards.manage')
      const problem = Object.values(rewardProblems(c, day()))[0]
      if (problem) throw new Refusal('not_valid', problem)
      const num = (t: string) => (t.trim() ? Number(t) : null)
      const all = data(db).rewards
      const next = { title: line(c.title), about: c.about.trim() || null, how_to_use: c.how_to_use.trim() || null, points: Number(c.points), stock: num(c.stock), per_member: num(c.per_member), valid_days: Number(c.valid_days), last_day: c.last_day || null, is_active: c.is_active }
      const old = all.find((r) => r.id === id)
      if (id && !old) throw new Refusal('not_found', 'This reward isn’t there any more.')
      if (old && old.rev !== rev) throw new Refusal('changed', 'Somebody else changed this meanwhile. Check the new version first.')
      const partnerId = old ? old.partner_id : c.partner_id || null
      if (next.is_active && all.some((r) => r !== old && r.is_active && r.partner_id === partnerId && r.title.toLowerCase() === next.title.toLowerCase())) throw new Refusal('same_name', 'There is one with this name already.')
      if (old) Object.assign(old, next, { rev: old.rev + 1 })
      else all.push({ id: crypto.randomUUID(), rev: 1, partner_id: partnerId, ...next })
      desk.save(db)
    },
    async savePartner(id, c) {
      const db = await desk.load()
      await desk.need(db, 'rewards.manage')
      const all = data(db).partners
      const old = all.find((p) => p.id === id)
      if (id && !old) throw new Refusal('not_found', 'This partner isn’t there any more.')
      const company = old ? null : db.companies?.find((x) => x.id === c.company_id && x.live)
      const name = old?.member_company ? nameOf(db, old) : company?.live?.name ?? line(c.name)
      if (name.length < 2) throw new Refusal('not_valid', 'Give the partner’s name (2 to 80 characters).')
      if (all.some((p) => p !== old && nameOf(db, p).toLowerCase() === name.toLowerCase())) throw new Refusal('same_name', 'This partner is on the list already.')
      const next = { name, about: c.about.trim() || null, is_active: c.is_active }
      if (old) Object.assign(old, next)
      else all.push({ id: crypto.randomUUID(), company_id: company?.id ?? null, member_company: !!company, ...next })
      desk.save(db)
    },
    async pointReasons() {
      const db = await desk.load()
      const by = await desk.me(db)
      const edits = desk.holds(db, by, 'points.reasons')
      if (!edits && !by.isSuperAdmin && !desk.holds(db, by, 'points.topup')) throw new Refusal('not_admin', 'You don’t have permission to see the reasons.')
      return data(db).reasons.filter((r) => r.on || edits)
    },
    async savePointReason(id, text, usual_points, on) {
      const db = await desk.load()
      await desk.need(db, 'points.reasons')
      const label = line(text)
      const all = data(db).reasons
      if (label.length < 3 || label.length > REWARD_LIMITS.reason) throw new Refusal('not_valid', 'Give the reason in 3 to 60 characters.')
      if (all.some((r) => r.id !== id && r.label.toLowerCase() === label.toLowerCase())) throw new Refusal('same_name', 'This reason is on the list already.')
      if (!on && !all.some((r) => r.id !== id && r.on)) throw new Refusal('last_one', 'Keep at least one reason on, or nobody can give points.')
      const old = all.find((r) => r.id === id)
      if (old) Object.assign(old, { label, usual_points, on })
      else all.push({ id: Math.max(0, ...all.map((r) => r.id)) + 1, label, usual_points, on })
      desk.save(db)
    },
    async setPointsPin(password, pin) {
      const db = await desk.load()
      const by = await desk.me(db)
      const problem = pinProblem(pin)
      if (problem) throw new Refusal('bad_pin', problem)
      if (!await desk.passwordFits(db, by.id, password)) throw new Refusal('bad_password', 'Wrong login password.')
    },
  }
}


import { addAmounts, contactProblem, dealProblems, INTRO_LIMITS, readAmount, whyProblem, type Contact, type Currency, type Deal, type DealContent, type DealStep, type Introduction, type IntroductionsBackend, type StaffDeal, type StaffIntroduction, type Who } from '../domain/introductions'
import type { PermissionKey } from '../domain/permissions'
import { Refusal } from '../domain/requestKey'
import type { DemoCompany } from './demoCompanies'

// Demo mode for introductions and deal records: the rules of database step 020, over the browser's own storage.

interface Side { memberId: string; label: string; companyId: string | null; answer: 'yes' | 'no' | null; answeredAt: string | null; contact: Contact | null; thankedAt: string | null; thanks: string | null }
interface DemoIntroduction {
  id: string; kind: Introduction['kind']; starterId: string; why: string; state: 'open' | 'met' | 'over'; answer_by: string; created_at: string
  met_at: string | null; over_at: string | null; over_how: 'no' | 'withdrawn' | 'ended' | 'stopped' | null; over_by: string | null; note: string | null; key: string; sides: [Side, Side]
}
interface DemoDeal {
  id: string; no: number; introductionId: string; members: [string, string]; names: [string, string]; cards: [number | null, number | null]
  what: string; amount: string; currency: string; day: string; seller: 1 | 2; ok: [boolean, boolean]; state: StaffDeal['state']; settled: boolean; note: string | null; rev: number
  createdBy: string; createdSide: 1 | 2 | null; confirmed_at: string | null; key: string
  commission: string | null; commission_from: 1 | 2 | null; commission_basis: string | null; invoice_no: string | null; invoiced_on: string | null
  /** side null: the club, by email. */
  steps: { at: string; side: 1 | 2 | null; email: string | null; action: string; note: string | null; terms: DealStep['terms'] }[]
}
export interface DemoBusiness { introductions: DemoIntroduction[]; deals: DemoDeal[] }
interface Store { companies?: DemoCompany[]; business?: DemoBusiness }

type User = { id: string; email: string; name: string; memberNo: number | null; isSuperAdmin: boolean }
/** What this file needs from the rest of the demo. */
interface Desk<Db extends Store> {
  load(): Promise<Db>
  save(db: Db): void
  me(db: Db): Promise<User>
  holds(db: Db, user: User, key: PermissionKey): boolean
  /** Null when the account is gone. */
  owner(db: Db, id: string): (User & { approved: boolean }) | null
  byCard(db: Db, no: number): (User & { approved: boolean }) | null
}

/** tests/introductions.test.ts checks this list against the database step. */
export const DEMO_CURRENCIES: Currency[] = ([
  ['SGD', 'Singapore dollar', 2], ['MYR', 'Malaysian ringgit', 2], ['USD', 'US dollar', 2], ['EUR', 'Euro', 2], ['GBP', 'British pound', 2], ['AUD', 'Australian dollar', 2],
  ['BND', 'Brunei dollar', 2], ['CNY', 'Chinese yuan', 2], ['HKD', 'Hong Kong dollar', 2], ['IDR', 'Indonesian rupiah', 2], ['INR', 'Indian rupee', 2], ['JPY', 'Japanese yen', 0],
  ['KRW', 'Korean won', 0], ['PHP', 'Philippine peso', 2], ['THB', 'Thai baht', 2], ['TWD', 'Taiwan dollar', 2], ['VND', 'Vietnamese dong', 0], ['AED', 'UAE dirham', 2],
] as const).map(([code, label, decimals]) => ({ code, label, decimals }))

const DAY = 86_400_000
const sgDay = (at: string | number) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Singapore' }).format(new Date(at))
const today = () => sgDay(Date.now())
const now = () => new Date().toISOString()
const line = (t?: string) => (t ?? '').trim().replace(/\s+/g, ' ')
const refuse = (code: string, text: string): never => { throw new Refusal(code, text) }
const FORMER = 'A former member', GONE = 'Deleted account'

export function demoIntroductions<Db extends Store>(desk: Desk<Db>): IntroductionsBackend {
  const data = (db: Db) => (db.business ??= { introductions: [], deals: [] })
  const alive = (db: Db, s: Side) => desk.owner(db, s.memberId) !== null
  const now_ = (db: Db, i: DemoIntroduction) => (i.state === 'open' && (i.answer_by < today() || !i.sides.every((s) => alive(db, s))) ? 'over' : i.state)
  const label = (db: Db, id: string | null) => { const u = id ? desk.owner(db, id) : null; return u ? `${u.name} (Earth Card ID No. ${String(u.memberNo ?? 0).padStart(8, '0')})` : GONE }
  const sideOf = (i: DemoIntroduction, id: string) => i.sides.findIndex((s) => s.memberId === id)
  const both = (i: DemoIntroduction, a: string, b: string) => sideOf(i, a) >= 0 && sideOf(i, b) >= 0

  /** The member meant, and what the others may see of them. Mirrors public._in_who(). */
  function who(db: Db, by: User, w: Who): { id: string; label: string; companyId: string | null } {
    if ('company' in w) {
      const c = desk.holds(db, by, 'companies.use') ? db.companies?.find((x) => x.id === w.company && x.live && !x.hidden && desk.owner(db, x.ownerId)?.approved) : undefined
      return c ? { id: c.ownerId, label: c.live!.name, companyId: c.id } : refuse('not_found', 'This company isn’t listed any more.')
    }
    const typed = line(w.name).toLowerCase().split(' ').filter(Boolean), card = w.card.replace(/\s/g, '')
    if (!/^\d{1,12}$/.test(card) || !typed.length) return refuse('not_found', 'Choose a company, or type the Card ID and the name of the member.')
    const u = desk.byCard(db, Number(card))
    const names = u?.approved ? u.name.split(/\s+/) : []
    if (!typed.every((x) => names.some((n) => n.toLowerCase() === x)) || typed.length < Math.min(2, names.length) || !u?.approved)
      return refuse('not_found', 'No member has this Card ID and name. Type both as on their Earth Card, with at least two of their names.')
    return { id: u.id, label: names.filter((n) => typed.includes(n.toLowerCase())).join(' '), companyId: null }
  }
  const tidy = (c: Contact | null): Contact => {
    const problem = contactProblem(c ?? {})
    if (problem) refuse('not_valid', problem)
    const phone = (p?: string) => (line(p) ? `+${line(p).replace(/[^0-9]+/g, ' ').trim()}` : undefined)
    return JSON.parse(JSON.stringify({ phone: phone(c!.phone), whatsapp: phone(c!.whatsapp), email: line(c!.email) || undefined }))
  }
  function find(db: Db, by: User, id: string) {
    const i = data(db).introductions.find((x) => x.id === id)
    if (!i || (sideOf(i, by.id) < 0 && i.starterId !== by.id && !desk.holds(db, by, 'introductions.manage'))) return refuse('not_found', 'This introduction isn’t there any more.')
    return i
  }
  const off = (what: string) => refuse('not_allowed', `${what} aren’t open to you right now.`)

  // Deals
  const partOf = (d: DemoDeal, id: string): 1 | 2 | null => (d.members[0] === id ? 1 : d.members[1] === id ? 2 : null)
  const terms = (d: DemoDeal) => ({ what: d.what, amount: d.amount, currency: d.currency, day: d.day, seller: d.seller })
  const step = (d: DemoDeal, by: User, side: 1 | 2 | null, action: string, t: DealStep['terms'] = null, note: string | null = null) => { d.steps.push({ at: now(), side, email: side ? null : by.email, action, note, terms: t }) }
  function dealFor(db: Db, id: string, rev: number) {
    const d = data(db).deals.find((x) => x.id === id) ?? refuse('not_found', 'This deal isn’t there any more.')
    if (d.rev !== rev) refuse('changed', 'This deal changed while you were looking. Check the new version first.')
    return d
  }
  function view(d: DemoDeal, side: 1 | 2): Deal {
    const mine = d.ok[side - 1], who_ = (s: 1 | 2 | null) => (s === null ? 'club' as const : s === side ? 'me' as const : 'other' as const)
    const { seller, ...t } = terms(d)
    return { ...t, id: d.id, no: d.no, rev: d.rev, introduction_id: d.introductionId, other: d.names[2 - side], i_sold: seller === side, by: who_(d.createdSide),
      state: d.state === 'waiting' && !mine ? 'confirm' : d.state, said_wrong: d.state === 'wrong' && !mine, settled: d.settled, note: d.note, locked: d.state === 'confirmed' || d.state === 'cancelled',
      can_cancel: (d.state === 'waiting' || d.state === 'wrong') && d.createdSide === side,
      history: d.steps.filter((s) => !['commission', 'invoiced', 'not_invoiced'].includes(s.action)).map((s) => ({ at: s.at, by: who_(s.side), action: s.action, note: s.note,
        terms: s.terms && { what: s.terms.what, amount: s.terms.amount, currency: s.terms.currency, day: s.terms.day, i_sold: s.terms.seller === side } })) }
  }

  return {
    async introductionsMe() {
      const db = await desk.load(), by = await desk.me(db), { introductions, deals } = data(db)
      const asked = introductions.filter((i) => now_(db, i) === 'open' && i.sides.some((s) => s.memberId === by.id && !s.answer))
      const own = deals.filter((d) => partOf(d, by.id)), okOf = (d: DemoDeal) => d.ok[partOf(d, by.id)! - 1]
      return { introductions: desk.holds(db, by, 'introductions.use') ? asked.length : 0, deals: own.filter((d) => (d.state === 'waiting' && !okOf(d)) || (d.state === 'wrong' && okOf(d))).length,
        any: own.length > 0 || introductions.some((i) => i.starterId === by.id || sideOf(i, by.id) >= 0) }
    },
    async myIntroductions() {
      const db = await desk.load(), by = await desk.me(db)
      const list = data(db).introductions.flatMap((i): Introduction[] => {
        const state = now_(db, i), n = sideOf(i, by.id), mine = i.starterId === by.id
        if (n < 0 && !mine) return []
        const me = i.sides[n]
        if (state === 'over' && me && !me.answer && !mine) return []
        const base = { id: i.id, kind: i.kind, why: i.why, created_at: i.created_at, answer_by: i.answer_by, met_at: i.met_at ?? undefined, mine, from: mine ? undefined : desk.owner(db, i.starterId)?.name ?? FORMER,
          state: state === 'open' ? (me && !me.answer ? 'answer' as const : 'waiting' as const) : state, note: i.note ?? undefined,
          over: state !== 'over' ? undefined : i.over_how === 'stopped' || i.over_how === 'ended' ? i.over_how : i.over_how && i.over_by === by.id ? 'by_me' as const : 'not_ahead' as const }
        if (!me) return [{ ...base, two: i.sides.filter((s) => alive(db, s)).map((s) => s.label), thanks: i.sides.filter((s) => s.thankedAt && alive(db, s)).map((s) => ({ who: s.label, words: s.thanks ?? undefined })) }]
        const other = i.sides[1 - n], o = desk.owner(db, other.memberId)
        return [{ ...base, other: o ? other.label : FORMER, company_id: other.companyId ?? undefined, name: i.met_at ? o?.name : undefined, contact: state === 'met' && o?.approved ? other.contact ?? undefined : undefined,
          away: state === 'met' && !o?.approved ? true : undefined, my_contact: state !== 'over' ? me.contact ?? undefined : undefined, can_thank: !!i.met_at && i.kind !== 'asked' && !!desk.owner(db, i.starterId) && !me.thankedAt,
          thanked: !!me.thankedAt, can_deal: !!i.met_at && !!o && desk.holds(db, by, 'deals.use') }]
      })
      const rank = { answer: 0, waiting: 1, met: 2, over: 3 }
      list.sort((a, b) => rank[a.state] - rank[b.state] || b.created_at.localeCompare(a.created_at))
      return { can_start: desk.holds(db, by, 'introductions.use'), can_deal: desk.holds(db, by, 'deals.use'), list }
    },
    async startIntroduction(one, two, why, contact, key) {
      const db = await desk.load(), by = await desk.me(db), all = data(db).introductions
      if (!desk.holds(db, by, 'introductions.use')) off('Introductions')
      if (all.some((i) => i.starterId === by.id && i.key === key)) return
      const staff = desk.holds(db, by, 'introductions.manage'), asks = 'me' in one
      const problem = whyProblem(why) ?? (why.trim().length > INTRO_LIMITS.why ? 'Say in a few words why they should meet (5 to 500 characters).' : null)
      if (problem) refuse('not_valid', problem)
      const shared = asks ? tidy(contact) : null
      const a = asks ? { id: by.id, label: by.name, companyId: null } : who(db, by, one), b = who(db, by, two)
      if (asks && b.id === by.id) refuse('self', 'That’s you. Choose somebody else.')
      if (!asks && (a.id === by.id || b.id === by.id)) refuse('self', 'One of these is you. Choose “Me and another member” instead.')
      if (a.id === b.id) refuse('not_possible', staff ? 'Both are the same member.' : 'These two can’t be introduced. Please choose somebody else, or ask the club.')
      if (!staff && all.filter((i) => i.starterId === by.id && now_(db, i) === 'open').length >= 10) refuse('too_many', 'You have many introductions waiting. Please wait until some are answered.')
      const before = all.filter((i) => both(i, a.id, b.id))
      if (before.some((i) => now_(db, i) !== 'over')) refuse('already', staff ? 'These two are introduced already, or have been asked and haven’t answered yet.' : asks ? 'You may have an introduction with this member already. Look under My introductions.' : 'These two can’t be introduced right now. They may know each other already.')
      const recent = (i: DemoIntroduction) => Date.parse(i.over_at ?? i.answer_by) > Date.now() - 90 * DAY
      const others = (i: DemoIntroduction, answer: 'no' | null) => i.sides.some((s) => s.answer === answer && s.memberId !== by.id)
      if (!staff && before.some((i) => recent(i) && (i.over_how === 'stopped' || (i.over_how === 'no' && others(i, 'no')) || (i.state === 'open' && others(i, null)))))
        refuse('not_again', asks ? 'You asked not long ago. You can ask again about three months after that, or ask the club.' : 'These two can’t be introduced right now. Please ask the club.')
      const side = (x: typeof a, yes: boolean): Side => ({ memberId: x.id, label: x.label, companyId: x.companyId, answer: yes ? 'yes' : null, answeredAt: yes ? now() : null, contact: yes ? shared : null, thankedAt: null, thanks: null })
      all.push({ id: crypto.randomUUID(), kind: asks ? 'asked' : staff ? 'club' : 'member', starterId: by.id, why: why.trim(), state: 'open', answer_by: sgDay(Date.now() + 30 * DAY), created_at: now(), met_at: null, over_at: null, over_how: null, over_by: null, note: null, key,
        sides: [side(a, asks), side(b, false)] })
      desk.save(db)
    },
    async acceptIntroduction(id, contact) {
      const db = await desk.load(), by = await desk.me(db)
      if (!desk.holds(db, by, 'introductions.use')) off('Introductions')
      const i = find(db, by, id), me = i.sides[sideOf(i, by.id)]
      if (!me) return refuse('not_found', 'This introduction isn’t there any more.')
      if (now_(db, i) === 'over') refuse('over', 'This introduction is over, so it can’t be answered any more.')
      Object.assign(me, { contact: tidy(contact), answeredAt: me.answer ? me.answeredAt : now(), answer: 'yes' })
      if (i.state === 'open' && i.sides.every((s) => s.answer === 'yes')) Object.assign(i, { state: 'met', met_at: now() })
      desk.save(db)
      return i.state as 'open' | 'met'
    },
    async closeIntroduction(id, reason) {
      const db = await desk.load(), by = await desk.me(db), i = find(db, by, id), n = sideOf(i, by.id), why = line(reason)
      if (now_(db, i) === 'over') refuse('over', 'This introduction is over already.')
      const how = i.state === 'open' && i.starterId === by.id ? 'withdrawn' : n >= 0 ? (i.state === 'open' ? 'no' : 'ended') : 'stopped'
      if (how === 'stopped' && !desk.holds(db, by, 'introductions.manage')) refuse('met', 'Both have said yes, so it is theirs now.')
      if (how === 'stopped' && (why.length < 3 || why.length > INTRO_LIMITS.reason)) refuse('bad_reason', 'Say why. Both members can read it (3 to 200 characters).')
      if (how === 'no') Object.assign(i.sides[n], { answer: 'no', answeredAt: now() })
      for (const s of i.sides) s.contact = null
      Object.assign(i, { state: 'over', over_how: how, over_at: now(), over_by: by.id, note: how === 'stopped' ? why : null })
      desk.save(db)
    },
    async thankFor(id, words) {
      const db = await desk.load(), by = await desk.me(db), i = find(db, by, id), me = i.sides[sideOf(i, by.id)]
      if (!me || !i.met_at || i.kind === 'asked') return refuse('not_found', 'There is nobody to thank for this one.')
      if (!me.thankedAt) Object.assign(me, { thankedAt: now(), thanks: line(words).slice(0, INTRO_LIMITS.thanks) || null })
      desk.save(db)
    },
    async allIntroductions(find_) {
      const db = await desk.load(), by = await desk.me(db)
      if (!desk.holds(db, by, 'introductions.manage')) refuse('not_admin', 'You don’t have permission to see introductions.')
      const part = line(find_).toLowerCase()
      const all = [...data(db).introductions].sort((a, b) => b.created_at.localeCompare(a.created_at)).map((i): StaffIntroduction => {
        const state = now_(db, i)
        return { id: i.id, kind: i.kind, why: i.why, note: i.note, created_at: i.created_at, answer_by: i.answer_by, met_at: i.met_at, over_at: i.over_at, by: label(db, i.starterId), state, how: state === 'over' ? i.over_how ?? 'no_answer' : null, over_by: i.over_how ? label(db, i.over_by) : null,
          sides: i.sides.map((s) => (alive(db, s) ? { who: label(db, s.memberId), label: s.label, answer: s.answer, answered_at: s.answeredAt, thanked: !!s.thankedAt, me: s.memberId === by.id } : { who: GONE })) }
      })
      return { counts: { open: all.filter((i) => i.state === 'open').length, met: all.filter((i) => i.met_at).length, over: all.filter((i) => i.state === 'over' && !i.met_at).length },
        list: all.filter((i) => !part || [i.by, ...i.sides.flatMap((s) => [s.who, s.label])].some((x) => x?.toLowerCase().includes(part))) }
    },

    async myDeals() {
      const db = await desk.load(), by = await desk.me(db), { introductions, deals } = data(db)
      const pairs = introductions.flatMap((i) => { const n = sideOf(i, by.id), o = n >= 0 ? desk.owner(db, i.sides[1 - n].memberId) : null; return i.met_at && o ? [{ introduction_id: i.id, other: o.name, since: sgDay(i.met_at) }] : [] })
      const open = (d: Deal) => Number(!d.locked)
      return { can_record: desk.holds(db, by, 'deals.use'), today: today(), currencies: DEMO_CURRENCIES, pairs, deals: deals.flatMap((d) => { const n = partOf(d, by.id); return n ? [view(d, n)] : [] }).sort((a, b) => open(b) - open(a) || b.day.localeCompare(a.day) || b.no - a.no) }
    },
    async saveDeal(old, introductionId, c: DealContent, key) {
      const db = await desk.load(), by = await desk.me(db), all = data(db).deals, club = c.as === 'club'
      if (club && !desk.holds(db, by, 'deals.manage')) refuse('not_admin', 'You don’t have permission to work with deals.')
      if (!old && !club && !desk.holds(db, by, 'deals.use')) off('Deal records')
      if (!old && all.some((d) => d.createdBy === by.id && d.key === key)) return
      const d = old ? dealFor(db, old.id, old.rev) : null
      const i = data(db).introductions.find((x) => x.id === (d?.introductionId ?? introductionId)) ?? refuse('not_found', 'This introduction isn’t there any more.')
      const n = d ? partOf(d, by.id) : ([null, 1, 2] as const)[sideOf(i, by.id) + 1]
      if (!club && !n) refuse('not_found', 'This introduction isn’t there any more.')
      if (!i.met_at) return refuse('not_met', 'A deal can be recorded after both have said yes to the introduction.')
      if (d?.state === 'cancelled') refuse('cancelled', 'This record was cancelled.')
      if (d?.invoiced_on) refuse('invoiced', club ? 'It is marked as invoiced. Take that back first.' : 'The club has closed this record. Please ask the club to correct it.')
      if (d?.state === 'confirmed' && !club) refuse('confirmed', 'Both of you confirmed this deal. Please ask the club to correct it.')
      if (club && n && !by.isSuperAdmin) refuse('own_deal', 'This deal is yours, so someone else must do this for the club.')
      if (club && d && line(c.reason).length < 3) refuse('bad_reason', 'Say why you correct it. Both members can read it (3 to 200 characters).')
      const problem = Object.values(dealProblems({ ...c, reason: undefined }, DEMO_CURRENCIES, today(), sgDay(i.met_at)))[0]
      if (problem) refuse('not_valid', problem)
      const amount = (readAmount(c.amount, DEMO_CURRENCIES.find((x) => x.code === c.currency)) as { amount: string }).amount
      const side = club ? null : n, seller = c.seller === 'me' ? n! : c.seller === 'other' ? ((3 - n!) as 1 | 2) : (c.seller as 1 | 2)
      const t = { what: line(c.what), amount, currency: c.currency, day: c.day, seller }
      if (all.some((x) => x !== d && x.introductionId === i.id && x.state !== 'cancelled' && x.day === t.day && x.amount === amount && x.currency === t.currency && x.what.toLowerCase() === t.what.toLowerCase())) refuse('same', 'This deal is recorded already. If it is a second one, say so in “What it is for”.')
      const ok: [boolean, boolean] = [side === 1, side === 2]
      if (d) {
        if (JSON.stringify(terms(d)) === JSON.stringify(t)) refuse('nothing', 'Nothing is changed.')
        const had = d.commission !== null
        Object.assign(d, t, { ok, state: 'waiting', settled: false, note: null, confirmed_at: null, rev: d.rev + 1, commission: null, commission_from: null, commission_basis: null })
        step(d, by, side, 'corrected', t, line(c.reason) || null)
        if (had) step(d, by, null, 'commission', null, 'Cleared by the correction')
      } else {
        const [p, q] = i.sides.map((s) => desk.owner(db, s.memberId))
        if (!p || !q) return refuse('gone', 'One of the two has left the club, so a new deal can’t be recorded.')
        const made: DemoDeal = { ...t, id: crypto.randomUUID(), no: Math.max(0, ...all.map((x) => x.no)) + 1, introductionId: i.id, members: [p.id, q.id], names: [p.name, q.name], cards: [p.memberNo, q.memberNo], ok, state: 'waiting', settled: false, note: null, rev: 1,
          createdBy: by.id, createdSide: side, confirmed_at: null, key, commission: null, commission_from: null, commission_basis: null, invoice_no: null, invoiced_on: null, steps: [] }
        step(made, by, side, 'recorded', t)
        all.push(made)
      }
      desk.save(db)
    },
    async answerDeal(id, rev, decision, reason) {
      const db = await desk.load(), by = await desk.me(db), found = data(db).deals.find((x) => x.id === id), n = found && partOf(found, by.id), why = line(reason)
      if (!n) return refuse('not_found', 'This deal isn’t there any more.')
      const d = dealFor(db, id, rev)
      if (d.state === 'cancelled') refuse('cancelled', 'This record was cancelled.')
      if (d.state === 'confirmed') refuse('confirmed', 'This deal is confirmed. Please ask the club to correct it.')
      if (decision === 'confirm') {
        if (d.ok[n - 1]) refuse('nothing', 'You have confirmed it already. The other member hasn’t.')
        d.ok[n - 1] = true
        const done = d.ok[0] && d.ok[1]
        Object.assign(d, { state: done ? 'confirmed' : 'waiting', confirmed_at: done ? now() : null, note: null })
      } else if (decision === 'wrong') {
        if (why.length < 3 || why.length > INTRO_LIMITS.reason) refuse('bad_reason', 'Say what is wrong. The other member and the club can read it (3 to 200 characters).')
        d.ok[n - 1] = false
        Object.assign(d, { state: 'wrong', note: why })
      } else if (d.createdSide === n) Object.assign(d, { state: 'cancelled', note: why || null })
      else refuse('nothing', 'There is nothing to do for this deal now.')
      d.rev++
      step(d, by, n, decision === 'confirm' ? 'confirmed' : decision === 'wrong' ? 'wrong' : 'cancelled', null, why || null)
      desk.save(db)
    },
    async allDeals(from, to) {
      const db = await desk.load(), by = await desk.me(db)
      if (!desk.holds(db, by, 'deals.manage')) refuse('not_admin', 'You don’t have permission to see deals.')
      const { introductions, deals } = data(db)
      const list = deals.filter((d) => (!from || d.day >= from) && (!to || d.day <= to)).sort((a, b) => b.day.localeCompare(a.day) || b.no - a.no)
      const totals = DEMO_CURRENCIES.flatMap(({ code, decimals }) => {
        const own = list.filter((d) => d.currency === code && d.state !== 'cancelled')
        const add = (pick: (d: DemoDeal) => string | null) => addAmounts(own.flatMap((d) => pick(d) ?? []), decimals)
        return own.length ? [{ currency: code, confirmed: add((d) => (d.state === 'confirmed' ? d.amount : null)), to_invoice: add((d) => (d.invoiced_on ? null : d.commission)), invoiced: add((d) => (d.invoiced_on ? d.commission : null)) }] : []
      })
      return { today: today(), currencies: DEMO_CURRENCIES, totals, deals: list.map(({ introductionId, members, createdBy: _b, createdSide: _s, key: _k, steps, ...d }): StaffDeal => {
        const i = introductions.find((x) => x.id === introductionId)!
        return { ...d, introduction_id: introductionId, here: [desk.owner(db, members[0]) !== null, desk.owner(db, members[1]) !== null], own: members.includes(by.id), kind: i.kind, introduced_by: i.kind === 'asked' ? null : label(db, i.starterId), introduced_on: sgDay(i.met_at!),
          history: steps.map(({ side, email, ...s }) => ({ ...s, by: side ? d.names[side - 1] : email ?? 'The club' })) }
      }) }
    },
    async manageDeal(id, rev, act) {
      const db = await desk.load(), by = await desk.me(db)
      if (!desk.holds(db, by, 'deals.manage')) refuse('not_admin', 'You don’t have permission to work with deals.')
      const d = dealFor(db, id, rev), why = 'reason' in act ? line(act.reason) : ''
      if (d.members.includes(by.id) && !by.isSuperAdmin) refuse('own_deal', 'This deal is yours, so someone else must do this for the club.')
      if ('reason' in act && (why.length < 3 || why.length > INTRO_LIMITS.reason)) refuse('bad_reason', 'Say why (3 to 200 characters).')
      const none = { commission: null, commission_from: null, commission_basis: null }
      if (act.action === 'settle' && (d.state === 'waiting' || d.state === 'wrong')) { Object.assign(d, { state: 'confirmed', settled: true, confirmed_at: now(), note: why }); step(d, by, null, 'settled', null, why) }
      else if (act.action === 'cancel' && d.state !== 'cancelled' && !d.invoiced_on) { Object.assign(d, { state: 'cancelled', settled: false, confirmed_at: null, note: why, ...none }); step(d, by, null, 'cancelled', null, why) }
      else if (act.action === 'commission' && d.state === 'confirmed' && !d.invoiced_on) {
        if (!act.amount.trim()) Object.assign(d, none)
        else {
          const cur = DEMO_CURRENCIES.find((x) => x.code === d.currency)!, a = readAmount(act.amount, cur)
          if ('problem' in a) return refuse('not_valid', a.problem)
          const units = (x: string) => BigInt(x.replace('.', ''))
          if (units(a.amount) > units(d.amount)) refuse('not_valid', 'The commission is more than the deal. Check the amount.')
          if (units(a.amount) > 0n && !act.from) refuse('not_valid', 'Say who the club invoices.')
          Object.assign(d, { commission: a.amount, commission_from: units(a.amount) > 0n ? act.from : null, commission_basis: line(act.basis) || null })
        }
        step(d, by, null, 'commission', d.commission === null ? null : { amount: d.commission, currency: d.currency, from: d.commission_from ? d.names[d.commission_from - 1] : undefined }, d.commission_basis)
      } else if (act.action === 'invoiced' && d.commission && !/^[0.]+$/.test(d.commission) && !d.invoiced_on) {
        const day = act.day || today()
        if (day > today() || day < d.day) refuse('not_valid', day > today() ? 'The day can’t be in the future.' : 'The invoice can’t be from before the deal.')
        Object.assign(d, { invoice_no: line(act.invoice_no) || null, invoiced_on: day })
        step(d, by, null, 'invoiced', { invoice_no: d.invoice_no ?? undefined, day })
      } else if (act.action === 'not_invoiced' && d.invoiced_on) { Object.assign(d, { invoice_no: null, invoiced_on: null }); step(d, by, null, 'not_invoiced', null, why) }
      else refuse('nothing', d.invoiced_on ? 'It is marked as invoiced. Take that back first.' : 'There is nothing to do for this deal now.')
      d.rev++
      desk.save(db)
    },
  }
}

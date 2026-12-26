// Pure business rules: no React, no Supabase, no fetch.
// Introductions between members, and deal records (database step 020, docs/introductions-deals.md). The database decides who
// sees what and checks everything again. Amounts are text from end to end, so no cent is lost to a computer's rounding.

/** What a member shares at their own yes. */
export interface Contact { phone?: string; whatsapp?: string; email?: string }
/** A member as somebody else points to them: through their company, or by Card ID and name. */
export type Who = { company: string } | { card: string; name: string }
export type Me = { me: true }

/** answer: this person's yes or no is awaited. waiting: somebody else's is. */
export type IntroductionState = 'answer' | 'waiting' | 'met' | 'over'
export interface Introduction {
  id: string
  /** club: by staff. member: by a member, for two others. asked: by one of the two. */
  kind: 'club' | 'member' | 'asked'
  why: string
  created_at: string
  answer_by: string
  met_at?: string
  /** This person started it. */
  mine: boolean
  /** Who started it, when it wasn't this person. */
  from?: string
  state: IntroductionState
  over?: 'by_me' | 'not_ahead' | 'ended' | 'stopped'
  note?: string
  /** Only for somebody who introduced two others: who they are, and who said thank you. */
  two?: string[]
  thanks?: { who: string; words?: string }[]
  /** Only for one of the two. other is what may be seen at once; name and contact come after both said yes. */
  other?: string
  company_id?: string
  name?: string
  contact?: Contact
  away?: boolean
  my_contact?: Contact
  can_thank?: boolean
  thanked?: boolean
  can_deal?: boolean
}
export interface IntroductionsHome { can_start: boolean; can_deal: boolean; list: Introduction[] }

export interface IntroductionSide { who: string | null; label?: string; answer?: 'yes' | 'no' | null; answered_at?: string | null; thanked?: boolean; me?: boolean }
/** One introduction as staff see it: who said what, never the contact details. */
export interface StaffIntroduction {
  id: string; kind: Introduction['kind']; why: string; note: string | null; created_at: string; answer_by: string; met_at: string | null; over_at: string | null
  by: string; state: 'open' | 'met' | 'over'; how: 'no' | 'no_answer' | 'withdrawn' | 'ended' | 'stopped' | null; over_by: string | null
  sides: IntroductionSide[]
}
export interface StaffIntroductions { counts: { open: number; met: number; over: number }; list: StaffIntroduction[] }

export interface Currency { code: string; label: string; decimals: number }
export interface DealTerms { what: string; amount: string; currency: string; day: string }
export interface DealStep { at: string; by: string; action: string; note: string | null; terms: (Partial<DealTerms> & { i_sold?: boolean; seller?: number; from?: string; invoice_no?: string }) | null }
/** A deal as one of its two members sees it. confirm: this person has to look at it. */
export interface Deal extends DealTerms {
  id: string; no: number; rev: number; introduction_id: string; other: string; i_sold: boolean; by: 'me' | 'other' | 'club'
  state: 'confirm' | 'waiting' | 'wrong' | 'confirmed' | 'cancelled'
  /** This person said that it is wrong. */
  said_wrong: boolean
  settled: boolean; note: string | null; locked: boolean; can_cancel: boolean; history: DealStep[]
}
export interface Pair { introduction_id: string; other: string; since: string }
export interface DealsHome { can_record: boolean; today: string; currencies: Currency[]; pairs: Pair[]; deals: Deal[] }

export interface StaffDeal extends DealTerms {
  id: string; no: number; rev: number; introduction_id: string; seller: 1 | 2
  state: 'waiting' | 'wrong' | 'confirmed' | 'cancelled'; settled: boolean; note: string | null
  names: [string, string]; cards: [number | null, number | null]; here: [boolean, boolean]; ok: [boolean, boolean]
  /** This person is one of the two. */
  own: boolean
  confirmed_at: string | null
  commission: string | null; commission_from: 1 | 2 | null; commission_basis: string | null; invoice_no: string | null; invoiced_on: string | null
  introduced_by: string | null; kind: Introduction['kind']; introduced_on: string
  history: DealStep[]
}
export interface DealTotal { currency: string; confirmed: string; to_invoice: string; invoiced: string }
export interface StaffDeals { today: string; currencies: Currency[]; totals: DealTotal[]; deals: StaffDeal[] }

/** What is typed for a deal. seller: 'me' or 'other' for a member; 1 or 2, with as and reason, for staff. */
export interface DealContent extends DealTerms { seller: 'me' | 'other' | 1 | 2 | ''; as?: 'club'; reason?: string }
export type DealAct =
  | { action: 'settle' | 'not_invoiced' | 'cancel'; reason: string }
  | { action: 'commission'; amount: string; from: 1 | 2 | null; basis: string }
  | { action: 'invoiced'; invoice_no: string; day: string }

/** How many things wait for this person, and whether there is anything to see while a switch is off. */
export interface Business { introductions: number; deals: number; any: boolean }

/** "1 introduction and 2 deals wait for you" */
export function waitingText({ introductions: i, deals: d }: Business): string {
  const parts = [i && `${i} ${i === 1 ? 'introduction' : 'introductions'}`, d && `${d} ${d === 1 ? 'deal' : 'deals'}`].filter(Boolean)
  return `${parts.join(' and ')} ${i + d === 1 ? 'waits' : 'wait'} for you.`
}

/** The part of the Backend for this feature. The lists answer null while database step 020 hasn't been run. */
export interface IntroductionsBackend {
  introductionsMe(): Promise<Business>
  myIntroductions(): Promise<IntroductionsHome | null>
  /** contact: only when one is { me: true }. The same key again is the same request. */
  startIntroduction(one: Who | Me, two: Who, why: string, contact: Contact | null, key: string): Promise<void>
  /** Answers met when the other one had said yes. Said again: changes what is shared. */
  acceptIntroduction(id: string, contact: Contact): Promise<'open' | 'met'>
  /** A no, taking it back, or no longer sharing. Staff give a reason. */
  closeIntroduction(id: string, reason?: string): Promise<void>
  thankFor(id: string, words: string): Promise<void>
  allIntroductions(find: string): Promise<StaffIntroductions | null>
  myDeals(): Promise<DealsHome | null>
  /** Without a deal: a new one, for this introduction. */
  saveDeal(deal: { id: string; rev: number } | null, introductionId: string, c: DealContent, key: string): Promise<void>
  answerDeal(id: string, rev: number, decision: 'confirm' | 'wrong' | 'cancel', reason: string): Promise<void>
  /** Empty days: all. */
  allDeals(from: string, to: string): Promise<StaffDeals | null>
  manageDeal(id: string, rev: number, act: DealAct): Promise<void>
}

export const INTRO_LIMITS = { why: 500, thanks: 200, reason: 200, what: 120, basis: 200, invoiceNo: 40 }

const t = (v?: string) => (v ?? '').trim()
const phoneOk = (v: string) => /^\+[0-9 ().-]+$/.test(v) && /^[1-9][0-9]{7,14}$/.test(v.replace(/[^0-9]/g, ''))
/** The details to start from: the member's own, but only what has the right form. They can change or empty each one. */
export const startContact = (me: { phone: string; email: string }): Contact => ({ phone: phoneOk(t(me.phone)) ? t(me.phone) : '', whatsapp: '', email: me.email })
export function contactProblem(c: Contact): string | null {
  if (t(c.phone) && !phoneOk(t(c.phone))) return 'Check the phone number. Start with + and the country code, like +65 8123 4567.'
  if (t(c.whatsapp) && !phoneOk(t(c.whatsapp))) return 'Check the WhatsApp number. Start with + and the country code, like +65 8123 4567.'
  if (t(c.email) && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(t(c.email))) return 'Check the email address.'
  if (![c.phone, c.whatsapp, c.email].some((x) => t(x))) return 'Give at least one way to reach you: phone, WhatsApp or email.'
  return null
}
/** Does a text give away an email address or a phone number? The same rule as public._in_tells(). */
export function tellsContact(text: string): boolean {
  const plain = text.replace(/\b(\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}|(19|20)\d{2} ?[-/] ?(19|20)\d{2})\b/g, ' x ')
  return /[a-z0-9._%+-]+@[a-z0-9-]+\.[a-z]/i.test(text) || /\d([ ().-]{0,2}\d){7,}/.test(plain)
}
export function whyProblem(why: string): string | null {
  if (t(why).length < 5) return 'Say in a few words why they should meet.'
  return tellsContact(why) ? 'Leave phone numbers and email addresses out of your words. They get each other’s details when both have said yes.' : null
}

export type PersonWay = { kind: 'whatsapp' | 'phone' | 'email'; label: string; text: string; href: string }
export function personWays(c: Contact): PersonWay[] {
  const digits = (p: string) => p.replace(/[^0-9]/g, '')
  return [
    ...(c.whatsapp ? [{ kind: 'whatsapp' as const, label: 'WhatsApp', text: c.whatsapp, href: `https://wa.me/${digits(c.whatsapp)}?text=${encodeURIComponent('Hi, we were introduced on AnchorClub.')}` }] : []),
    ...(c.phone ? [{ kind: 'phone' as const, label: 'Call', text: c.phone, href: `tel:+${digits(c.phone)}` }] : []),
    ...(c.email ? [{ kind: 'email' as const, label: 'Email', text: c.email, href: `mailto:${c.email}` }] : []),
  ]
}

/** One introduction in words: a heading, a small label, and where it stands. The phone app says the same (introductions_api.dart). */
export function introductionWords(i: Introduction): { title: string; tag: string; tone: 'good' | 'wait' | 'todo' | 'off'; text: string } {
  const starter = `${i.from ?? ''}${i.kind === 'club' ? ', for the club,' : ''}`
  const title = i.two ? (i.two.length ? i.two.join(' and ') : 'Two former members') : i.name ?? i.other ?? ''
  if (i.state === 'answer') return { title, tag: 'Your answer?', tone: 'todo', text: i.kind === 'asked' ? `${i.from} asks to be introduced to you.` : `${starter} would like to introduce you to each other.` }
  if (i.state === 'waiting') return { title, tag: 'Waiting', tone: 'wait', text: i.two ? 'Both are asked. You see here when they have met.' : 'You said yes. As soon as they do too, you get each other’s details.' }
  if (i.state === 'met') return { title, tag: 'Introduced', tone: 'good', text: i.two ? 'Both said yes, and they have each other’s details.' : i.away ? 'Their details can’t be shown at the moment.' : i.kind === 'asked' ? 'You both said yes.' : i.mine ? 'You both said yes.' : `Introduced by ${i.from}${i.kind === 'club' ? ', for the club' : ''}.` }
  if (i.over === 'stopped') return { title, tag: 'Stopped', tone: 'off', text: `The club stopped this introduction.${i.note ? ` Staff wrote: “${i.note}”` : ''}` }
  if (i.over === 'ended') return { title, tag: 'Ended', tone: 'off', text: 'Contact details are no longer shared.' }
  if (i.over === 'by_me') return { title, tag: 'Ended', tone: 'off', text: i.mine ? 'You took it back.' : 'You said no. Nobody was told that it was you.' }
  return { title, tag: 'Not this time', tone: 'off', text: 'It didn’t go ahead: somebody couldn’t, or didn’t answer in time.' }
}

/** "12500.50" -> "SGD 12,500.50". Works on the text, never on a number. */
export function moneyText(amount: string, currency = ''): string {
  const [whole, cents] = amount.split('.')
  return `${currency}${currency ? ' ' : ''}${whole.replace(/\B(?=(\d{3})+(?!\d))/g, ',')}${cents === undefined ? '' : `.${cents}`}`
}
/** What was typed as an exact amount ("12,500.5" -> "12500.50"), or what is wrong with it. The same rule as public._de_amount(). */
export function readAmount(typed: string, currency: Currency | undefined): { amount: string } | { problem: string } {
  if (!currency) return { problem: 'Choose a currency from the list.' }
  const v = t(typed)
  if (!/^([0-9]{1,15}|[0-9]{1,3}(,[0-9]{3}){1,4})(\.[0-9]+)?$/.test(v)) return { problem: 'Type the amount in numbers, like 12500 or 12,500.00.' }
  const [whole, cents = ''] = v.replace(/,/g, '').split('.')
  if (cents.length > currency.decimals) return { problem: currency.decimals ? `Type the amount with at most ${currency.decimals} numbers after the point.` : `${currency.code} has no cents. Type a whole number.` }
  const n = whole.replace(/^0+(?=\d)/, '')
  return { amount: currency.decimals ? `${n}.${cents.padEnd(currency.decimals, '0')}` : n }
}
/** Adds exact amounts of one currency. */
export function addAmounts(amounts: string[], decimals: number): string {
  const sum = amounts.reduce((n, a) => n + BigInt(a.replace('.', '')), 0n).toString().padStart(decimals + 1, '0')
  return decimals ? `${sum.slice(0, -decimals)}.${sum.slice(-decimals)}` : sum
}

export function dealProblems(c: DealContent, currencies: Currency[], today: string, since = ''): Record<string, string> {
  const e: Record<string, string> = {}
  if (t(c.what).length < 3) e.what = 'Say what the deal is for.'
  const a = readAmount(c.amount, currencies.find((x) => x.code === c.currency))
  if ('problem' in a) e.amount = a.problem
  else if (/^[0.]+$/.test(a.amount)) e.amount = 'The amount must be more than 0.'
  if (!/^\d{4}-\d{2}-\d{2}$/.test(c.day)) e.day = 'Give the day.'
  else if (c.day > today) e.day = 'The day can’t be in the future.'
  else if (since && c.day < since) e.day = 'The day is before the introduction. Only deals after that go here.'
  if (!c.seller) e.seller = 'Say who provides it and gets paid.'
  if (c.as === 'club' && c.reason !== undefined && t(c.reason).length < 3) e.reason = 'Say why. Both members can read it.'
  return e
}

export const dealNo = (no: number) => `D-${String(no).padStart(6, '0')}`

/** Where a deal stands, for one of its two members. */
export function dealWords(d: Deal): { tag: string; tone: 'good' | 'wait' | 'todo' | 'off'; text: string } {
  const by = d.by === 'club' ? 'The club' : d.other
  if (d.state === 'confirm') return { tag: 'Please check', tone: 'todo', text: `${by} recorded this. Is it right?` }
  if (d.state === 'waiting') return { tag: 'Waiting', tone: 'wait', text: `Waiting for ${d.other} to confirm it.` }
  if (d.state === 'wrong') return { tag: 'Not agreed', tone: d.said_wrong ? 'wait' : 'todo', text: `${d.said_wrong ? 'You' : d.other} wrote that it isn’t right: “${d.note ?? ''}”${d.said_wrong ? '' : ' You can correct it.'}` }
  if (d.state === 'cancelled') return { tag: 'Cancelled', tone: 'off', text: `This record doesn’t count.${d.note ? ` “${d.note}”` : ''}` }
  return { tag: 'Confirmed', tone: 'good', text: d.settled ? `Confirmed by the club.${d.note ? ` “${d.note}”` : ''}` : 'You both confirmed it.' }
}
const steps: Record<string, string> = { recorded: 'recorded it', corrected: 'corrected it', confirmed: 'confirmed it', wrong: 'wrote that it isn’t right', cancelled: 'cancelled it', settled: 'confirmed it for the club', commission: 'noted the commission', invoiced: 'marked it as invoiced', not_invoiced: 'took “invoiced” back' }
export const stepWords = (action: string) => steps[action] ?? action
/** The deal, commission or invoice of one step, in a few words. */
export function stepTerms(s: DealStep): string {
  const x = s.terms
  if (!x) return ''
  return [x.what, x.amount && moneyText(x.amount, x.currency), x.from && `from ${x.from}`, x.invoice_no, x.day].filter(Boolean).join(', ')
}

export type DealGroup = 'all' | 'members' | 'invoice' | 'invoiced' | 'none' | 'cancelled'
export const dealGroups: { key: DealGroup; label: string }[] = [
  { key: 'all', label: 'All' }, { key: 'members', label: 'Waiting for members' }, { key: 'invoice', label: 'To invoice' },
  { key: 'invoiced', label: 'Invoiced' }, { key: 'none', label: 'No commission' }, { key: 'cancelled', label: 'Cancelled' },
]
/** Where a deal stands for the club. To invoice also holds those whose commission isn't decided. */
export function groupOf(d: StaffDeal): Exclude<DealGroup, 'all'> {
  if (d.state === 'cancelled') return 'cancelled'
  if (d.state !== 'confirmed') return 'members'
  if (d.invoiced_on) return 'invoiced'
  return d.commission !== null && /^[0.]+$/.test(d.commission) ? 'none' : 'invoice'
}

/** The list as a file for a spreadsheet. A name or a text that starts like a formula gets a ' in front. */
export function dealsCsv(deals: StaffDeal[], cardNo: (n: number) => string): string {
  const safe = (v: string | null) => (v && /^[=+\-@\t\r]/.test(v) ? `'${v}` : v ?? '')
  const person = (d: StaffDeal, n: 1 | 2) => [safe(d.names[n - 1]), d.cards[n - 1] === null ? '' : cardNo(d.cards[n - 1]!)]
  const rows = deals.map((d) => [dealNo(d.no), d.day, safe(d.what), d.amount, d.currency, ...person(d, d.seller), ...person(d, d.seller === 1 ? 2 : 1),
    d.state === 'confirmed' && d.settled ? 'confirmed by the club' : d.state === 'wrong' ? 'not agreed' : d.state, d.commission ?? '', d.commission_from ? safe(d.names[d.commission_from - 1]) : '', safe(d.commission_basis),
    safe(d.invoice_no), d.invoiced_on ?? '', d.kind === 'asked' ? 'asked by one of the two' : safe(d.introduced_by), d.introduced_on])
  const head = ['deal_no', 'day', 'what', 'amount', 'currency', 'provider', 'provider_card_id', 'customer', 'customer_card_id', 'state', 'commission', 'commission_from', 'commission_note', 'invoice_no', 'invoiced_on', 'introduced_by', 'introduced_on']
  return [head, ...rows].map((r) => r.map((v) => `"${v.replace(/"/g, '""')}"`).join(',')).join('\r\n')
}

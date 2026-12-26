// Pure business rules: no React, no Supabase, no fetch.
// Member companies and their services (database step 018, docs/member-companies.md). The database decides who sees
// what and checks everything again; this file finds companies in a list and helps the owner type one.

/** A type of business. words: what else people type when they look for it ("lawyer" for Legal). */
export interface CompanyField { key: string; label: string; words: string }
export interface Service { name: string; about?: string }

/** What an owner types, with the names the database uses. Every contact detail filled in is shown to members. */
export interface CompanyContent {
  name: string
  fields: string[]
  about: string
  services: Service[]
  area?: string
  contact_name?: string
  phone?: string
  whatsapp?: string
  email?: string
  website?: string
}
/** One line of the list. It never holds contact details: they come when a company is opened. */
export type ListedCompany = Pick<CompanyContent, 'name' | 'fields' | 'about' | 'services' | 'area'> & { id: string; mine: boolean }
export type OpenedCompany = CompanyContent & { id: string; mine: boolean }

/** waiting: sent, not checked yet. returned: staff sent it back, or took it down, and said why (note). */
export type CompanyState = 'waiting' | 'approved' | 'returned'
export interface OwnCompany {
  id: string
  /** What members see: the last version staff approved. Null: nothing. */
  live: CompanyContent | null
  /** What the owner sent and staff haven't approved. Null when everything is approved. */
  draft: CompanyContent | null
  state: CompanyState
  note: string | null
  /** The owner took it off view themselves. */
  hidden: boolean
}
export interface CompanyToCheck extends OwnCompany {
  /** Goes up with every change, so staff can't approve what they haven't seen. */
  rev: number
  sentAt: string
  checkedAt: string | null
  checkedBy: string | null
  owner: { name: string; memberNo: number | null; approved: boolean; me: boolean; email: string | null; phone: string | null }
  history: { at: string; by: string | null; action: string; note: string | null }[]
}
export type Decision = 'approve' | 'return' | 'take_down'

/** The part of the Backend for this feature. The first three answer null while database step 018 hasn't been run. */
export interface CompaniesBackend {
  listCompanies(): Promise<{ fields: CompanyField[]; companies: ListedCompany[] } | null>
  myCompanies(): Promise<{ fields: CompanyField[]; limit: number; companies: OwnCompany[] } | null>
  companiesToCheck(): Promise<{ fields: CompanyField[]; companies: CompanyToCheck[] } | null>
  openCompany(id: string): Promise<{ fields: CompanyField[]; company: OpenedCompany }>
  /** Without id: a new company. Answers approved when nothing in it needs a check. */
  saveCompany(id: string | null, c: CompanyContent): Promise<CompanyState>
  showCompany(id: string, show: boolean): Promise<void>
  deleteCompany(id: string): Promise<void>
  /** How many wait for a check. 0 for anyone who doesn't check them. */
  companiesWaiting(): Promise<number>
  checkCompany(id: string, rev: number, decision: Decision, reason: string): Promise<void>
}

export const COMPANY_LIMITS = { name: 80, about: 1000, services: 10, service: 80, serviceAbout: 200, fields: 3, area: 80, person: 60, reason: 300 }

export const fieldLabels = (keys: string[], fields: CompanyField[]) => fields.filter((f) => keys.includes(f.key)).map((f) => f.label)

const plain = (s: string) => s.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase()

/** The companies that hold every word typed, in their name, type of business, services, words or place. "lawyers" also
 *  finds "lawyer". Those that match by name, type or service come first. The phone app has the same rule (company_search.dart). */
export function searchCompanies<T extends Omit<ListedCompany, 'id' | 'mine'>>(list: T[], fields: CompanyField[], typed: string, field = ''): T[] {
  const words = plain(typed).split(/[^\p{L}\p{N}&+]+/u).filter(Boolean)
  const has = (text: string) => words.every((w) => text.includes(w) || (w.length > 3 && w.endsWith('s') && text.includes(w.slice(0, -1))))
  const first: T[] = [], then: T[] = []
  for (const c of list) {
    if (field && !c.fields.includes(field)) continue
    const mine = fields.filter((f) => c.fields.includes(f.key))
    const main = plain([c.name, ...mine.flatMap((f) => [f.label, f.words]), ...c.services.map((s) => s.name)].join(' \n '))
    if (has(main)) first.push(c)
    else if (has(main + ' \n ' + plain([c.about, c.area ?? '', ...c.services.map((s) => s.about ?? '')].join(' \n ')))) then.push(c)
  }
  return [...first, ...then]
}

/** The types of business that have a company, with how many, in the club's order. */
export const fieldCounts = (list: ListedCompany[], fields: CompanyField[]) =>
  fields.map((f) => ({ ...f, count: list.filter((c) => c.fields.includes(f.key)).length })).filter((f) => f.count > 0)

export const emptyCompany = (): CompanyContent => ({ name: '', fields: [], about: '', services: [{ name: '' }], phone: '', whatsapp: '', email: '', website: '', area: '', contact_name: '' })

const phoneOk = (t: string) => /^\+[0-9 ().-]+$/.test(t) && /^[1-9][0-9]{7,14}$/.test(t.replace(/[^0-9]/g, ''))
/** The first things to mend, by box. For the owner's comfort only: the database checks all of it, and more. */
export function companyProblems(c: CompanyContent): Record<string, string> {
  const e: Record<string, string> = {}
  const t = (v?: string) => (v ?? '').trim()
  if (t(c.name).length < 2) e.name = 'Give the company’s name.'
  if (!c.fields.length) e.fields = 'Choose at least one.'
  if (t(c.about).length < 10) e.about = 'Say in a few words what the company does.'
  if (!c.services.some((s) => t(s.name).length >= 2)) e.services = 'List at least one service.'
  else if (c.services.some((s) => !t(s.name) && t(s.about))) e.services = 'Give each service a name.'
  if (t(c.phone) && !phoneOk(t(c.phone))) e.phone = 'Start with + and the country code, like +65 8123 4567.'
  if (t(c.whatsapp) && !phoneOk(t(c.whatsapp))) e.whatsapp = 'Start with + and the country code, like +65 8123 4567.'
  if (t(c.email) && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(t(c.email))) e.email = 'Check the email address.'
  if (![c.phone, c.whatsapp, c.email, c.website].some(t)) e.contact = 'Give at least one: phone, WhatsApp, email or website.'
  return e
}

const partNames: [keyof CompanyContent, string][] = [['name', 'name'], ['fields', 'type of business'], ['about', 'what it does'], ['services', 'services'],
  ['area', 'where it works'], ['contact_name', 'contact person'], ['phone', 'phone'], ['whatsapp', 'WhatsApp'], ['email', 'email'], ['website', 'website']]
/** What is different from the version members see now, for the person who checks it. */
export const changedParts = (live: CompanyContent | null, draft: CompanyContent | null): string[] =>
  !live || !draft ? [] : partNames.filter(([k]) => JSON.stringify(live[k] ?? null) !== JSON.stringify(draft[k] ?? null)).map(([, n]) => n)

export type ContactWay = { kind: 'whatsapp' | 'phone' | 'email' | 'website'; label: string; text: string; href: string }
/** The ways to reach a company, as links. Only what its owner filled in. */
export function contactWays(c: CompanyContent): ContactWay[] {
  const digits = (p: string) => p.replace(/[^0-9]/g, '')
  const ways: ContactWay[] = []
  if (c.whatsapp) ways.push({ kind: 'whatsapp', label: 'WhatsApp', text: c.whatsapp, href: `https://wa.me/${digits(c.whatsapp)}?text=${encodeURIComponent(`Hi, I found ${c.name} on AnchorClub.`)}` })
  if (c.phone) ways.push({ kind: 'phone', label: 'Call', text: c.phone, href: `tel:+${digits(c.phone)}` })
  if (c.email) ways.push({ kind: 'email', label: 'Email', text: c.email, href: `mailto:${c.email}` })
  if (c.website && /^https?:\/\//i.test(c.website)) ways.push({ kind: 'website', label: 'Website', text: c.website.replace(/^https?:\/\//i, ''), href: c.website })
  return ways
}

/** Where a company stands, in the owner's words. */
export function ownStatus(c: OwnCompany): { tag: string; tone: 'good' | 'wait' | 'bad'; text: string } {
  const note = c.note ? ` Staff wrote: “${c.note}”` : ''
  if (c.state === 'returned') return c.live
    ? { tag: 'Change sent back', tone: 'bad', text: `Your change wasn’t approved.${note} ${c.hidden ? 'The company is hidden.' : 'Members still see the earlier version.'}` }
    : { tag: 'Sent back', tone: 'bad', text: `Members can’t see this company.${note} Change it and send it again.` }
  if (c.hidden) return { tag: 'Hidden', tone: 'wait', text: `You hid this company, so members can’t see it.${c.state === 'waiting' ? ' Your latest version is waiting for a check.' : ''}` }
  if (c.state === 'waiting') return c.live
    ? { tag: 'Change waiting', tone: 'wait', text: 'Your change is waiting for a check. Members still see the earlier version.' }
    : { tag: 'Waiting', tone: 'wait', text: 'Waiting for a check. Members can’t see it yet.' }
  return { tag: 'On the list', tone: 'good', text: 'Members can find this company.' }
}

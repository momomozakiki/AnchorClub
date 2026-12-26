import { COMPANY_LIMITS, companyProblems, type CompaniesBackend, type CompanyContent, type CompanyField, type CompanyToCheck, type OwnCompany } from '../domain/companies'
import type { PermissionKey } from '../domain/permissions'

// Demo mode for member companies: the rules of database step 018, over the browser's own storage.

/** The types of business. tests/companies.test.ts checks this list against the database step. */
export const DEMO_FIELDS: CompanyField[] = [
  ['accounting', 'Accounting and tax', 'accountant auditor audit bookkeeping bookkeeper gst payroll corporate secretary'],
  ['legal', 'Legal', 'lawyer law firm solicitor advocate contract notary conveyancing'],
  ['finance', 'Finance and insurance', 'financial adviser advisor banker bank loan mortgage investment insurance agent'],
  ['property', 'Property', 'real estate agent realtor housing rental landlord valuation facility management'],
  ['construction', 'Construction and renovation', 'contractor builder architect interior design designer electrician plumber plumbing aircon'],
  ['engineering', 'Engineering and manufacturing', 'engineer factory machine machinery metal parts weighing scale calibration automation'],
  ['trading', 'Commodities and trading', 'commodity trader oil fuel diesel metals sugar wholesale buyer seller'],
  ['logistics', 'Import, export and logistics', 'shipping freight forwarder forwarding customs warehouse delivery courier transport'],
  ['it', 'IT and software', 'computer website web app developer programmer software cyber security cloud ai'],
  ['marketing', 'Marketing and media', 'advertising branding social media photographer photography video printing design designer'],
  ['consulting', 'Business consulting', 'consultant adviser advisor strategy coach coaching grant company setup incorporation'],
  ['hr', 'Staffing and HR', 'recruitment recruiter headhunter manpower maid employment agency payroll'],
  ['education', 'Education and training', 'teacher tutor tuition school trainer course translation translator'],
  ['health', 'Health and wellness', 'doctor clinic dentist dental physiotherapy tcm medical nurse fitness gym massage'],
  ['beauty', 'Beauty and fashion', 'hair hairdresser salon spa nails makeup clothes tailor jewellery'],
  ['food', 'Food and drink', 'restaurant catering caterer cafe bakery chef f&b beverage'],
  ['retail', 'Shops and online shops', 'retail ecommerce e-commerce gifts supermarket store'],
  ['travel', 'Travel and hospitality', 'hotel tour tours travel agent agency flight homestay'],
  ['events', 'Events and entertainment', 'event planner wedding music band venue emcee'],
  ['automotive', 'Cars and vehicles', 'car motor workshop mechanic garage rental driver'],
  ['energy', 'Energy and environment', 'solar electricity recycling waste cleaning cleaner green'],
  ['agriculture', 'Farming and fishery', 'farm farmer agriculture plantation fish seafood'],
  ['community', 'Charity and community', 'charity church temple social service volunteer ngo'],
  ['other', 'Other', ''],
].map(([key, label, words]) => ({ key, label, words }))

export type DemoCompany = OwnCompany & Pick<CompanyToCheck, 'rev' | 'sentAt' | 'checkedAt' | 'checkedBy' | 'history'> & { ownerId: string }
type User = { id: string; email: string; name: string; phone: string; memberNo: number | null; isSuperAdmin: boolean }
/** What this file needs from the rest of the demo. */
interface Desk<Db extends { companies?: DemoCompany[] }> {
  load(): Promise<Db>
  save(db: Db): void
  need(db: Db, key: PermissionKey): Promise<User>
  holds(db: Db, user: User, key: PermissionKey): boolean
  me(db: Db): Promise<User>
  /** Null when the account is gone. */
  owner(db: Db, id: string): (User & { approved: boolean }) | null
}

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b)
/** The same order of parts every time, so two versions can be compared; empty ones are left out. */
function tidy(c: CompanyContent): CompanyContent {
  const t = (v?: string) => v?.trim().replace(/[ \t]+/g, ' ') || undefined
  const website = t(c.website)
  return JSON.parse(JSON.stringify({
    name: t(c.name), fields: DEMO_FIELDS.map((f) => f.key).filter((k) => c.fields.includes(k)), about: t(c.about),
    services: c.services.filter((s) => t(s.name)).map((s) => ({ name: t(s.name), about: t(s.about) })),
    area: t(c.area), contact_name: t(c.contact_name), phone: t(c.phone), whatsapp: t(c.whatsapp), email: t(c.email),
    website: website && !/^https?:\/\//i.test(website) ? `https://${website}` : website,
  }))
}

export function demoCompanies<Db extends { companies?: DemoCompany[] }>(desk: Desk<Db>): CompaniesBackend {
  const log = (c: DemoCompany, by: User, action: string, note: string | null = null) => { c.history = [{ at: new Date().toISOString(), by: by.email, action, note }, ...c.history].slice(0, 10) }
  const onView = (db: Db) => (db.companies ?? []).filter((c) => c.live && !c.hidden && desk.owner(db, c.ownerId)?.approved)
  const byName = (a: { name: string }, b: { name: string }) => a.name.localeCompare(b.name)
  /** One of the caller's own companies. */
  async function own(db: Db, id: string) {
    const by = await desk.need(db, 'companies.use')
    const c = db.companies?.find((x) => x.id === id && x.ownerId === by.id)
    if (!c) throw new Error("This company isn't there any more.")
    return { by, c }
  }

  return {
    async listCompanies() {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.use')
      return { fields: DEMO_FIELDS, companies: onView(db).map((c) => ({ id: c.id, mine: c.ownerId === by.id, name: c.live!.name, fields: c.live!.fields, about: c.live!.about, services: c.live!.services, area: c.live!.area })).sort(byName) }
    },
    async openCompany(id) {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.use')
      const c = onView(db).find((x) => x.id === id)
      if (!c) throw new Error("This company isn't listed any more.")
      return { fields: DEMO_FIELDS, company: { ...c.live!, id: c.id, mine: c.ownerId === by.id } }
    },
    async myCompanies() {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.use')
      return { fields: DEMO_FIELDS, limit: 5, companies: (db.companies ?? []).filter((c) => c.ownerId === by.id).map(({ id, live, draft, state, note, hidden }) => ({ id, live, draft, state, note, hidden })) }
    },
    async saveCompany(id, content) {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.use')
      const problem = Object.values(companyProblems(content))[0]
      if (problem) throw new Error(problem)
      if (content.fields.length > COMPANY_LIMITS.fields) throw new Error('Choose 1 to 3 types of business.')
      const clean = tidy(content)
      const all = db.companies ??= []
      const mine = all.filter((c) => c.ownerId === by.id)
      if (mine.some((c) => c.id !== id && (c.draft ?? c.live)!.name.toLowerCase() === clean.name.toLowerCase())) throw new Error('You have already listed a company with this name.')
      const now = new Date().toISOString()
      if (id === null) {
        if (mine.length >= 5) throw new Error('You can list up to 5 companies.')
        const c: DemoCompany = { id: crypto.randomUUID(), ownerId: by.id, live: null, draft: clean, state: 'waiting', note: null, hidden: false, rev: 1, sentAt: now, checkedAt: null, checkedBy: null, history: [] }
        log(c, by, 'sent')
        all.push(c)
        desk.save(db)
        return c.state
      }
      const { c } = await own(db, id)
      if (c.live) {
        // Phone, WhatsApp and email work at once. A name no longer wanted, or a website removed, goes at once.
        const shown = tidy({ ...c.live, phone: clean.phone, whatsapp: clean.whatsapp, email: clean.email,
          contact_name: c.live.contact_name === clean.contact_name ? clean.contact_name : undefined, website: clean.website ? c.live.website : undefined })
        if (!same(shown, c.live)) { c.live = shown; log(c, by, 'contact') }
      }
      if (same(c.live, clean)) Object.assign(c, { draft: null, state: 'approved', note: null, rev: c.rev + 1 })
      else if (!(c.state === 'waiting' && same(c.draft, clean))) { Object.assign(c, { draft: clean, state: 'waiting', note: null, rev: c.rev + 1, sentAt: now }); log(c, by, 'sent') }
      desk.save(db)
      return c.state
    },
    async showCompany(id, show) {
      const db = await desk.load()
      const { by, c } = await own(db, id)
      if (c.hidden === show) { c.hidden = !show; log(c, by, show ? 'shown' : 'hidden') }
      desk.save(db)
    },
    async deleteCompany(id) {
      const db = await desk.load()
      const { c } = await own(db, id)
      db.companies = db.companies!.filter((x) => x !== c)
      desk.save(db)
    },
    async companiesWaiting() {
      const db = await desk.load()
      const by = await desk.me(db)
      return desk.holds(db, by, 'companies.check') ? (db.companies ?? []).filter((c) => c.state === 'waiting' && desk.owner(db, c.ownerId)?.approved).length : 0
    },
    async companiesToCheck() {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.check')
      const clients = desk.holds(db, by, 'clients.view')
      const companies = (db.companies ?? []).flatMap(({ ownerId, ...c }) => {
        const o = desk.owner(db, ownerId)
        return o ? [{ ...c, owner: { name: o.name, memberNo: o.memberNo, approved: o.approved, me: o.id === by.id, email: clients ? o.email : null, phone: clients ? o.phone : null } }] : []
      })
      const waits = (c: CompanyToCheck) => c.state === 'waiting'
      companies.sort((a, b) => Number(waits(b)) - Number(waits(a)) || (waits(a) ? a.sentAt.localeCompare(b.sentAt) : byName((a.draft ?? a.live)!, (b.draft ?? b.live)!)))
      return { fields: DEMO_FIELDS, companies }
    },
    async checkCompany(id, rev, decision, reason) {
      const db = await desk.load()
      const by = await desk.need(db, 'companies.check')
      const c = db.companies?.find((x) => x.id === id)
      if (!c) throw new Error("This company isn't there any more.")
      if (c.rev !== rev) throw new Error('This company changed while you were looking. Check the new version.')
      if (c.ownerId === by.id && !by.isSuperAdmin) throw new Error('Someone else on the staff must check your own company.')
      if (decision === 'take_down' ? !c.live : !c.draft) throw new Error('There is nothing to do for this company now.')
      const why = reason.trim()
      if (decision !== 'approve' && (why.length < 3 || why.length > COMPANY_LIMITS.reason)) throw new Error('Say why, so the member knows what to change (3 to 300 characters).')
      Object.assign(c, { rev: c.rev + 1, checkedAt: new Date().toISOString(), checkedBy: by.email },
        decision === 'approve' ? { live: c.draft, draft: null, state: 'approved', note: null }
          : { live: decision === 'take_down' ? null : c.live, draft: c.draft ?? c.live, state: 'returned', note: why })
      log(c, by, decision === 'approve' ? 'approved' : decision === 'return' ? 'returned' : 'taken_down', decision === 'approve' ? null : why)
      desk.save(db)
    },
  }
}

/** Two companies on view and one waiting, so the demo has something to find and to check. */
export function demoCompanyList(owner: Record<'wood' | 'water', string>): DemoCompany[] {
  const make = (ownerId: string, content: CompanyContent, approved: boolean): DemoCompany => ({
    id: crypto.randomUUID(), ownerId, live: approved ? tidy(content) : null, draft: approved ? null : tidy(content), state: approved ? 'approved' : 'waiting',
    note: null, hidden: false, rev: 1, sentAt: new Date().toISOString(), checkedAt: null, checkedBy: null, history: [],
  })
  return [
    make(owner.wood, { name: 'Woodgrain Interiors', fields: ['construction'], about: 'Home and shop renovation, from the drawing to the last coat of paint.',
      services: [{ name: 'Kitchen renovation', about: 'Design, carpentry and installation' }, { name: 'Shop fitting' }], area: 'Singapore and Johor', contact_name: 'Sam', whatsapp: '+65 8000 0001', email: 'hello@woodgrain.example' }, true),
    make(owner.water, { name: 'Clearwater Legal', fields: ['legal', 'consulting'], about: 'Contracts and company set-up for small businesses.',
      services: [{ name: 'Contract review' }, { name: 'Company set-up' }], area: 'Singapore', phone: '+65 8000 0002', website: 'https://clearwater.example' }, true),
    make(owner.water, { name: 'Gia Catering', fields: ['food'], about: 'Indonesian buffet for 20 to 200 people.', services: [{ name: 'Buffet catering' }], area: 'Singapore', whatsapp: '+65 8000 0003' }, false),
  ]
}

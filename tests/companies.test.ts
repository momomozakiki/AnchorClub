import { beforeEach, describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import { DEMO_FIELDS } from '../src/data/demoCompanies'
import { changedParts, companyProblems, contactWays, emptyCompany, fieldCounts, ownStatus, searchCompanies, type CompanyContent, type OwnCompany } from '../src/domain/companies'
import { opensCompanies } from '../src/domain/features'
import { BottomNav } from '../src/ui/nav'

const sql = readFileSync(new URL('../supabase/migrations/018_member_companies.sql', import.meta.url), 'utf8')

test('the demo has the same types of business as the database step', () => {
  const rows = [...sql.matchAll(/^ {2}\('([a-z_]+)',\s+'([^']*)',\s+'([^']*)', \d+\)/gm)].map((m) => ({ key: m[1], label: m[2], words: m[3] }))
  expect(rows.length).toBe(24)
  expect(DEMO_FIELDS).toEqual(rows)
})

describe('finding a company', () => {
  // The phone app has the same list and the same answers (mobile/test/company_search_test.dart).
  const cases = JSON.parse(readFileSync(new URL('./company-search-cases.json', import.meta.url), 'utf8')) as {
    companies: { name: string; fields: string[]; about: string; services: { name: string; about?: string }[]; area?: string }[]
    searches: { typed: string; field?: string; finds: string[] }[]
  }
  for (const { typed, field, finds } of cases.searches) {
    test(`"${typed}"${field ? ` in ${field}` : ''}`, () => expect(searchCompanies(cases.companies, DEMO_FIELDS, typed, field).map((c) => c.name)).toEqual(finds))
  }
  test('only types that have a company are offered', () => {
    expect(fieldCounts(cases.companies.map((c, i) => ({ ...c, id: String(i), mine: false })), DEMO_FIELDS).map((f) => [f.key, f.count])).toEqual([['legal', 2], ['construction', 1], ['it', 1], ['food', 1]])
  })
})

const good: CompanyContent = { name: 'Amy Law', fields: ['legal'], about: 'Contracts for small businesses.', services: [{ name: 'Contract review' }], phone: '+65 8111 0001' }

describe('the form', () => {
  test('says what to mend, box by box', () => {
    expect(Object.keys(companyProblems(emptyCompany())).sort()).toEqual(['about', 'contact', 'fields', 'name', 'services'])
    expect(companyProblems(good)).toEqual({})
    expect(companyProblems({ ...good, phone: '8111 0001' }).phone).toContain('+')
    expect(companyProblems({ ...good, services: [...good.services, { name: '', about: 'What?' }] }).services).toContain('name')
    expect(companyProblems({ ...good, phone: '', website: 'www.a.example' })).toEqual({})
  })
  test('staff see which parts changed', () => {
    expect(changedParts(good, { ...good, about: 'New', phone: '+65 1' })).toEqual(['what it does', 'phone'])
    expect(changedParts(null, good)).toEqual([])
  })
})

test('contact buttons: only what is filled in, and only safe links', () => {
  const ways = contactWays({ ...good, whatsapp: '+65 8111 0002', email: 'a@b.example', website: 'https://a.example' })
  expect(ways.map((w) => w.href)).toEqual(['https://wa.me/6581110002?text=Hi%2C%20I%20found%20Amy%20Law%20on%20AnchorClub.', 'tel:+6581110001', 'mailto:a@b.example', 'https://a.example'])
  expect(contactWays({ ...good, website: 'javascript:alert(1)' }).map((w) => w.kind)).toEqual(['phone'])
})

test('the owner reads where the company stands', () => {
  const c: OwnCompany = { id: '1', live: good, draft: null, state: 'approved', note: null, hidden: false }
  expect(ownStatus(c).tag).toBe('On the list')
  expect(ownStatus({ ...c, hidden: true }).tag).toBe('Hidden')
  expect(ownStatus({ ...c, live: null, draft: good, state: 'waiting' }).text).toContain('can’t see it yet')
  expect(ownStatus({ ...c, draft: good, state: 'waiting' }).text).toContain('still see the earlier version')
  expect(ownStatus({ ...c, draft: good, state: 'returned', note: 'Why?' }).text).toContain('Why?')
  expect(ownStatus({ ...c, live: null, draft: good, state: 'returned', note: 'Why?' }).text).toContain('can’t see this company')
})

describe('demo mode follows the database rules', () => {
  beforeEach(() => resetDemoData())
  const as = (who: 'admin' | 'helper' | 'wood' | 'water') => demo.login(`${who}@demo.test`, who === 'wood' || who === 'water' ? 'member1234' : 'admin1234')
  const names = async () => (await demo.listCompanies())!.companies.map((c) => c.name)

  test('added, checked, found, changed, sent back, taken down', async () => {
    await as('wood')
    expect(await demo.saveCompany(null, good)).toBe('waiting')
    expect(await names()).toEqual(['Clearwater Legal', 'Woodgrain Interiors'])
    expect(demo.companiesToCheck()).rejects.toThrow()
    await as('helper')
    expect(await demo.companiesWaiting()).toBe(2)
    let c = (await demo.companiesToCheck())!.companies.find((x) => x.draft?.name === 'Amy Law')!
    await demo.checkCompany(c.id, c.rev, 'approve', '')
    expect(demo.checkCompany(c.id, c.rev, 'take_down', 'Because')).rejects.toThrow('changed')
    await as('water')
    const listed = (await demo.listCompanies())!.companies.find((x) => x.id === c.id)!
    expect(Object.keys(listed)).not.toContain('phone')
    expect((await demo.openCompany(c.id)).company.phone).toBe('+65 8111 0001')
    await as('wood')
    expect(await demo.saveCompany(c.id, { ...good, phone: '+65 8111 0009' })).toBe('approved')
    expect(await demo.saveCompany(c.id, { ...good, phone: '+65 8111 0009', about: 'Something else entirely.' })).toBe('waiting')
    expect((await demo.openCompany(c.id)).company.about).toBe(good.about)
    await as('helper')
    c = (await demo.companiesToCheck())!.companies.find((x) => x.id === c.id)!
    expect(demo.checkCompany(c.id, c.rev, 'return', '')).rejects.toThrow('Say why')
    await demo.checkCompany(c.id, c.rev, 'take_down', 'A complaint')
    expect(demo.openCompany(c.id)).rejects.toThrow('any more')
    await as('wood')
    expect((await demo.myCompanies())!.companies.find((x) => x.id === c.id)!.note).toBe('A complaint')
    await demo.deleteCompany(c.id)
    expect((await demo.myCompanies())!.companies.length).toBe(1)
  })

  test('hidden by the owner, or its owner rejected: off view', async () => {
    const wood = await as('wood')
    const [mine] = (await demo.myCompanies())!.companies
    await demo.showCompany(mine.id, false)
    expect(await names()).toEqual(['Clearwater Legal'])
    await demo.showCompany(mine.id, true)
    await as('admin')
    await demo.setStatus(wood.id, 'rejected')
    expect(await names()).toEqual(['Clearwater Legal'])
  })

  test('switched off: gone for members, staff can still check', async () => {
    await as('admin')
    await demo.setFeature('companies', false, 'Not ready')
    const member = await as('wood')
    expect(renderToStaticMarkup(createElement(BottomNav, { me: member, path: '/' }))).not.toContain('#companies')
    expect(opensCompanies(member)).toBe(false)
    expect(demo.listCompanies()).rejects.toThrow()
    const staff = await as('helper')
    expect(renderToStaticMarkup(createElement(BottomNav, { me: staff, path: '/', dots: { companies: 1 } }))).toContain('(waiting for a check)')
    expect((await demo.companiesToCheck())!.companies.length).toBe(3)
    expect(demo.listCompanies()).rejects.toThrow()
  })
})

import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { contactWays, fieldCounts, fieldLabels, searchCompanies, type CompanyContent, type CompanyField, type ListedCompany, type OpenedCompany } from '../domain/companies'
import { seesCompanies } from '../domain/features'
import { can } from '../domain/permissions'
import type { Business } from '../domain/introductions'
import { BusinessTabs } from './businessTabs'
import { CompanyChecks } from './companyChecks'
import { AskIntroduction } from './introductions'
import { Alert, Button, Card } from './kit'
import { MyCompanies } from './myCompanies'

export const COMPANIES_NOT_READY = 'Member companies show after database step 018 is run (supabase/migrations/018_member_companies.sql).'
const link = 'text-sm font-semibold text-brand-700 underline'

/** #companies and the pages under it: the list, one company, my own, and the staff's check. What was typed in the
 *  search stays while a company is open, because this stays on the page. */
export function CompaniesPage({ me, path, waiting, business }: { me: Profile; path: string; waiting: number; business?: Business }) {
  const [q, setQ] = useState('')
  const [field, setField] = useState('')
  const part = path.split('/')[2] ?? ''
  const checks = can(me, 'companies.check')

  if (part === 'check') return checks ? <CompanyChecks /> : <p>You don't have permission to open this page.</p>
  if (part === 'mine' && seesCompanies(me)) return <MyCompanies />
  if (part && seesCompanies(me)) return <OneCompany key={part} id={part} me={me} />
  return (
    <div className="space-y-6">
      <BusinessTabs me={me} business={business} on="companies" />
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold">Member companies</h1>
          <p className="mt-1 text-sm text-slate-600">Find a member by profession or service, and contact them directly.</p>
        </div>
        <div className="flex flex-wrap gap-x-4 gap-y-1">
          {checks && <a href="#companies/check" className={link}>Check companies{waiting > 0 && ` (${waiting} waiting)`}</a>}
          {seesCompanies(me) && <a href="#companies/mine" className={link}>My companies</a>}
        </div>
      </div>
      {seesCompanies(me)
        ? <CompanyList q={q} setQ={setQ} field={field} setField={setField} />
        : <Alert kind="info">Member companies is off, so members can't see or list companies. You can still check them.</Alert>}
    </div>
  )
}

function CompanyList({ q, setQ, field, setField }: { q: string; setQ: (v: string) => void; field: string; setField: (v: string) => void }) {
  const [data, setData] = useState<{ fields: CompanyField[]; companies: ListedCompany[] } | null>(null)
  const [msg, setMsg] = useState<{ kind: 'error' | 'info'; text: string } | null>(null)
  useEffect(() => {
    backend.listCompanies().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: COMPANIES_NOT_READY }))).catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  }, [])
  const found = useMemo(() => (data ? searchCompanies(data.companies, data.fields, q, field) : []), [data, q, field])
  if (msg) return <Alert kind={msg.kind}>{msg.text}</Alert>
  if (!data) return <p className="text-slate-500">Loading…</p>
  if (!data.companies.length) return <Card><p className="text-slate-600">No companies yet. <a href="#companies/mine" className="font-semibold text-brand-700 underline">List yours</a> to be the first.</p></Card>
  const box = 'w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm'
  return (
    <>
      <div className="grid gap-3 sm:grid-cols-[2fr_1fr]">
        <div className="space-y-1">
          <label htmlFor="company-search" className="block text-sm font-medium text-slate-700">Profession, service or name</label>
          <input id="company-search" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="For example: lawyer, renovation, catering" className={box} />
        </div>
        <div className="space-y-1">
          <label htmlFor="company-field" className="block text-sm font-medium text-slate-700">Type of business</label>
          <select id="company-field" value={field} onChange={(e) => setField(e.target.value)} className={box}>
            <option value="">All types ({data.companies.length})</option>
            {fieldCounts(data.companies, data.fields).map((f) => <option key={f.key} value={f.key}>{f.label} ({f.count})</option>)}
          </select>
        </div>
      </div>
      <p role="status" className="text-sm text-slate-500">
        {found.length ? `${found.length} ${found.length === 1 ? 'company' : 'companies'}` : 'No company matches. Try another word, or all types.'}
      </p>
      <ul className="grid gap-4 md:grid-cols-2">
        {found.map((c) => (
          <li key={c.id}>
            <a href={`#companies/${c.id}`} className="block h-full rounded-2xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600">
              <Card className="flex h-full flex-col gap-2 !p-5 transition hover:border-brand-600">
                <h2 className="text-lg font-semibold break-words text-brand-900">{c.name}{c.mine && <span className="ml-2 text-xs font-medium text-slate-500">(yours)</span>}</h2>
                <FieldTags keys={c.fields} fields={data.fields} />
                <p className="line-clamp-2 text-sm font-medium break-words text-slate-800">{c.services.map((s) => s.name).join(', ')}</p>
                <p className="line-clamp-2 text-sm break-words text-slate-600">{c.about}</p>
                {c.area && <p className="mt-auto text-xs text-slate-500">{c.area}</p>}
              </Card>
            </a>
          </li>
        ))}
      </ul>
    </>
  )
}

export function FieldTags({ keys, fields }: { keys: string[]; fields: CompanyField[] }) {
  return (
    <span className="flex flex-wrap gap-1.5">
      {fieldLabels(keys, fields).map((l) => <span key={l} className="rounded-full bg-brand-50 px-2.5 py-0.5 text-xs font-semibold text-brand-700">{l}</span>)}
    </span>
  )
}

function OneCompany({ id, me }: { id: string; me: Profile }) {
  const [data, setData] = useState<{ fields: CompanyField[]; company: OpenedCompany } | null>(null)
  const [err, setErr] = useState('')
  useEffect(() => { backend.openCompany(id).then(setData).catch((e) => setErr((e as Error).message)) }, [id])
  return (
    <div className="space-y-4">
      <a href="#companies" className={link}>‹ All companies</a>
      {err && <Alert kind="error">{err}</Alert>}
      {!data && !err && <p className="text-slate-500">Loading…</p>}
      {data?.company.mine && <Alert kind="info">This is your company, as members see it. <a href="#companies/mine" className="font-semibold underline">Change it</a></Alert>}
      {data && <Card><CompanyView c={data.company} fields={data.fields} heading={(t) => <h1 className="text-2xl font-bold break-words">{t}</h1>} /></Card>}
      {data && <AskIntroduction me={me} company={data.company} />}
    </div>
  )
}

/** Everything about one company, the same for members and for the person who checks it. */
export function CompanyView({ c, fields, heading }: { c: CompanyContent; fields: CompanyField[]; heading: (name: string) => ReactNode }) {
  const ways = contactWays(c)
  const h = 'text-sm font-semibold text-slate-900'
  return (
    <div className="space-y-5">
      <div className="space-y-2">
        {heading(c.name)}
        <FieldTags keys={c.fields} fields={fields} />
        {c.area && <p className="text-sm text-slate-600">Works in: {c.area}</p>}
      </div>
      <p className="whitespace-pre-line break-words text-slate-700">{c.about}</p>
      <div>
        <h3 className={h}>Services</h3>
        <ul className="mt-2 divide-y divide-slate-100 border-y border-slate-100">
          {c.services.map((s, i) => (
            <li key={i} className="py-2 break-words"><span className="font-medium">{s.name}</span>{s.about && <span className="block text-sm text-slate-600">{s.about}</span>}</li>
          ))}
        </ul>
      </div>
      <div>
        <h3 className={h}>Contact{c.contact_name && `: ${c.contact_name}`}</h3>
        <ul className="mt-2 flex flex-wrap gap-2">
          {ways.map((w) => (
            <li key={w.kind} className="max-w-full">
              <a href={w.href} {...(w.kind === 'whatsapp' || w.kind === 'website' ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
                className={`block max-w-full rounded-lg px-4 py-2 text-sm font-semibold break-words transition focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${w.kind === 'whatsapp' ? 'bg-[#12703a] text-white hover:bg-[#0e5a2e]' : 'border border-slate-300 bg-white text-slate-700 hover:bg-slate-50'}`}>
                {w.label}<span className="block text-xs font-normal">{w.text}</span>
              </a>
            </li>
          ))}
        </ul>
        <p className="mt-3 text-xs text-slate-500">You deal with the company directly. The club doesn't take part in the sale or the payment.</p>
      </div>
    </div>
  )
}

/** A question that needs a sure yes, then runs. */
export function AskButton({ children, ask, onYes, danger = false, disabled }: { children: ReactNode; ask: string; onYes: () => void; danger?: boolean; disabled?: boolean }) {
  return <Button type="button" variant="ghost" className={danger ? '!text-red-700' : ''} disabled={disabled} onClick={() => { if (window.confirm(ask)) onYes() }}>{children}</Button>
}

import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { backend } from '../data/backend'
import { COMPANY_LIMITS as MAX, companyProblems, emptyCompany, ownStatus, type CompanyContent, type CompanyField, type OwnCompany } from '../domain/companies'
import { AskButton, COMPANIES_NOT_READY } from './companies'
import { Alert, Button, Card, Field } from './kit'

type Msg = { kind: 'error' | 'success' | 'info'; text: string }
const tone = { good: 'bg-green-100 text-green-800', wait: 'bg-amber-100 text-amber-800', bad: 'bg-red-100 text-red-800' }

/** #companies/mine: what the member listed, where each stands, and the form. */
export function MyCompanies() {
  const [data, setData] = useState<{ fields: CompanyField[]; limit: number; companies: OwnCompany[] } | null>(null)
  const [editing, setEditing] = useState<'new' | OwnCompany | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [busy, setBusy] = useState(false)
  const load = () => backend.myCompanies().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: COMPANIES_NOT_READY })))
  useEffect(() => { load().catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [])

  async function act(fn: () => Promise<unknown>, done: string) {
    setMsg(null); setBusy(true)
    try { await fn(); await load(); setMsg({ kind: 'success', text: done }) }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    finally { setBusy(false) }
  }
  const open = (what: 'new' | OwnCompany) => { setMsg(null); setEditing(what); window.scrollTo(0, 0) }

  return (
    <div className="space-y-6">
      <div>
        <a href="#companies" className="text-sm font-semibold text-brand-700 underline">‹ All companies</a>
        <h1 className="mt-2 text-2xl font-bold">My companies</h1>
        <p className="mt-1 text-sm text-slate-600">List your company so other members can find it. Staff check it first.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && editing && (
        <CompanyForm key={editing === 'new' ? 'new' : editing.id} fields={data.fields} company={editing === 'new' ? null : editing} onCancel={() => setEditing(null)}
          onSaved={async (state) => {
            setEditing(null)
            await load().catch(() => {})
            setMsg({ kind: 'success', text: state === 'approved' ? 'Saved. Members see it now.' : 'Sent. Staff check it before members see the new words.' })
            window.scrollTo(0, 0)
          }} />
      )}
      {data && !editing && (
        <>
          <ul className="space-y-4">
            {data.companies.map((c) => {
              const s = ownStatus(c)
              return (
                <li key={c.id}>
                  <Card className="space-y-3 !p-5">
                    <div className="flex flex-wrap items-center gap-2">
                      <h2 className="text-lg font-semibold break-words">{(c.draft ?? c.live)!.name}</h2>
                      <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${tone[s.tone]}`}>{s.tag}</span>
                    </div>
                    <p className="text-sm break-words text-slate-600">{s.text}</p>
                    <div className="flex flex-wrap gap-2">
                      <Button type="button" disabled={busy} onClick={() => open(c)}>Change</Button>
                      {c.live && !c.hidden && <a href={`#companies/${c.id}`} className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50">See it as members do</a>}
                      {c.live && c.draft && <AskButton disabled={busy} ask="Drop your change and keep the version members see now?" onYes={() => act(() => backend.saveCompany(c.id, c.live!), 'Your change is dropped.')}>Drop my change</AskButton>}
                      <Button type="button" variant="ghost" disabled={busy} onClick={() => act(() => backend.showCompany(c.id, c.hidden), c.hidden ? 'It is no longer hidden.' : 'Hidden. Members can’t see it.')}>{c.hidden ? 'Show again' : 'Hide'}</Button>
                      <AskButton danger disabled={busy} ask={`Delete ${(c.draft ?? c.live)!.name} from the list? It can't be brought back.`} onYes={() => act(() => backend.deleteCompany(c.id), 'Deleted.')}>Delete</AskButton>
                    </div>
                  </Card>
                </li>
              )
            })}
          </ul>
          {data.companies.length < data.limit
            ? <Button type="button" onClick={() => open('new')}>{data.companies.length ? 'Add another company' : 'List my company'}</Button>
            : <p className="text-sm text-slate-600">You can list up to {data.limit} companies.</p>}
        </>
      )}
    </div>
  )
}

function CompanyForm({ company, fields, onCancel, onSaved }: { company: OwnCompany | null; fields: CompanyField[]; onCancel: () => void; onSaved: (state: string) => void }) {
  const [d, setD] = useState<CompanyContent>(() => ({ ...emptyCompany(), ...(company?.draft ?? company?.live) }))
  const [errs, setErrs] = useState<Record<string, string>>({})
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const text = (k: Exclude<keyof CompanyContent, 'fields' | 'services'>) => ({ id: `company-${k}`, value: d[k] ?? '', error: errs[k], onChange: (e: { target: { value: string } }) => setD({ ...d, [k]: e.target.value }) })
  const setService = (i: number, v: Partial<CompanyContent['services'][number]>) => setD({ ...d, services: d.services.map((s, j) => (j === i ? { ...s, ...v } : s)) })
  const flip = (k: string) => setD({ ...d, fields: d.fields.includes(k) ? d.fields.filter((x) => x !== k) : [...d.fields, k] })

  async function submit(e: FormEvent) {
    e.preventDefault(); setErr('')
    const v = companyProblems(d)
    setErrs(v)
    if (Object.keys(v).length) { setErr('Please mend the boxes marked in red.'); return }
    setBusy(true)
    try { onSaved(await backend.saveCompany(company?.id ?? null, d)) }
    catch (x) { setErr((x as Error).message); setBusy(false) }
  }
  const box = (bad?: string) => `w-full rounded-lg border px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm ${bad ? 'border-red-400' : 'border-slate-300'}`
  const hint = (id: string, bad: string | undefined, help: ReactNode) => <p id={id} className={`text-xs ${bad ? 'text-red-600' : 'text-slate-500'}`}>{bad ?? help}</p>

  return (
    <Card>
      <h2 className="text-lg font-semibold">{company ? 'Change your company' : 'List your company'}</h2>
      {company?.note && <div className="mt-3"><Alert kind="error">Staff wrote: “{company.note}”</Alert></div>}
      {company?.live && <p className="mt-2 text-sm text-slate-600">Members keep seeing the approved version until staff check your new words. A phone, WhatsApp or email you change works at once, and so does removing a contact detail.</p>}
      <form onSubmit={submit} className="mt-5 space-y-6" noValidate>
        <Field label="Company name" maxLength={MAX.name} {...text('name')} />
        <fieldset aria-describedby="company-fields-help">
          <legend className="text-sm font-medium text-slate-700">Type of business</legend>
          {hint('company-fields-help', errs.fields, `Members look here first. Choose up to ${MAX.fields}.`)}
          <div className="mt-2 grid gap-x-4 gap-y-1 text-sm sm:grid-cols-2 lg:grid-cols-3">
            {fields.map((f) => (
              <label key={f.key} className="flex min-h-9 items-center gap-2">
                <input type="checkbox" checked={d.fields.includes(f.key)} disabled={!d.fields.includes(f.key) && d.fields.length >= MAX.fields} onChange={() => flip(f.key)} className="size-4 accent-brand-600" />
                {f.label}
              </label>
            ))}
          </div>
        </fieldset>
        <div className="space-y-1">
          <label htmlFor="company-about" className="block text-sm font-medium text-slate-700">What the company does</label>
          <textarea id="company-about" rows={4} maxLength={MAX.about} value={d.about} onChange={(e) => setD({ ...d, about: e.target.value })} aria-invalid={!!errs.about} aria-describedby="company-about-help" className={box(errs.about)} />
          {hint('company-about-help', errs.about, `${d.about.length.toLocaleString('en')} of ${MAX.about.toLocaleString('en')} characters`)}
        </div>
        <fieldset className="space-y-3" aria-describedby="company-services-help">
          <legend className="text-sm font-medium text-slate-700">Services</legend>
          {hint('company-services-help', errs.services, `What a member can ask you for. Up to ${MAX.services}.`)}
          {d.services.map((s, i) => (
            <div key={i} className="grid gap-2 rounded-lg bg-slate-50 p-3 sm:grid-cols-[1fr_1.5fr_auto]">
              <input aria-label={`Service ${i + 1}`} placeholder="Service" maxLength={MAX.service} value={s.name} onChange={(e) => setService(i, { name: e.target.value })} className={`${box()} bg-white`} />
              <input aria-label={`About service ${i + 1}, optional`} placeholder="A few words, optional" maxLength={MAX.serviceAbout} value={s.about ?? ''} onChange={(e) => setService(i, { about: e.target.value })} className={`${box()} bg-white`} />
              <Button type="button" variant="ghost" aria-label={`Remove service ${i + 1}`} disabled={d.services.length === 1} onClick={() => setD({ ...d, services: d.services.filter((_, j) => j !== i) })}>Remove</Button>
            </div>
          ))}
          {d.services.length < MAX.services && <Button type="button" variant="ghost" onClick={() => setD({ ...d, services: [...d.services, { name: '' }] })}>+ Add a service</Button>}
        </fieldset>
        <Field label="Where you work, optional" placeholder="Singapore and Johor" maxLength={MAX.area} {...text('area')} />
        <fieldset className="space-y-4 rounded-xl border border-slate-200 p-4" aria-describedby="company-contact-help">
          <legend className="px-1 text-sm font-medium text-slate-700">Contact details</legend>
          {hint('company-contact-help', errs.contact, 'Members see exactly what you fill in here. Leave a box empty to keep it private. Your member name, phone and email are never shown by themselves.')}
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="WhatsApp" type="tel" placeholder="+65 8123 4567" maxLength={30} {...text('whatsapp')} />
            <Field label="Phone" type="tel" placeholder="+65 6123 4567" maxLength={30} {...text('phone')} />
            <Field label="Email" type="email" maxLength={254} {...text('email')} />
            <Field label="Website" type="url" placeholder="www.example.com" maxLength={200} {...text('website')} />
            <Field label="Contact person" maxLength={MAX.person} {...text('contact_name')} />
          </div>
        </fieldset>
        {err && <Alert kind="error">{err}</Alert>}
        <div className="flex flex-wrap gap-3">
          <Button type="submit" disabled={busy}>{busy ? 'Saving…' : company?.live ? 'Save' : 'Send for a check'}</Button>
          <Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button>
        </div>
      </form>
    </Card>
  )
}

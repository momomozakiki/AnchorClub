import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { searchCompanies, type CompanyField, type ListedCompany } from '../domain/companies'
import { opensIntroductions, seesCompanies } from '../domain/features'
import { contactProblem, INTRO_LIMITS as MAX, introductionWords, personWays, startContact, whyProblem, type Business, type Contact, type Introduction, type IntroductionsHome, type Me, type Who } from '../domain/introductions'
import { newsDate } from '../domain/news'
import { can } from '../domain/permissions'
import { RequestKeys } from '../domain/requestKey'
import { dayText } from '../domain/rewards'
import { BUSINESS_NOT_READY, BusinessTabs, inputClass, linkClass, toneClass, type Msg } from './businessTabs'
import { AskButton } from './companies'
import { StaffIntroductions } from './introductionsStaff'
import { Alert, Button, Card, Field } from './kit'

// Kept while the site is open, so sending again after a lost answer is still the same introduction.
const keys = new RequestKeys()

/** #introductions and the pages under it: this member's, a new one, asking a company's owner, and the staff's list. */
export function IntroductionsPage({ me, path, business, onChanged }: { me: Profile; path: string; business?: Business; onChanged: () => void }) {
  const [, , part = '', id = ''] = path.split('/')
  const [data, setData] = useState<IntroductionsHome | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const load = useCallback(() => backend.myIntroductions().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: BUSINESS_NOT_READY }))), [])
  // Asked again on every page, because the other member may have answered.
  useEffect(() => { load().catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [load, path])

  if (part === 'all') return can(me, 'introductions.manage') ? <StaffIntroductions me={me} /> : <p>You don't have permission to open this page.</p>
  const done = async (text: string) => {
    window.location.hash = 'introductions'
    await load().catch(() => {})
    setMsg({ kind: 'success', text }); onChanged()
  }
  if (part === 'new' || part === 'ask') return can(me, 'introductions.use')
    ? <NewIntroduction key={id} me={me} company={part === 'ask' ? id : ''} onDone={done} />
    : <Alert kind="info">Introductions are turned off for now.</Alert>

  async function act(fn: () => Promise<string>) {
    setMsg(null)
    try { const said = await fn(); setMsg({ kind: 'success', text: said }) } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    await load().catch(() => {}); onChanged(); window.scrollTo(0, 0)
  }
  const current = data?.list.filter((i) => i.state !== 'over') ?? [], past = data?.list.filter((i) => i.state === 'over') ?? []
  return (
    <div className="space-y-6">
      <BusinessTabs me={me} business={business} on="introductions" />
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold">Introductions</h1>
          <p className="mt-1 text-sm text-slate-600">Bring two members together. They get each other's contact details only after both say yes.</p>
        </div>
        {can(me, 'introductions.manage') && <a href="#introductions/all" className={linkClass}>All introductions</a>}
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && (
        <>
          {data.can_start ? <a href="#introductions/new" className="inline-block rounded-lg bg-brand-600 px-4 py-2 text-sm font-medium text-white hover:bg-brand-700">Introduce two members</a>
            : <Alert kind="info">Introductions are turned off for now. Those you have stay here.</Alert>}
          {!data.list.length && <Card><p className="text-slate-600">None yet. Introduce two members who should know each other{seesCompanies(me) && <>, or open a <a href="#companies" className={linkClass}>company</a> and ask for an introduction to its owner</>}.</p></Card>}
          <ul className="space-y-4">{current.map((i) => <li key={i.id}><OneIntroduction me={me} i={i} canAnswer={data.can_start} act={act} /></li>)}</ul>
          {past.length > 0 && (
            <details>
              <summary className="cursor-pointer text-sm font-semibold text-slate-700">Earlier ({past.length})</summary>
              <ul className="mt-3 space-y-4">{past.map((i) => <li key={i.id}><OneIntroduction me={me} i={i} canAnswer={data.can_start} act={act} /></li>)}</ul>
            </details>
          )}
        </>
      )}
    </div>
  )
}

function OneIntroduction({ me, i, canAnswer, act }: { me: Profile; i: Introduction; canAnswer: boolean; act: (fn: () => Promise<string>) => Promise<void> }) {
  const [open, setOpen] = useState<'yes' | 'details' | 'thank' | null>(null)
  const [busy, setBusy] = useState(false)
  const w = introductionWords(i)
  const run = async (fn: () => Promise<string>) => { setBusy(true); await act(fn); setBusy(false); setOpen(null) }
  const other = i.name ?? i.other
  return (
    <Card className="space-y-3 !p-5">
      <div className="flex flex-wrap items-center gap-2">
        <h2 className="text-lg font-semibold break-words">{w.title}</h2>
        <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${toneClass[w.tone]}`}>{w.tag}</span>
      </div>
      <p className="text-sm break-words text-slate-700">{w.text}{i.company_id && i.state !== 'over' && <> <a href={`#companies/${i.company_id}`} className="font-semibold text-brand-700 underline">See the company</a></>}</p>
      <p className="border-l-4 border-slate-200 pl-3 text-sm break-words whitespace-pre-line text-slate-600">{i.why}</p>
      {i.contact && <Ways c={i.contact} />}
      {i.thanks?.map((x, n) => <p key={n} className="text-sm break-words text-slate-700">💙 {x.who} said thank you{x.words && `: “${x.words}”`}</p>)}
      <p className="text-xs text-slate-500">{i.met_at ? `Introduced on ${newsDate(i.met_at)}` : `Started on ${newsDate(i.created_at)}`}{(i.state === 'answer' || i.state === 'waiting') && ` · open until ${dayText(i.answer_by)}`}</p>

      {(open === 'yes' || open === 'details') && (
        <ContactForm start={i.my_contact ?? startContact(me)} button={open === 'yes' ? 'Yes, introduce us' : 'Save'} busy={busy} onCancel={() => setOpen(null)}
          onSend={(c) => run(async () => (await backend.acceptIntroduction(i.id, c)) === 'met' ? (open === 'yes' ? `You are introduced. ${other}'s details are below.` : 'Saved. They see the new details now.') : `Thank you. You get ${other}'s details as soon as they say yes too.`)} />
      )}
      {open === 'thank' && <ThankForm busy={busy} onCancel={() => setOpen(null)} onSend={(words) => run(async () => { await backend.thankFor(i.id, words); return 'Your thank you is sent.' })} />}
      {!open && (
        <div className="flex flex-wrap gap-2">
          {i.state === 'answer' && <>
            {canAnswer ? <Button type="button" disabled={busy} onClick={() => setOpen('yes')}>Yes, introduce us</Button> : <p className="w-full text-sm text-slate-600">Introductions are turned off for now, so a yes has to wait.</p>}
            <AskButton disabled={busy} ask="Say no to this introduction? Nobody is told that it was you." onYes={() => run(async () => { await backend.closeIntroduction(i.id); return 'You said no. Nobody is told that it was you.' })}>No, thank you</AskButton>
          </>}
          {i.state === 'waiting' && <AskButton disabled={busy} ask="Take this back? Nobody gets any contact details." onYes={() => run(async () => { await backend.closeIntroduction(i.id); return 'Taken back. No contact details were shared.' })}>Take it back</AskButton>}
          {i.can_deal && <a href={`#deals/new/${i.id}`} className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50">Record a deal</a>}
          {i.can_thank && <Button type="button" variant="ghost" disabled={busy} onClick={() => setOpen('thank')}>Say thank you to {i.from}</Button>}
          {i.state === 'met' && i.other && <>
            {canAnswer && <Button type="button" variant="ghost" disabled={busy} onClick={() => setOpen('details')}>Change my details</Button>}
            <AskButton danger disabled={busy} ask={`Stop sharing? You and ${other} no longer see each other's contact details here. This can't be undone.`} onYes={() => run(async () => { await backend.closeIntroduction(i.id); return 'You no longer share contact details.' })}>Stop sharing</AskButton>
          </>}
        </div>
      )}
      {i.thanked && <p className="text-xs text-slate-500">You said thank you.</p>}
    </Card>
  )
}

export function Ways({ c }: { c: Contact }) {
  return (
    <ul className="flex flex-wrap gap-2">
      {personWays(c).map((w) => (
        <li key={w.kind} className="max-w-full">
          <a href={w.href} {...(w.kind === 'whatsapp' ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
            className={`block max-w-full rounded-lg px-4 py-2 text-sm font-semibold break-words transition focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${w.kind === 'whatsapp' ? 'bg-[#12703a] text-white hover:bg-[#0e5a2e]' : 'border border-slate-300 bg-white text-slate-700 hover:bg-slate-50'}`}>
            {w.label}<span className="block text-xs font-normal">{w.text}</span>
          </a>
        </li>
      ))}
    </ul>
  )
}

/** What this member shares. Starts from their own account, and they decide about each box. */
function ContactBoxes({ value, onChange }: { value: Contact; onChange: (c: Contact) => void }) {
  const box = (k: keyof Contact) => ({ id: `share-${k}`, value: value[k] ?? '', onChange: (e: { target: { value: string } }) => onChange({ ...value, [k]: e.target.value }) })
  return (
    <fieldset className="space-y-3 rounded-xl border border-slate-200 p-4">
      <legend className="px-1 text-sm font-medium text-slate-700">Your details for the other member</legend>
      <p className="text-xs text-slate-500">They get your name and exactly what is in these boxes, and only after both of you said yes. Empty a box to keep it private.</p>
      <div className="grid gap-4 sm:grid-cols-3">
        <Field label="Phone" type="tel" placeholder="+65 8123 4567" maxLength={30} {...box('phone')} />
        <Field label="WhatsApp" type="tel" placeholder="+65 8123 4567" maxLength={30} {...box('whatsapp')} />
        <Field label="Email" type="email" maxLength={254} {...box('email')} />
      </div>
    </fieldset>
  )
}

function ContactForm({ start, button, busy, onSend, onCancel }: { start: Contact; button: string; busy: boolean; onSend: (c: Contact) => void; onCancel: () => void }) {
  const [c, setC] = useState(start)
  const [err, setErr] = useState('')
  const send = (e: FormEvent) => { e.preventDefault(); const p = contactProblem(c); setErr(p ?? ''); if (!p) onSend(c) }
  return (
    <form onSubmit={send} noValidate className="space-y-3">
      <ContactBoxes value={c} onChange={setC} />
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : button}</Button><Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button></div>
    </form>
  )
}

function ThankForm({ busy, onSend, onCancel }: { busy: boolean; onSend: (words: string) => void; onCancel: () => void }) {
  const [words, setWords] = useState('')
  return (
    <form onSubmit={(e) => { e.preventDefault(); onSend(words) }} className="space-y-3">
      <label className="block text-sm font-medium text-slate-700">A few words, optional<input value={words} maxLength={MAX.thanks} onChange={(e) => setWords(e.target.value)} className={`${inputClass} mt-1`} /></label>
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>Say thank you</Button><Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button></div>
    </form>
  )
}

type Pick = { by: 'company' | 'card'; company: string; card: string; name: string }
const nobody = (company = ''): Pick => ({ by: 'company', company, card: '', name: '' })
const whoOf = (p: Pick): Who | null => (p.by === 'company' ? (p.company ? { company: p.company } : null) : p.card.trim() && p.name.trim() ? { card: p.card.trim(), name: p.name.trim() } : null)

/** Two others, or (from a company page) this member and that company's owner. */
function NewIntroduction({ me, company, onDone }: { me: Profile; company: string; onDone: (text: string) => Promise<void> }) {
  const [mode, setMode] = useState<'two' | 'me'>(company ? 'me' : 'two')
  const [list, setList] = useState<{ fields: CompanyField[]; companies: ListedCompany[] } | null>(null)
  const [a, setA] = useState(nobody()), [b, setB] = useState(nobody(company))
  const [why, setWhy] = useState('')
  const [contact, setContact] = useState(() => startContact(me))
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const byCompany = seesCompanies(me)
  useEffect(() => {
    if (!byCompany) { setA((x) => ({ ...x, by: 'card' })); setB((x) => ({ ...x, by: 'card' })); return }
    backend.listCompanies().then((d) => setList(d ?? { fields: [], companies: [] })).catch((e) => setErr((e as Error).message))
  }, [byCompany])
  const chosen = list?.companies.find((c) => c.id === company)

  async function send(e: FormEvent) {
    e.preventDefault()
    const one: Who | Me | null = mode === 'me' ? { me: true } : whoOf(a), two = whoOf(b)
    const problem = !one || !two ? 'Choose a company, or type the Card ID and the name.' : whyProblem(why) ?? (mode === 'me' ? contactProblem(contact) : null)
    if (problem || !one || !two) { setErr(problem ?? ''); return }
    setErr(''); setBusy(true)
    try {
      const share = mode === 'me' ? contact : null
      await keys.run([me.id, JSON.stringify([one, two, why, share])], (key) => backend.startIntroduction(one, two, why, share, key))
      await onDone(mode === 'me' ? 'Sent. You get each other’s details when they say yes.' : 'Sent. Both are asked now, and see your name and your words.')
    } catch (x) { setErr((x as Error).message); setBusy(false) }
  }
  return (
    <div className="space-y-6">
      <div>
        <a href="#introductions" className={linkClass}>‹ My introductions</a>
        <h1 className="mt-2 text-2xl font-bold">{company ? 'Ask for an introduction' : 'Introduce members'}</h1>
      </div>
      <Card>
        <form onSubmit={send} noValidate className="space-y-5">
          {!company && (
            <fieldset className="space-y-1 text-sm">
              <legend className="font-medium text-slate-700">Who</legend>
              {([['two', 'Two other members'], ['me', 'Me and another member']] as const).map(([k, text]) => (
                <label key={k} className="flex min-h-9 items-center gap-2"><input type="radio" name="who" checked={mode === k} onChange={() => setMode(k)} className="size-4 accent-brand-600" />{text}</label>
              ))}
            </fieldset>
          )}
          {mode === 'two' && <PickMember legend="First member" value={a} onChange={setA} list={list} byCompany={byCompany} />}
          {company ? <p className="text-sm text-slate-700">To the owner of <b className="break-words">{chosen?.name ?? (list ? 'this company, which isn’t listed any more' : '…')}</b>. They see your name and your words.</p>
            : <PickMember legend={mode === 'two' ? 'Second member' : 'The other member'} value={b} onChange={setB} list={list} byCompany={byCompany} />}
          <div className="space-y-1">
            <label htmlFor="intro-why" className="block text-sm font-medium text-slate-700">{mode === 'me' ? 'What is it about?' : 'Why should they meet?'}</label>
            <textarea id="intro-why" rows={3} maxLength={MAX.why} value={why} onChange={(e) => setWhy(e.target.value)} aria-describedby="intro-why-help" className={inputClass} />
            <p id="intro-why-help" className="text-xs text-slate-500">{mode === 'me' ? 'They read this before they answer.' : 'Both read this and your name before they answer.'} Leave out phone numbers and email addresses.</p>
          </div>
          {mode === 'me' && <ContactBoxes value={contact} onChange={setContact} />}
          {err && <Alert kind="error">{err}</Alert>}
          <Button type="submit" disabled={busy}>{busy ? 'Sending…' : mode === 'me' ? 'Ask' : 'Ask both'}</Button>
        </form>
      </Card>
    </div>
  )
}

function PickMember({ legend, value, onChange, list, byCompany }: { legend: string; value: Pick; onChange: (p: Pick) => void; list: { fields: CompanyField[]; companies: ListedCompany[] } | null; byCompany: boolean }) {
  const [q, setQ] = useState('')
  const id = legend.replace(/\W/g, '').toLowerCase()
  const found = list ? searchCompanies(list.companies.filter((c) => !c.mine), list.fields, q) : []
  const picked = list?.companies.find((c) => c.id === value.company)
  return (
    <fieldset className="space-y-3 rounded-xl border border-slate-200 p-4">
      <legend className="px-1 text-sm font-medium text-slate-700">{legend}</legend>
      {byCompany && (
        <div className="flex flex-wrap gap-x-5 text-sm">
          {([['company', 'By company'], ['card', 'By Card ID']] as const).map(([k, text]) => (
            <label key={k} className="flex min-h-9 items-center gap-2"><input type="radio" name={`${id}-by`} checked={value.by === k} onChange={() => onChange({ ...value, by: k })} className="size-4 accent-brand-600" />{text}</label>
          ))}
        </div>
      )}
      {value.by === 'company' ? (
        <div className="grid gap-3 sm:grid-cols-2">
          <input type="search" aria-label={`${legend}: find a company`} placeholder="Find: name, profession or service" value={q} onChange={(e) => setQ(e.target.value)} className={inputClass} />
          <select aria-label={`${legend}: company`} value={value.company} onChange={(e) => onChange({ ...value, company: e.target.value })} className={inputClass}>
            <option value="">{list ? (found.length ? `Choose (${found.length})` : 'No company matches') : 'Loading…'}</option>
            {picked && !found.includes(picked) && <option value={picked.id}>{picked.name}</option>}
            {found.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </div>
      ) : (
        <div className="grid gap-4 sm:grid-cols-2">
          <Field id={`${id}-card`} label="Card ID No." inputMode="numeric" maxLength={12} placeholder="00000012" value={value.card} onChange={(e) => onChange({ ...value, card: e.target.value })} />
          <Field id={`${id}-name`} label="Name, as on their Earth Card" maxLength={100} value={value.name} onChange={(e) => onChange({ ...value, name: e.target.value })} />
        </div>
      )}
    </fieldset>
  )
}

/** On a company page: the way to its owner. */
export function AskIntroduction({ me, company }: { me: Profile; company: { id: string; mine: boolean } }) {
  if (company.mine || !can(me, 'introductions.use') || !opensIntroductions(me)) return null
  return (
    <Card className="flex flex-wrap items-center justify-between gap-3 !p-5">
      <p className="min-w-0 flex-1 basis-64 text-sm text-slate-600">Want to meet the owner in person? Ask for an introduction. You get each other's details when they say yes.</p>
      <a href={`#introductions/ask/${company.id}`} className="rounded-lg bg-brand-600 px-4 py-2 text-sm font-medium text-white hover:bg-brand-700">Ask for an introduction</a>
    </Card>
  )
}

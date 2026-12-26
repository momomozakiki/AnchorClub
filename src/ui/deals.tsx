import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { dealNo, dealProblems, dealWords, INTRO_LIMITS as MAX, moneyText, stepTerms, stepWords, type Business, type Currency, type Deal, type DealContent, type DealsHome, type DealStep } from '../domain/introductions'
import { newsDate } from '../domain/news'
import { can } from '../domain/permissions'
import { RequestKeys } from '../domain/requestKey'
import { dayText } from '../domain/rewards'
import { BUSINESS_NOT_READY, BusinessTabs, inputClass, linkClass, toneClass, type Msg } from './businessTabs'
import { AskButton } from './companies'
import { StaffDeals } from './dealsStaff'
import { Alert, Button, Card, Field } from './kit'

// Kept while the site is open, so saving again after a lost answer is still the same deal.
const keys = new RequestKeys()
export const saveNewDeal = (me: Profile, introductionId: string, c: DealContent) => keys.run([me.id, introductionId, JSON.stringify(c)], (key) => backend.saveDeal(null, introductionId, c, key))

/** #deals and the pages under it: this member's deals, a new one, and the staff's list. */
export function DealsPage({ me, path, business, onChanged }: { me: Profile; path: string; business?: Business; onChanged: () => void }) {
  const [, , part = '', id = ''] = path.split('/')
  const [data, setData] = useState<DealsHome | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [editing, setEditing] = useState<string | null>(null)
  const load = useCallback(() => backend.myDeals().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: BUSINESS_NOT_READY }))), [])
  useEffect(() => { load().catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [load, path])

  if (part === 'all') return can(me, 'deals.manage') ? <StaffDeals me={me} recordFor={id} /> : <p>You don't have permission to open this page.</p>
  async function act(fn: () => Promise<string>) {
    setMsg(null)
    try { const said = await fn(); setMsg({ kind: 'success', text: said }) } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    await load().catch(() => {}); onChanged(); window.scrollTo(0, 0)
  }
  const saved = async (text: string) => { setEditing(null); window.location.hash = 'deals'; await act(async () => text) }

  if (part === 'new' && data) return (
    <div className="space-y-6">
      <div><a href="#deals" className={linkClass}>‹ My deals</a><h1 className="mt-2 text-2xl font-bold">Record a deal</h1></div>
      {!data.can_record ? <Alert kind="info">Deal records are turned off for now.</Alert> : <NewDeal key={id} me={me} data={data} introductionId={id} onSaved={saved} />}
    </div>
  )
  return (
    <div className="space-y-6">
      <BusinessTabs me={me} business={business} on="deals" />
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold">Deals</h1>
          <p className="mt-1 text-sm text-slate-600">A record of what you agreed with a member you were introduced to. The club isn't part of the deal and takes no payment here.</p>
        </div>
        {can(me, 'deals.manage') && <a href="#deals/all" className={linkClass}>All deals</a>}
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && (
        <>
          {!data.can_record ? <Alert kind="info">Deal records are turned off for now. Those you have stay here.</Alert>
            : data.pairs.length > 0 && <a href="#deals/new" className="inline-block rounded-lg bg-brand-600 px-4 py-2 text-sm font-medium text-white hover:bg-brand-700">Record a deal</a>}
          {!data.deals.length && <Card><p className="text-slate-600">{data.pairs.length ? 'No deals yet.' : 'No deals yet. You can record one after you were introduced to a member.'}</p></Card>}
          <ul className="space-y-4">
            {data.deals.map((d) => (
              <li key={d.id}>{editing === d.id
                ? <Card className="!p-5"><h2 className="text-lg font-semibold">Correct {dealNo(d.no)}</h2>
                    <DealForm start={{ what: d.what, amount: d.amount, currency: d.currency, day: d.day, seller: d.i_sold ? 'me' : 'other' }} currencies={data.currencies} today={data.today} since={data.pairs.find((p) => p.introduction_id === d.introduction_id)?.since} parties={[['me', 'I do'], ['other', d.other]]} button="Save and ask again"
                      onCancel={() => setEditing(null)} onSave={async (c) => { await backend.saveDeal(d, d.introduction_id, c, crypto.randomUUID()); await saved(`Corrected. ${d.other} is asked to confirm it.`) }} /></Card>
                : <OneDeal d={d} act={act} onEdit={() => setEditing(d.id)} />}</li>
            ))}
          </ul>
        </>
      )}
    </div>
  )
}

function NewDeal({ me, data, introductionId, onSaved }: { me: Profile; data: DealsHome; introductionId: string; onSaved: (text: string) => Promise<void> }) {
  const [who, setWho] = useState(introductionId || (data.pairs.length === 1 ? data.pairs[0].introduction_id : ''))
  const pair = data.pairs.find((p) => p.introduction_id === who)
  return (
    <Card>
      <label className="block text-sm font-medium text-slate-700">With
        <select value={who} onChange={(e) => setWho(e.target.value)} className={`${inputClass} mt-1`}>
          <option value="">Choose a member you were introduced to</option>
          {data.pairs.map((p) => <option key={p.introduction_id} value={p.introduction_id}>{p.other} (introduced {dayText(p.since)})</option>)}
        </select>
      </label>
      {pair && <DealForm start={{ what: '', amount: '', currency: 'SGD', day: data.today, seller: '' }} currencies={data.currencies} today={data.today} since={pair.since} parties={[['me', 'I do'], ['other', pair.other]]} button="Record it"
        note={`${pair.other} is asked to confirm it. The club's staff who handle deals see it too, for the club's commission. Nobody else does, not even whoever introduced you.`}
        onSave={async (c) => { await saveNewDeal(me, who, c); await onSaved(`Recorded. ${pair.other} is asked to confirm it.`) }} />}
    </Card>
  )
}

/** What, how much, when and who provides it. parties: the two to choose from as the one who is paid. */
export function DealForm({ start, currencies, today, since, parties, button, note, reason, onSave, onCancel }: {
  start: DealContent; currencies: Currency[]; today: string; since?: string; parties: [DealContent['seller'], string][]; button: string; note?: string; reason?: boolean
  onSave: (c: DealContent) => Promise<void>; onCancel?: () => void
}) {
  const [d, setD] = useState<DealContent>(reason ? { ...start, reason: '' } : start)
  const [errs, setErrs] = useState<Record<string, string>>({})
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const box = (k: 'what' | 'amount' | 'day') => ({ id: `deal-${k}`, value: d[k], error: errs[k], onChange: (e: { target: { value: string } }) => setD({ ...d, [k]: e.target.value }) })
  async function send(e: FormEvent) {
    e.preventDefault(); setErr('')
    const v = dealProblems(d, currencies, today, since)
    setErrs(v)
    if (Object.keys(v).length) return
    setBusy(true)
    try { await onSave(d) } catch (x) { setErr((x as Error).message); setBusy(false) }
  }
  return (
    <form onSubmit={send} noValidate className="mt-5 space-y-5">
      <Field label="What it is for" placeholder="Office renovation" maxLength={MAX.what} {...box('what')} />
      <div className="grid gap-4 sm:grid-cols-[1fr_1.5fr_1fr]">
        <label className="block text-sm font-medium text-slate-700">Currency
          <select value={d.currency} onChange={(e) => setD({ ...d, currency: e.target.value })} className={`${inputClass} mt-1`}>{currencies.map((c) => <option key={c.code} value={c.code}>{c.code}, {c.label}</option>)}</select>
        </label>
        <Field label="Amount" inputMode="decimal" autoComplete="off" placeholder="12,500.00" maxLength={24} {...box('amount')} />
        <Field label="Day agreed" type="date" max={today} min={since} {...box('day')} />
      </div>
      <fieldset className="text-sm">
        <legend className="font-medium text-slate-700">Who provides it and gets paid?</legend>
        {parties.map(([k, text]) => <label key={String(k)} className="flex min-h-9 items-center gap-2 break-words"><input type="radio" name="deal-seller" checked={d.seller === k} onChange={() => setD({ ...d, seller: k })} className="size-4 accent-brand-600" />{text}</label>)}
        {errs.seller && <p className="text-xs text-red-600">{errs.seller}</p>}
      </fieldset>
      {reason && <div><label className="block text-sm font-medium text-slate-700">Why do you correct it? Both members can read it.<input value={d.reason ?? ''} maxLength={MAX.reason} onChange={(e) => setD({ ...d, reason: e.target.value })} className={`${inputClass} mt-1`} /></label>{errs.reason && <p className="text-xs text-red-600">{errs.reason}</p>}</div>}
      {note && <p className="text-xs text-slate-500">{note}</p>}
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : button}</Button>{onCancel && <Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button>}</div>
    </form>
  )
}

function OneDeal({ d, act, onEdit }: { d: Deal; act: (fn: () => Promise<string>) => Promise<void>; onEdit: () => void }) {
  const [wrong, setWrong] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const w = dealWords(d)
  const run = async (decision: 'confirm' | 'wrong' | 'cancel', reason: string, said: string) => { setBusy(true); await act(async () => { await backend.answerDeal(d.id, d.rev, decision, reason); return said }); setBusy(false); setWrong(null) }
  return (
    <Card className="space-y-3 !p-5">
      <div className="flex flex-wrap items-center gap-2"><h2 className="text-lg font-semibold break-words">{d.what}</h2><span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${toneClass[w.tone]}`}>{w.tag}</span></div>
      <p className="text-xl font-bold break-all">{moneyText(d.amount, d.currency)}</p>
      <p className="text-sm break-words text-slate-600">{d.i_sold ? `You provide it to ${d.other}, who pays you.` : `${d.other} provides it, and you pay them.`} Agreed on {dayText(d.day)}. {dealNo(d.no)}</p>
      <p className="text-sm break-words text-slate-700">{w.text}</p>
      {wrong !== null ? (
        <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); run('wrong', wrong, `${d.other} and the club can read what is wrong.`) }}>
          <label className="block text-sm font-medium">What is wrong? {d.other} and the club can read it.<input autoFocus value={wrong} maxLength={MAX.reason} onChange={(e) => setWrong(e.target.value)} className={`${inputClass} mt-1`} /></label>
          <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy || wrong.trim().length < 3}>Send</Button><Button type="button" variant="ghost" disabled={busy} onClick={() => setWrong(null)}>Back</Button></div>
        </form>
      ) : !d.locked && (
        <div className="flex flex-wrap gap-2">
          {(d.state === 'confirm' || d.said_wrong) && <Button type="button" disabled={busy} onClick={() => run('confirm', '', 'Confirmed.')}>Yes, this is right</Button>}
          {d.state === 'confirm' && <Button type="button" variant="ghost" disabled={busy} onClick={() => setWrong('')}>Something is wrong</Button>}
          <Button type="button" variant="ghost" disabled={busy} onClick={onEdit}>Correct it</Button>
          {d.can_cancel && <AskButton danger disabled={busy} ask="Cancel this record? It no longer counts, and this can't be undone." onYes={() => run('cancel', '', 'Cancelled.')}>Cancel the record</AskButton>}
        </div>
      )}
      {d.state === 'confirmed' && <p className="text-xs text-slate-500">Something not right? Please ask the club to correct it.</p>}
      <Steps steps={d.history} who={{ me: 'You', other: d.other, club: 'The club' }} />
    </Card>
  )
}

/** Every version and every step, oldest first. */
export function Steps({ steps, who = {} }: { steps: DealStep[]; who?: Record<string, string> }) {
  return (
    <details className="text-xs text-slate-500">
      <summary className="cursor-pointer">What happened</summary>
      <ul className="mt-1 space-y-0.5">{steps.map((s, i) => <li key={i} className="break-words">{newsDate(s.at)}: {who[s.by] ?? s.by} {stepWords(s.action)}{stepTerms(s) && `: ${stepTerms(s)}`}{s.note && ` (“${s.note}”)`}</li>)}</ul>
    </details>
  )
}

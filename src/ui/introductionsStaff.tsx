import { useEffect, useState } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { INTRO_LIMITS, type StaffIntroduction, type StaffIntroductions as Data } from '../domain/introductions'
import { newsDate } from '../domain/news'
import { can } from '../domain/permissions'
import { dayText } from '../domain/rewards'
import { BUSINESS_NOT_READY, inputClass, linkClass, toneClass, type Msg } from './businessTabs'
import { Alert, Button, Card } from './kit'

const how = (i: StaffIntroduction): string => ({ no: `${i.over_by} said no`, no_answer: 'no answer in time', withdrawn: `taken back by ${i.over_by}`, ended: `${i.over_by} stopped sharing`, stopped: `stopped by ${i.over_by}` })[i.how ?? 'no_answer']

/** #introductions/all: who brought whom together. Never the contact details the two shared. */
export function StaffIntroductions({ me }: { me: Profile }) {
  const [data, setData] = useState<Data | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [find, setFind] = useState('')
  const load = (words: string) => backend.allIntroductions(words).then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: BUSINESS_NOT_READY })))
  useEffect(() => { load('').catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [])

  async function stop(i: StaffIntroduction, reason: string) {
    setMsg(null)
    try { await backend.closeIntroduction(i.id, reason); setMsg({ kind: 'success', text: 'Stopped. Both can read your reason, and contact details are no longer shared.' }) }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    await load(find).catch(() => {}); window.scrollTo(0, 0)
  }
  return (
    <div className="space-y-6">
      <div>
        <a href="#introductions" className={linkClass}>‹ My introductions</a>
        <h1 className="mt-2 text-2xl font-bold">All introductions</h1>
        <p className="mt-1 text-sm text-slate-600">Who brought whom together. What the two share with each other isn't shown here.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && (
        <>
          <dl className="grid max-w-md grid-cols-3 gap-3 text-center">
            {([['Introduced', data.counts.met], ['Waiting', data.counts.open], ['Didn’t go ahead', data.counts.over]] as const).map(([k, n]) => <Card key={k} className="!p-3"><dt className="text-xs text-slate-500">{k}</dt><dd className="text-xl font-bold">{n}</dd></Card>)}
          </dl>
          <form onSubmit={(e) => { e.preventDefault(); load(find).catch((x) => setMsg({ kind: 'error', text: (x as Error).message })) }} className="flex max-w-xl gap-2">
            <input type="search" aria-label="Find an introduction" placeholder="Name, Card ID or company" value={find} onChange={(e) => setFind(e.target.value)} maxLength={80} className={inputClass} />
            <Button type="submit" variant="ghost">Find</Button>
          </form>
          {!data.list.length && <p className="text-sm text-slate-600">{find ? 'Nothing found.' : 'No introductions yet.'}</p>}
          <ul className="space-y-4">{data.list.map((i) => <li key={i.id}><One i={i} records={can(me, 'deals.manage')} onStop={stop} /></li>)}</ul>
        </>
      )}
    </div>
  )
}

function One({ i, records, onStop }: { i: StaffIntroduction; records: boolean; onStop: (i: StaffIntroduction, reason: string) => Promise<void> }) {
  const [reason, setReason] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  return (
    <Card className="space-y-2 !p-5">
      <div className="flex flex-wrap items-center gap-2">
        <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${toneClass[i.state === 'met' ? 'good' : i.state === 'open' ? 'wait' : 'off']}`}>{i.state === 'met' ? 'Introduced' : i.state === 'open' ? 'Waiting' : i.met_at ? 'Ended' : 'Didn’t go ahead'}</span>
        <span className="text-xs text-slate-500">{newsDate(i.created_at)}{i.state === 'open' && ` · open until ${dayText(i.answer_by)}`}</span>
      </div>
      <ul className="text-sm">
        {i.sides.map((s, n) => (
          <li key={n} className="break-words"><b className="text-slate-800">{s.who}</b>{s.me && ' (you)'}<span className="text-slate-600">{s.label && !s.who?.startsWith(s.label) && ` · chosen as ${s.label}`}{s.label && ` · ${s.answer ? `said ${s.answer}` : 'hasn’t answered'}`}{s.thanked && ' · said thank you'}</span></li>
        ))}
      </ul>
      <p className="text-sm break-words text-slate-600">{i.kind === 'asked' ? 'Asked by ' : i.kind === 'club' ? 'For the club, by ' : 'Introduced by '}{i.by}: <span className="whitespace-pre-line">“{i.why}”</span></p>
      {i.state === 'over' && <p className="text-sm break-words text-slate-600">Over: {how(i)}{i.note && `. Reason: ${i.note}`}</p>}
      {i.state !== 'over' && reason === null && <button type="button" className="text-sm font-medium text-red-700 underline" onClick={() => setReason('')}>Stop this introduction</button>}
      {records && i.met_at && i.sides.every((s) => s.label) && <a href={`#deals/all/${i.id}`} className={`${linkClass} ml-4`}>Record a deal for them</a>}
      {reason !== null && (
        <form className="space-y-2 border-t border-slate-100 pt-3" onSubmit={async (e) => { e.preventDefault(); setBusy(true); await onStop(i, reason); setBusy(false); setReason(null) }}>
          <label className="block text-sm font-medium">Why? Both members can read it.<input autoFocus value={reason} maxLength={INTRO_LIMITS.reason} onChange={(e) => setReason(e.target.value)} className={`${inputClass} mt-1`} /></label>
          <div className="flex gap-2"><Button type="submit" disabled={busy || reason.trim().length < 3}>Stop it</Button><Button type="button" variant="ghost" disabled={busy} onClick={() => setReason(null)}>Cancel</Button></div>
        </form>
      )}
    </Card>
  )
}

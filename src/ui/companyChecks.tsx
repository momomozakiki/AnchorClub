import { useEffect, useState } from 'react'
import { backend } from '../data/backend'
import { changedParts, COMPANY_LIMITS, type CompanyField, type CompanyToCheck, type Decision } from '../domain/companies'
import { earthCardNo } from '../domain/membership'
import { newsDate } from '../domain/news'
import { COMPANIES_NOT_READY, CompanyView } from './companies'
import { Alert, Button, Card } from './kit'

const actionWords: Record<string, string> = { sent: 'sent a version', contact: 'changed the contact details', approved: 'approved it', returned: 'sent it back', taken_down: 'took it down', hidden: 'hid it', shown: 'showed it again' }

/** #companies/check: staff read what a member wrote and approve it, send it back or take it down. */
export function CompanyChecks() {
  const [data, setData] = useState<{ fields: CompanyField[]; companies: CompanyToCheck[] } | null>(null)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success' | 'info'; text: string } | null>(null)
  const load = () => backend.companiesToCheck().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: COMPANIES_NOT_READY })))
  useEffect(() => { load().catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [])

  async function decide(c: CompanyToCheck, decision: Decision, reason: string) {
    const name = (c.draft ?? c.live)!.name
    setMsg(null)
    try {
      await backend.checkCompany(c.id, c.rev, decision, reason)
      setMsg({ kind: 'success', text: decision === 'approve' ? `${name} is approved.${c.hidden ? ' Its owner has hidden it for now.' : ''}` : decision === 'return' ? `Sent back. The owner of ${name} sees your reason.` : `${name} is off the list. Its owner sees your reason.` })
    } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    await load().catch(() => {})
    window.scrollTo(0, 0)
  }

  const waiting = data?.companies.filter((c) => c.state === 'waiting') ?? []
  const rest = data?.companies.filter((c) => c.state !== 'waiting') ?? []
  return (
    <div className="space-y-6">
      <div>
        <a href="#companies" className="text-sm font-semibold text-brand-700 underline">‹ Member companies</a>
        <h1 className="mt-2 text-2xl font-bold">Check companies</h1>
        <p className="mt-1 text-sm text-slate-600">Members see a company only after you approve it. When you send one back, its owner reads your reason.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && (
        <>
          <section className="space-y-4">
            <h2 className="text-lg font-semibold">Waiting ({waiting.length})</h2>
            {!waiting.length && <p className="text-sm text-slate-600">Nothing to check.</p>}
            {waiting.map((c) => <Card key={c.id} className="!p-5"><OneCheck c={c} fields={data.fields} onDecide={decide} /></Card>)}
          </section>
          {rest.length > 0 && (
            <section className="space-y-3">
              <h2 className="text-lg font-semibold">Checked ({rest.length})</h2>
              {rest.map((c) => (
                <details key={c.id} className="rounded-2xl border border-slate-200 bg-white px-5 py-3">
                  <summary className="cursor-pointer py-1 text-sm"><span className="font-semibold">{(c.draft ?? c.live)!.name}</span>
                    <span className="text-slate-500"> · {!c.owner.approved ? 'off view: its owner isn’t an approved member' : c.hidden ? 'hidden by its owner' : c.state === 'returned' ? (c.live ? 'a change was sent back' : 'sent back') : 'on the list'}</span></summary>
                  <div className="pt-3 pb-2"><OneCheck c={c} fields={data.fields} onDecide={decide} /></div>
                </details>
              ))}
            </section>
          )}
        </>
      )}
    </div>
  )
}

function OneCheck({ c, fields, onDecide }: { c: CompanyToCheck; fields: CompanyField[]; onDecide: (c: CompanyToCheck, d: Decision, reason: string) => Promise<void> }) {
  const [asking, setAsking] = useState<'return' | 'take_down' | null>(null)
  const [reason, setReason] = useState('')
  const [busy, setBusy] = useState(false)
  const run = async (d: Decision) => { setBusy(true); await onDecide(c, d, reason); setBusy(false); setAsking(null); setReason('') }
  const changed = changedParts(c.live, c.draft)
  const o = c.owner
  return (
    <div className="space-y-4">
      <p className="text-sm break-words text-slate-600">
        From <b className="text-slate-800">{o.name}</b>{o.me && ' (you)'}{o.memberNo !== null && `, Card ID ${earthCardNo(o.memberNo)}`}{o.email && ` · ${o.email}`}{o.phone && ` · ${o.phone}`} · sent {newsDate(c.sentAt)}
      </p>
      {!o.approved && <Alert kind="info">Its owner isn't an approved member now, so nobody sees it.</Alert>}
      {changed.length > 0 && <Alert kind="info">Changed from the version members see: {changed.join(', ')}.</Alert>}
      {c.note && <Alert kind="error">Sent back with: “{c.note}”</Alert>}
      <CompanyView c={(c.draft ?? c.live)!} fields={fields} heading={(t) => <h3 className="text-xl font-bold break-words">{t}</h3>} />
      {asking ? (
        <form className="space-y-2 border-t border-slate-100 pt-4" onSubmit={(e) => { e.preventDefault(); run(asking) }}>
          <label htmlFor={`why-${c.id}`} className="block text-sm font-medium">{asking === 'return' ? 'What should the member change?' : 'Why are you taking it off the list?'}</label>
          <input id={`why-${c.id}`} autoFocus value={reason} maxLength={COMPANY_LIMITS.reason} onChange={(e) => setReason(e.target.value)} className="w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:text-sm" />
          <div className="flex flex-wrap gap-2">
            <Button type="submit" disabled={busy || reason.trim().length < 3}>{busy ? 'Saving…' : asking === 'return' ? 'Send back' : 'Take down'}</Button>
            <Button type="button" variant="ghost" disabled={busy} onClick={() => setAsking(null)}>Cancel</Button>
          </div>
        </form>
      ) : (
        <div className="flex flex-wrap gap-2 border-t border-slate-100 pt-4">
          {c.draft && <Button type="button" disabled={busy} onClick={() => run('approve')}>{busy ? 'Saving…' : 'Approve'}</Button>}
          {c.state === 'waiting' && <Button type="button" variant="ghost" disabled={busy} onClick={() => setAsking('return')}>Send back</Button>}
          {c.live && <Button type="button" variant="ghost" className="!text-red-700" disabled={busy} onClick={() => setAsking('take_down')}>Take down</Button>}
        </div>
      )}
      {c.history.length > 0 && (
        <details className="text-xs text-slate-500">
          <summary className="cursor-pointer">What happened</summary>
          <ul className="mt-1 space-y-0.5">{c.history.map((h, i) => <li key={i} className="break-words">{newsDate(h.at)}: {h.by ?? 'somebody'} {actionWords[h.action] ?? h.action}{h.note && `: ${h.note}`}</li>)}</ul>
        </details>
      )}
    </div>
  )
}

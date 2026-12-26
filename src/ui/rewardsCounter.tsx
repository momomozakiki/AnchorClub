import { useEffect, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import { formatPoints } from '../domain/membership'
import { dayText, REWARD_LIMITS, showCode, type Counter, type CounterClaim, type PartnerUse } from '../domain/rewards'
import { AskButton } from './companies'
import { Alert, Button, Card } from './kit'
import { ClaimTag } from './rewards'

const input = 'w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm'
const when = (iso: string | null) => (iso ? new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '')
const isFull = (c: CounterClaim | PartnerUse): c is CounterClaim => 'code' in c

/** #rewards/counter: read a member's code, see what it is, and confirm it once. Staff for everything; the owner of a
 *  partner company for its own offers. */
export function RewardsCounter({ as }: { as: Counter }) {
  const staff = as === 'staff'
  const [code, setCode] = useState('')
  const [found, setFound] = useState<CounterClaim | null>(null)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const [find, setFind] = useState('')
  const [list, setList] = useState<(CounterClaim | PartnerUse)[] | null>(null)
  const load = (words: string) => backend.recentClaims(words).then(setList).catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load('') }, [])

  async function act(fn: () => Promise<void>) {
    setMsg(null); setBusy(true)
    try { await fn() } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) } finally { setBusy(false) }
  }
  const look = (e: FormEvent) => {
    e.preventDefault()
    setFound(null)
    if (!code.trim()) { setMsg({ kind: 'error', text: 'Type the 8 characters under the member’s code.' }); return }
    act(async () => setFound(await backend.lookAtCode(code)))
  }
  const confirm = (c: CounterClaim) => act(async () => {
    try {
      await backend.confirmCode(c.code)
      setFound(null); setCode('')
      setMsg({ kind: 'success', text: `Confirmed: ${c.title}${c.who ? ` for ${c.who}` : ''}. Hand it over now. The code can't be used again.` })
    } catch (e) {
      // Shows how it stands now, also after a lost answer.
      setFound(await backend.lookAtCode(c.code).catch(() => c))
      throw e
    } finally { load(find) }
  })

  return (
    <div className="space-y-6">
      <div>
        <a href="#rewards" className="text-sm font-semibold text-brand-700 underline">‹ All rewards</a>
        <h1 className="mt-2 text-2xl font-bold">Confirm a code</h1>
        <p className="mt-1 text-sm text-slate-600">{staff ? 'Check the code, hand over the reward, then confirm it.' : 'Check a member’s code for one of your offers, then confirm it.'} The Android app can scan it too.</p>
      </div>
      <Card className="space-y-4">
        <form onSubmit={look} className="flex flex-wrap items-end gap-3">
          <label className="block min-w-0 flex-1 basis-56 text-sm font-medium text-slate-700">Code
            <input value={code} onChange={(e) => setCode(e.target.value)} autoCapitalize="characters" autoComplete="off" spellCheck={false} maxLength={20} placeholder="ABCD-EFGH" className={`${input} mt-1 font-mono uppercase`} />
          </label>
          <Button type="submit" disabled={busy}>Check the code</Button>
        </form>
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        {found && (
          <div className="space-y-3 border-t border-slate-100 pt-4" role="status">
            <div className="flex flex-wrap items-start justify-between gap-2"><h2 className="text-lg font-semibold break-words">{found.title}</h2><ClaimTag state={found.state} /></div>
            <dl className="grid gap-2 text-sm sm:grid-cols-2">
              <div><dt className="text-slate-500">From</dt><dd className="break-words">{found.partner ?? 'The club'}</dd></div>
              {found.who && <div><dt className="text-slate-500">Member</dt><dd className="break-words font-medium">{found.who}</dd></div>}
              <div><dt className="text-slate-500">Use it by</dt><dd>{dayText(found.use_by)}</dd></div>
              <div><dt className="text-slate-500">Points paid</dt><dd>{formatPoints(found.points)}</dd></div>
              {found.how_to_use && <div className="sm:col-span-2"><dt className="text-slate-500">How to use it</dt><dd className="break-words whitespace-pre-line">{found.how_to_use}</dd></div>}
            </dl>
            {found.why_not ? <Alert kind="error">{found.why_not}</Alert> : <Button type="button" disabled={busy} onClick={() => confirm(found)}>Confirm it is used</Button>}
          </div>
        )}
      </Card>
      <section className="space-y-3">
        <h2 className="text-lg font-semibold">{staff ? 'Newest swaps' : 'Used with you'}</h2>
        {staff && (
          <form onSubmit={(e) => { e.preventDefault(); load(find) }} className="flex max-w-xl gap-2">
            <input type="search" aria-label="Find a swap" placeholder="Name, Card ID, code or reward" value={find} onChange={(e) => setFind(e.target.value)} maxLength={80} className={input} />
            <Button type="submit" variant="ghost">Find</Button>
          </form>
        )}
        {list && !list.length && <p className="text-sm text-slate-500">Nothing here yet.</p>}
        <ul className="space-y-3">
          {list?.map((c) => (
            <li key={c.id}>
              <Card className="space-y-2 !p-4">
                <div className="flex flex-wrap items-start justify-between gap-2"><p className="min-w-0 font-semibold break-words">{c.title}</p><ClaimTag state={c.state} /></div>
                {isFull(c) ? (
                  <>
                    <p className="text-sm break-words text-slate-600">{c.who} · {c.partner ?? 'From the club'} · {formatPoints(c.points)} points</p>
                    <p className="text-xs break-words text-slate-500">
                      Swapped {when(c.swapped_at)} · <span className="font-mono">{showCode(c.code)}</span>
                      {c.state === 'used' && ` · used ${when(c.used_at)}${c.used_by ? `, confirmed by ${c.used_by}` : ''}`}
                      {c.state === 'cancelled' && ` · cancelled ${when(c.cancelled_at)}${c.cancelled_by ? ` by ${c.cancelled_by}` : ''}${c.note ? `: ${c.note}` : ''}`}
                      {(c.state === 'open' || c.state === 'ended') && ` · ${c.state === 'open' ? 'use by' : 'ended'} ${dayText(c.use_by)}`}
                    </p>
                    {c.state !== 'cancelled' && c.who !== 'Deleted account' && <CancelForm c={c} onDone={(text) => { setMsg({ kind: 'success', text }); setFound(null); load(find) }} />}
                  </>
                ) : <p className="text-sm text-slate-600">{formatPoints(c.points)} points · used {when(c.used_at)}</p>}
              </Card>
            </li>
          ))}
        </ul>
      </section>
    </div>
  )
}

/** Cancels somebody's swap and gives the points back, also one that ended or was marked as used by mistake. */
function CancelForm({ c, onDone }: { c: CounterClaim; onDone: (text: string) => void }) {
  const [open, setOpen] = useState(false)
  const [why, setWhy] = useState('')
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  if (!open) return <button type="button" className="text-sm font-medium text-brand-700 underline" onClick={() => setOpen(true)}>Cancel and give the points back</button>
  async function send() {
    if (why.trim().length < 3) { setErr('Say why. The member can read it.'); return }
    setBusy(true); setErr('')
    try { await backend.cancelReward(c.id, why.trim()); onDone(`Cancelled. ${c.who} has ${formatPoints(c.points)} points back.`) }
    catch (e) { setErr((e as Error).message); setBusy(false) }
  }
  return (
    <div className="space-y-2 border-t border-slate-100 pt-3">
      <label className="block text-sm font-medium text-slate-700">Why are you cancelling it? The member can read this.
        <input value={why} maxLength={REWARD_LIMITS.cancelReason} onChange={(e) => setWhy(e.target.value)} className={`${input} mt-1`} />
      </label>
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex flex-wrap gap-2">
        <AskButton danger disabled={busy} ask={`Cancel this and give ${formatPoints(c.points)} points back to ${c.who}?${c.state === 'used' ? ' It is marked as used, so do this only if that was a mistake.' : ''}`} onYes={send}>Cancel it</AskButton>
        <Button type="button" variant="ghost" disabled={busy} onClick={() => setOpen(false)}>Keep it</Button>
      </div>
    </div>
  )
}

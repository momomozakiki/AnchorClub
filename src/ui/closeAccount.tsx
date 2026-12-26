import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { config } from '../config'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { CLOSE_DAYS, inTheWay, typedCard, type Closed, type Closing, type MyClosing } from '../domain/closeAccount'
import { newsDate } from '../domain/news'
import { whatsappLink } from '../domain/whatsapp'
import { Alert, Button, Card, Field } from './kit'

const cardNo = (n: number) => String(n).padStart(8, '0')

/** #delete-account: everybody may open it, also without an account (Google Play asks for such a page). */
export function DeleteAccountPage({ me, waNumber }: { me: Profile | null; waNumber: string }) {
  const [mine, setMine] = useState<MyClosing | null>()
  const [note, setNote] = useState('')
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const id = me?.id
  const load = useCallback(async () => { try { setMine(id ? await backend.myClosing() : null) } catch (e) { setMine(null); setMsg({ kind: 'error', text: (e as Error).message }) } }, [id])
  useEffect(() => { void load() }, [load])
  async function run(f: () => Promise<void>, done: string) {
    setBusy(true); setMsg(null)
    try { await f(); await load(); setMsg({ kind: 'success', text: done }) } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) } finally { setBusy(false) }
  }
  function ask(e: FormEvent) {
    e.preventDefault()
    if (window.confirm(`Ask the club to delete your account? You have ${CLOSE_DAYS} days to change your mind.`)) void run(() => backend.askClosing(note), 'We have your request.')
  }
  return (
    <div className="mx-auto max-w-2xl space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Delete your {config.brandName} account</h1>
        <p className="mt-1 text-sm text-slate-600">You can ask at any time, here or in the phone app under Me.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      <Card className="space-y-3">
        <h2 className="text-lg font-semibold">How it works</h2>
        <ol className="list-decimal space-y-2 pl-5 text-sm">
          <li>You ask. Nothing is deleted yet.</li>
          <li>For {CLOSE_DAYS} days you can take it back. Your account works as before.</li>
          <li>After that the club deletes it, within 30 days of your request. If you still have points, we ask you first what should happen with them.</li>
        </ol>
        <p className="text-sm"><b>What goes:</b> your login, name, email, phone, nationality, Earth Card, companies you listed, and your place in every chat.</p>
        <p className="text-sm"><b>What stays:</b> the record of points that moved and of deals, because other members and the club’s books need it. Chats are kept only on phones: remove the app to remove yours. What you wrote stays on the phones of the people you wrote to.</p>
      </Card>
      {me && mine === undefined && <p className="text-slate-500">Loading…</p>}
      {me && mine?.asked && mine.from && (
        <Card className="space-y-3">
          <h2 className="text-lg font-semibold">You asked on {newsDate(mine.asked)}</h2>
          <p className="text-sm">The club can delete your account from {newsDate(mine.from)}.{mine.points > 0 && ` You still have ${mine.points.toLocaleString('en')} points. Use them, or we will contact you about them.`}</p>
          <Button variant="ghost" disabled={busy} onClick={() => run(() => backend.stopClosing(), 'Your account stays.')}>Keep my account</Button>
        </Card>
      )}
      {me && mine && !mine.asked && mine.staff && <Card><p className="text-sm">You are on the club’s staff. Ask a Super Admin to take your role away first.</p></Card>}
      {me && mine?.on && !mine.asked && !mine.staff && (
        <Card>
          <form onSubmit={ask} className="space-y-4">
            <Field id="close-note" label="Anything we should know? (optional)" value={note} maxLength={300} onChange={(e) => setNote(e.target.value)} />
            {mine.points > 0 && <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">You still have {mine.points.toLocaleString('en')} points.</p>}
            <Button type="submit" disabled={busy}>Ask to delete my account</Button>
          </form>
        </Card>
      )}
      {!me && (
        <Card className="space-y-3 text-sm">
          <p><a href="#login" className="font-medium text-brand-600 underline">Log in</a> and open this page again to ask.</p>
        </Card>
      )}
      {(!me || mine === null || mine?.on === false) && (
        <Card className="space-y-2 text-sm">
          <p>{me ? 'Please ask the club.' : 'You can’t log in? Ask the club.'} Tell us the name and email of your account. We check that it is yours before we delete anything.</p>
          <a href={whatsappLink(waNumber, `I want my ${config.brandName} account to be deleted.`)} target="_blank" rel="noopener" className="inline-block font-medium text-brand-600 underline">Message us on WhatsApp</a>
        </Card>
      )}
    </div>
  )
}

/** For Clients: how many members asked. Shows nothing to staff who may not delete, or when nobody asked. */
export function ClosingsNote() {
  const [n, setN] = useState(0)
  useEffect(() => { backend.closings().then((r) => setN(r?.asked.length ?? 0)).catch(() => {}) }, [])
  return n ? <p className="mb-3 text-sm"><a href="#admin/deletions" className="font-medium text-brand-600 underline">{n === 1 ? '1 member' : `${n} members`} asked for their account to be deleted</a></p> : null
}

/** #admin/deletions */
export function ClosingsPage() {
  const [list, setList] = useState<{ asked: Closing[]; closed: Closed[] } | null>()
  const [open, setOpen] = useState<string | null>(null)
  const [typed, setTyped] = useState('')
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const load = useCallback(async () => { try { setList(await backend.closings()) } catch (e) { setList(null); setMsg({ kind: 'error', text: (e as Error).message }) } }, [])
  useEffect(() => { void load() }, [load])
  async function remove(e: FormEvent, c: Closing) {
    e.preventDefault()
    const n = typedCard(typed)
    if (n === null) { setMsg({ kind: 'error', text: 'Type the Earth Card ID No. of this member.' }); return }
    if (!window.confirm(`Delete the account of ${c.name} for good? Nobody can bring it back.`)) return
    setBusy(true); setMsg(null)
    try { await backend.closeAccount(c.id, n); setOpen(null); setTyped(''); setMsg({ kind: 'success', text: `The account with card ${cardNo(c.card)} is deleted.` }) } catch (err) { setMsg({ kind: 'error', text: (err as Error).message }) }
    await load(); setBusy(false)
  }
  return (
    <div className="space-y-6">
      <div>
        <a href="#admin/clients" className="text-sm font-medium text-brand-600 underline">‹ Clients</a>
        <h1 className="mt-2 text-2xl font-bold">Accounts to delete</h1>
        <p className="mt-1 text-sm text-slate-600">Only members who asked are here. Make sure that it is really them: call or message the number you know.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {list === undefined && <p className="text-slate-500">Loading…</p>}
      {list === null && !msg && <p className="text-sm">This comes with the next database update.</p>}
      {list?.asked.length === 0 && <Card><p className="text-sm">Nobody is waiting.</p></Card>}
      {list?.asked.map((c) => {
        const why = inTheWay(c, newsDate)
        return (
          <Card key={c.id} className="space-y-2 text-sm">
            <h2 className="text-lg font-semibold break-words">{c.name}</h2>
            <p>Card {cardNo(c.card)}, {c.phone}. Asked on {newsDate(c.asked)}.</p>
            {c.note && <p className="break-words">“{c.note}”</p>}
            {why ? <p className="rounded-lg bg-amber-50 p-3 text-amber-900">{why}</p>
              : open !== c.id ? <Button variant="ghost" onClick={() => { setOpen(c.id); setTyped(''); setMsg(null) }}>Delete this account</Button>
              : (
                <form onSubmit={(e) => remove(e, c)} className="space-y-3 rounded-xl border border-red-200 p-4">
                  <p>Their login, details, companies and places in chat go. Points that moved and deals stay in the books. Nobody can undo this.</p>
                  <Field id={`card-${c.id}`} label="Type their Earth Card ID No." inputMode="numeric" value={typed} onChange={(e) => setTyped(e.target.value)} />
                  <div className="flex flex-wrap gap-2">
                    <Button type="submit" disabled={busy}>Delete for good</Button>
                    <Button variant="ghost" type="button" onClick={() => setOpen(null)}>Not now</Button>
                  </div>
                </form>
              )}
          </Card>
        )
      })}
      {!!list?.closed.length && (
        <Card className="text-sm">
          <h2 className="font-semibold">Deleted</h2>
          <ul className="mt-2 space-y-1">{list.closed.map((x) => <li key={`${x.card}-${x.at}`}>Card {cardNo(x.card)}, {newsDate(x.at)}, by {x.by ?? 'somebody who left'}</li>)}</ul>
        </Card>
      )}
    </div>
  )
}

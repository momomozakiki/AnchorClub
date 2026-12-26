import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { dealGroups, dealNo, dealsCsv, groupOf, INTRO_LIMITS as MAX, moneyText, type DealAct, type DealGroup, type StaffDeal, type StaffDeals as Data, type StaffIntroduction } from '../domain/introductions'
import { earthCardNo } from '../domain/membership'
import { dayText } from '../domain/rewards'
import { BUSINESS_NOT_READY, inputClass, linkClass, toneClass, type Msg } from './businessTabs'
import { DealForm, saveNewDeal, Steps } from './deals'
import { Alert, Button, Card } from './kit'

const person = (d: StaffDeal, n: 1 | 2) => `${d.names[n - 1]}${d.cards[n - 1] === null ? '' : ` (Card ID ${earthCardNo(d.cards[n - 1]!)})`}${d.here[n - 1] ? '' : ', account deleted'}`
function stand(d: StaffDeal): { tag: string; tone: keyof typeof toneClass; text: string } {
  const g = groupOf(d), waits = d.names.filter((_, i) => !d.ok[i])
  if (g === 'cancelled') return { tag: 'Cancelled', tone: 'off', text: d.note ? `Reason: ${d.note}` : '' }
  if (d.state === 'wrong') return { tag: 'Not agreed', tone: 'todo', text: `Said to be wrong: “${d.note ?? ''}”` }
  if (g === 'members') return { tag: 'Waiting', tone: 'wait', text: `Waiting for ${waits.join(' and ')} to confirm it.` }
  const how = d.settled ? `Confirmed by the club: ${d.note ?? ''}` : 'Both members confirmed it.'
  return g === 'invoiced' ? { tag: 'Invoiced', tone: 'good', text: how } : g === 'none' ? { tag: 'No commission', tone: 'off', text: how } : { tag: d.commission === null ? 'Commission not decided' : 'To invoice', tone: 'todo', text: how }
}

/** #deals/all: every deal, what is left to invoice, and a file for the club's books. recordFor: a new deal for that introduction. */
export function StaffDeals({ me, recordFor }: { me: Profile; recordFor: string }) {
  const [data, setData] = useState<Data | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [group, setGroup] = useState<DealGroup>('all')
  const [days, setDays] = useState({ from: '', to: '' })
  const load = useCallback((d: { from: string; to: string }) => backend.allDeals(d.from, d.to).then((x) => (x ? setData(x) : setMsg({ kind: 'info', text: BUSINESS_NOT_READY }))), [])
  useEffect(() => { load(days).catch((e) => setMsg({ kind: 'error', text: (e as Error).message })) }, [load, days])
  const shown = useMemo(() => data?.deals.filter((d) => group === 'all' || groupOf(d) === group) ?? [], [data, group])

  async function act(fn: () => Promise<string>) {
    setMsg(null)
    try { const said = await fn(); setMsg({ kind: 'success', text: said }) } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    await load(days).catch(() => {}); window.scrollTo(0, 0)
  }
  function save() {
    // The mark in front makes Excel read Chinese names as they are.
    const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(new Blob(['\ufeff' + dealsCsv(shown, earthCardNo)], { type: 'text/csv' })), download: `deals-${data!.today}.csv` })
    a.click(); URL.revokeObjectURL(a.href)
  }
  if (recordFor && data) return <RecordFor me={me} data={data} introductionId={recordFor} onSaved={async (text) => { window.location.hash = 'deals/all'; await act(async () => text) }} />
  return (
    <div className="space-y-6">
      <div>
        <a href="#deals" className={linkClass}>‹ My deals</a>
        <h1 className="mt-2 text-2xl font-bold">All deals</h1>
        <p className="mt-1 text-sm text-slate-600">For the club's commission. The club makes its invoice outside this app. To record a deal for two members, open <a href="#introductions/all" className={linkClass}>All introductions</a>.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!data && !msg && <p className="text-slate-500">Loading…</p>}
      {data && (
        <>
          <div className="flex flex-wrap items-end gap-3 text-sm">
            {(['from', 'to'] as const).map((k) => <label key={k} className="font-medium text-slate-700">{k === 'from' ? 'From' : 'To'}<input type="date" value={days[k]} max={data.today} onChange={(e) => setDays({ ...days, [k]: e.target.value })} className={`${inputClass} mt-1 block`} /></label>)}
            <label className="font-medium text-slate-700">Show<select value={group} onChange={(e) => setGroup(e.target.value as DealGroup)} className={`${inputClass} mt-1 block`}>{dealGroups.map((g) => <option key={g.key} value={g.key}>{g.label} ({g.key === 'all' ? data.deals.length : data.deals.filter((d) => groupOf(d) === g.key).length})</option>)}</select></label>
            <Button type="button" variant="ghost" disabled={!shown.length} onClick={save}>Save these as CSV</Button>
          </div>
          {data.totals.length > 0 && (
            <Card className="overflow-x-auto !p-4">
              <table className="w-full text-sm">
                <caption className="pb-2 text-left font-semibold">Totals for these days</caption>
                <thead><tr className="text-left text-xs text-slate-500"><th className="pr-4">Currency</th><th className="pr-4 text-right">Confirmed deals</th><th className="pr-4 text-right">Commission to invoice</th><th className="text-right">Invoiced</th></tr></thead>
                <tbody>{data.totals.map((x) => <tr key={x.currency} className="tabular-nums"><th className="pr-4 text-left font-medium">{x.currency}</th><td className="pr-4 text-right">{moneyText(x.confirmed)}</td><td className="pr-4 text-right">{moneyText(x.to_invoice)}</td><td className="text-right">{moneyText(x.invoiced)}</td></tr>)}</tbody>
              </table>
            </Card>
          )}
          {!shown.length && <p className="text-sm text-slate-600">{data.deals.length ? 'None in this group.' : 'No deals here yet.'}</p>}
          <ul className="space-y-4">{shown.map((d) => <li key={d.id}><One key={d.rev} d={d} data={data} act={act} /></li>)}</ul>
        </>
      )}
    </div>
  )
}

function RecordFor({ me, data, introductionId, onSaved }: { me: Profile; data: Data; introductionId: string; onSaved: (text: string) => Promise<void> }) {
  const [i, setI] = useState<StaffIntroduction | null>(null)
  const [err, setErr] = useState('')
  useEffect(() => { backend.allIntroductions('').then((d) => { const x = d?.list.find((y) => y.id === introductionId); if (x) setI(x); else setErr('This introduction isn’t there any more.') }).catch((e) => setErr((e as Error).message)) }, [introductionId])
  return (
    <div className="space-y-6">
      <div><a href="#introductions/all" className={linkClass}>‹ All introductions</a><h1 className="mt-2 text-2xl font-bold">Record a deal for two members</h1></div>
      {err && <Alert kind="error">{err}</Alert>}
      {i && <Card><p className="text-sm break-words">{i.sides.map((s) => s.who).join(' and ')}</p>
        <DealForm start={{ what: '', amount: '', currency: 'SGD', day: data.today, seller: '', as: 'club' }} currencies={data.currencies} today={data.today} parties={[[1, i.sides[0].who!], [2, i.sides[1].who!]]} button="Record it" note="Both members are asked to confirm it."
          onSave={async (c) => { await saveNewDeal(me, introductionId, c); await onSaved('Recorded. Both members are asked to confirm it.') }} /></Card>}
    </div>
  )
}

type Open = 'commission' | 'invoiced' | 'correct' | 'settle' | 'cancel' | 'not_invoiced' | null
function One({ d, data, act }: { d: StaffDeal; data: Data; act: (fn: () => Promise<string>) => Promise<void> }) {
  const [open, setOpen] = useState<Open>(null)
  const [busy, setBusy] = useState(false)
  const s = stand(d)
  const run = async (a: DealAct, said: string) => { setBusy(true); await act(async () => { await backend.manageDeal(d.id, d.rev, a); return said }); setBusy(false); setOpen(null) }
  const button = (k: Open, text: string, danger = false) => <Button key={k} type="button" variant="ghost" className={danger ? '!text-red-700' : ''} disabled={busy} onClick={() => setOpen(k)}>{text}</Button>
  const buyer = d.seller === 1 ? 2 : 1
  const why = { settle: ['Why does the club confirm it without them? Both members can read it.', 'Confirm for the club', 'Confirmed for the club.'], cancel: ['Why? Both members can read it.', 'Cancel the record', 'Cancelled. It no longer counts.'], not_invoiced: ['Why? Only staff read it.', 'Take “invoiced” back', 'It counts as to invoice again.'] } as const
  return (
    <Card className="space-y-3 !p-5">
      <div className="flex flex-wrap items-center gap-2"><h2 className="text-lg font-semibold break-words">{d.what}</h2><span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${toneClass[s.tone]}`}>{s.tag}</span><span className="text-xs text-slate-500">{dealNo(d.no)} · {dayText(d.day)}</span></div>
      <p className="text-xl font-bold break-all">{moneyText(d.amount, d.currency)}</p>
      <dl className="grid gap-2 text-sm sm:grid-cols-2">
        <div><dt className="text-slate-500">Provides it and is paid</dt><dd className="break-words">{person(d, d.seller)}</dd></div>
        <div><dt className="text-slate-500">Pays</dt><dd className="break-words">{person(d, buyer)}</dd></div>
        <div><dt className="text-slate-500">Introduced by</dt><dd className="break-words">{d.introduced_by ?? 'One of the two asked'}, {dayText(d.introduced_on)}</dd></div>
        {d.commission !== null && <div><dt className="text-slate-500">Commission</dt><dd className="break-words">{moneyText(d.commission, d.currency)}{d.commission_from && ` from ${d.names[d.commission_from - 1]}`}{d.commission_basis && ` (${d.commission_basis})`}</dd></div>}
        {d.invoiced_on && <div><dt className="text-slate-500">Invoice</dt><dd className="break-words">{d.invoice_no ?? 'No number'}, {dayText(d.invoiced_on)}</dd></div>}
      </dl>
      <p className="text-sm break-words text-slate-700">{s.text}</p>
      {!open && d.state !== 'cancelled' && (
        <div className="flex flex-wrap gap-2">
          {d.state !== 'confirmed' && button('settle', 'Confirm for the club')}
          {d.state === 'confirmed' && !d.invoiced_on && button('commission', d.commission === null ? 'Note the commission' : 'Change the commission')}
          {groupOf(d) === 'invoice' && d.commission !== null && button('invoiced', 'Mark as invoiced')}
          {d.invoiced_on ? button('not_invoiced', 'Take “invoiced” back') : <>{button('correct', 'Correct it')}{button('cancel', 'Cancel the record', true)}</>}
        </div>
      )}
      {open === 'commission' && <CommissionForm d={d} busy={busy} onBack={() => setOpen(null)} onSend={(a) => run(a, 'Saved.')} />}
      {open === 'invoiced' && <InvoiceForm today={data.today} d={d} busy={busy} onBack={() => setOpen(null)} onSend={(a) => run(a, 'Marked as invoiced.')} />}
      {(open === 'settle' || open === 'cancel' || open === 'not_invoiced') && <Reason label={why[open][0]} button={why[open][1]} busy={busy} onBack={() => setOpen(null)} onSend={(reason) => run({ action: open, reason }, why[open][2])} />}
      {open === 'correct' && <DealForm reason start={{ what: d.what, amount: d.amount, currency: d.currency, day: d.day, seller: d.seller, as: 'club' }} currencies={data.currencies} today={data.today} since={d.introduced_on} parties={[[1, d.names[0]], [2, d.names[1]]]} button="Save and ask both again" onCancel={() => setOpen(null)}
        note={d.commission !== null ? 'The commission is cleared, because it was for the version before.' : undefined}
        onSave={async (c) => { await backend.saveDeal(d, d.introduction_id, c, crypto.randomUUID()); await act(async () => 'Corrected. Both members are asked to confirm it again.') }} />}
      <Steps steps={d.history} />
    </Card>
  )
}

function Reason({ label, button, busy, onSend, onBack }: { label: string; button: string; busy: boolean; onSend: (reason: string) => void; onBack: () => void }) {
  const [reason, setReason] = useState('')
  return (
    <form className="space-y-2 border-t border-slate-100 pt-3" onSubmit={(e) => { e.preventDefault(); onSend(reason) }}>
      <label className="block text-sm font-medium">{label}<input autoFocus value={reason} maxLength={MAX.reason} onChange={(e) => setReason(e.target.value)} className={`${inputClass} mt-1`} /></label>
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy || reason.trim().length < 3}>{button}</Button><Button type="button" variant="ghost" disabled={busy} onClick={onBack}>Back</Button></div>
    </form>
  )
}

function CommissionForm({ d, busy, onSend, onBack }: { d: StaffDeal; busy: boolean; onSend: (a: DealAct) => void; onBack: () => void }) {
  const [amount, setAmount] = useState(d.commission ?? '')
  const [from, setFrom] = useState<1 | 2 | null>(d.commission_from ?? d.seller)
  const [basis, setBasis] = useState(d.commission_basis ?? '')
  return (
    <form className="space-y-3 border-t border-slate-100 pt-3" onSubmit={(e: FormEvent) => { e.preventDefault(); onSend({ action: 'commission', amount, from, basis }) }}>
      <div className="grid gap-3 text-sm sm:grid-cols-2">
        <label className="font-medium text-slate-700">Commission in {d.currency}<input autoFocus inputMode="decimal" value={amount} maxLength={24} placeholder="0 for none, empty for not decided" onChange={(e) => setAmount(e.target.value)} className={`${inputClass} mt-1`} /></label>
        <label className="font-medium text-slate-700">The club invoices<select value={from ?? ''} onChange={(e) => setFrom(e.target.value === '1' ? 1 : 2)} className={`${inputClass} mt-1`}><option value={1}>{d.names[0]}</option><option value={2}>{d.names[1]}</option></select></label>
        <label className="font-medium text-slate-700 sm:col-span-2">By which agreement, optional<input value={basis} maxLength={MAX.basis} onChange={(e) => setBasis(e.target.value)} className={`${inputClass} mt-1`} /></label>
      </div>
      <p className="text-xs text-slate-500">Type what the club's own agreement says. The app works out no rate, and members don't see this.</p>
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>Save</Button><Button type="button" variant="ghost" disabled={busy} onClick={onBack}>Back</Button></div>
    </form>
  )
}

function InvoiceForm({ d, today, busy, onSend, onBack }: { d: StaffDeal; today: string; busy: boolean; onSend: (a: DealAct) => void; onBack: () => void }) {
  const [no, setNo] = useState('')
  const [day, setDay] = useState(today)
  return (
    <form className="space-y-3 border-t border-slate-100 pt-3" onSubmit={(e: FormEvent) => { e.preventDefault(); onSend({ action: 'invoiced', invoice_no: no, day }) }}>
      <div className="grid gap-3 text-sm sm:grid-cols-2">
        <label className="font-medium text-slate-700">Invoice number, optional<input autoFocus value={no} maxLength={MAX.invoiceNo} onChange={(e) => setNo(e.target.value)} className={`${inputClass} mt-1`} /></label>
        <label className="font-medium text-slate-700">Day of the invoice<input type="date" value={day} min={d.day} max={today} onChange={(e) => setDay(e.target.value)} className={`${inputClass} mt-1`} /></label>
      </div>
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>Mark as invoiced</Button><Button type="button" variant="ghost" disabled={busy} onClick={onBack}>Back</Button></div>
    </form>
  )
}

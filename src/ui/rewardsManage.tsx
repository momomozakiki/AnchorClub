import { useEffect, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import { formatPoints } from '../domain/membership'
import { dayText, emptyReward, leftOf, REWARD_LIMITS as MAX, rewardContent, rewardProblems, type ManagedReward, type Partner, type PartnerContent, type PointReason, type RewardContent, type RewardsDesk } from '../domain/rewards'
import { Alert, Button, Card, Field } from './kit'
import { REWARDS_NOT_READY } from './rewards'

type Msg = { kind: 'error' | 'success' | 'info'; text: string }
const box = 'w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm'
const link = 'text-sm font-semibold text-brand-700 underline'

function OnOff({ on }: { on: boolean }) {
  return <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold ${on ? 'bg-green-100 text-green-800' : 'bg-slate-200 text-slate-700'}`}>{on ? 'On' : 'Off'}</span>
}
function Words({ id, label, value, max, rows, onChange, placeholder }: { id: string; label: string; value: string; max: number; rows: number; onChange: (v: string) => void; placeholder?: string }) {
  return <div className="space-y-1"><label htmlFor={id} className="block text-sm font-medium text-slate-700">{label}</label><textarea id={id} rows={rows} maxLength={max} value={value} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} className={box} /></div>
}
function Tick({ on, onChange, children }: { on: boolean; onChange: (v: boolean) => void; children: string }) {
  return <label className="flex min-h-9 items-center gap-2 text-sm"><input type="checkbox" checked={on} onChange={(e) => onChange(e.target.checked)} className="size-4 accent-brand-600" />{children}</label>
}

/** #rewards/manage: the rewards, the partners the club approved, and their offers. Nothing is deleted, only turned off. */
export function ManageRewards() {
  const [data, setData] = useState<RewardsDesk | null>(null)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [reward, setReward] = useState<'new' | ManagedReward | null>(null)
  const [partner, setPartner] = useState<'new' | Partner | null>(null)
  const load = () => backend.rewardsDesk().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: REWARDS_NOT_READY }))).catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load() }, [])
  const saved = async (text: string) => { setReward(null); setPartner(null); await load(); setMsg({ kind: 'success', text }); window.scrollTo(0, 0) }
  const show = (what: () => void) => { setMsg(null); what(); window.scrollTo(0, 0) }
  if (!data) return msg ? <Alert kind={msg.kind}>{msg.text}</Alert> : <p className="text-slate-500">Loading…</p>
  if (reward) return <RewardForm reward={reward === 'new' ? null : reward} data={data} onCancel={() => { setReward(null); load() }} onSaved={() => saved('Saved. What members already swapped stays as it was.')} />
  if (partner) return <PartnerForm partner={partner === 'new' ? null : partner} companies={data.companies} onCancel={() => setPartner(null)} onSaved={() => saved('Partner saved.')} />
  const nameOf = (id: string | null) => (id ? data.partners.find((p) => p.id === id)?.name ?? 'Partner' : 'From the club')
  return (
    <div className="space-y-8">
      <div>
        <a href="#rewards" className={link}>‹ All rewards</a>
        <h1 className="mt-2 text-2xl font-bold">Rewards and partners</h1>
        <p className="mt-1 text-sm text-slate-600">What members can swap points for. A partner can't add offers here; you add them after you have agreed on them.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      <section className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-semibold">Rewards and offers</h2><Button type="button" onClick={() => show(() => setReward('new'))}>+ Add a reward or offer</Button></div>
        {!data.rewards.length && <p className="text-sm text-slate-500">None yet.</p>}
        <ul className="space-y-3">
          {data.rewards.map((r) => {
            const left = leftOf(r)
            const over = r.last_day !== null && r.last_day < data.today
            return (
              <li key={r.id}>
                <Card className="flex flex-wrap items-center justify-between gap-3 !p-4">
                  <div className="min-w-0">
                    <p className="flex flex-wrap items-center gap-2"><span className="font-semibold break-words">{r.title}</span><OnOff on={r.is_active} /></p>
                    <p className="text-sm break-words text-slate-600">{nameOf(r.partner_id)} · {formatPoints(r.points)} points</p>
                    <p className="text-xs text-slate-500">{formatPoints(r.open)} ready to use · {formatPoints(r.used)} used{left !== null && ` · ${formatPoints(left)} left`}{r.last_day && ` · last day ${dayText(r.last_day)}`}</p>
                    {over && r.is_active && <p className="text-xs font-medium text-amber-800">Its last day has passed, so members don't see it.</p>}
                  </div>
                  <Button type="button" variant="ghost" onClick={() => show(() => setReward(r))}>Change</Button>
                </Card>
              </li>
            )
          })}
        </ul>
      </section>
      <section className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-semibold">Partners the club approved</h2><Button type="button" onClick={() => show(() => setPartner('new'))}>+ Add a partner</Button></div>
        {!data.partners.length && <p className="text-sm text-slate-500">None yet.</p>}
        <ul className="space-y-3">
          {data.partners.map((p) => (
            <li key={p.id}>
              <Card className="flex flex-wrap items-center justify-between gap-3 !p-4">
                <div className="min-w-0">
                  <p className="flex flex-wrap items-center gap-2"><span className="font-semibold break-words">{p.name}</span><OnOff on={p.is_active} /></p>
                  <p className="text-sm break-words text-slate-600">{p.member_company ? 'Member company. Its owner can confirm codes for its own offers.' : 'Not a member company'}{p.about && ` · ${p.about}`}</p>
                  {p.is_active && !p.on_view && <p className="text-xs font-medium text-amber-800">Members can't see this company now, so its offers are hidden too.</p>}
                </div>
                <Button type="button" variant="ghost" onClick={() => show(() => setPartner(p))}>Change</Button>
              </Card>
            </li>
          ))}
        </ul>
      </section>
    </div>
  )
}

function RewardForm({ reward, data, onCancel, onSaved }: { reward: ManagedReward | null; data: RewardsDesk; onCancel: () => void; onSaved: () => void }) {
  const [d, setD] = useState<RewardContent>(() => (reward ? rewardContent(reward) : emptyReward()))
  const [errs, setErrs] = useState<Record<string, string>>({})
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const set = (k: keyof RewardContent, v: string | boolean) => setD({ ...d, [k]: v })
  const field = (k: Exclude<keyof RewardContent, 'is_active'>) => ({ id: `reward-${k}`, value: d[k], error: errs[k], onChange: (e: { target: { value: string } }) => set(k, e.target.value) })
  async function submit(e: FormEvent) {
    e.preventDefault(); setErr('')
    const v = rewardProblems(d, data.today)
    setErrs(v)
    if (Object.keys(v).length) { setErr('Please mend the boxes marked in red.'); return }
    setBusy(true)
    try { await backend.saveReward(reward?.id ?? null, reward?.rev ?? 0, d); onSaved() }
    catch (x) { setErr((x as Error).message); setBusy(false) }
  }
  return (
    <Card>
      <h1 className="text-xl font-bold">{reward ? 'Change' : 'Add a reward or offer'}</h1>
      <form onSubmit={submit} className="mt-5 space-y-5" noValidate>
        <div className="space-y-1">
          <label htmlFor="reward-partner" className="block text-sm font-medium text-slate-700">Who gives it</label>
          <select id="reward-partner" value={d.partner_id} disabled={!!reward} onChange={(e) => set('partner_id', e.target.value)} className={box}>
            <option value="">The club</option>
            {data.partners.filter((p) => p.is_active || p.id === d.partner_id).map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
          {!reward && <p className="text-xs text-slate-500">A new partner? Add it to the list of partners first.</p>}
        </div>
        <Field label="Name" maxLength={MAX.title} placeholder="Club umbrella" {...field('title')} />
        <Words id="reward-about" label="What it is, optional" value={d.about} max={MAX.about} rows={3} onChange={(v) => set('about', v)} />
        <Words id="reward-how" label="How to use it, optional" value={d.how_to_use} max={MAX.howToUse} rows={2} onChange={(v) => set('how_to_use', v)} placeholder="Collect it at the club office." />
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Points it takes" inputMode="numeric" {...field('points')} />
          <Field label="How many there are (empty: no limit)" inputMode="numeric" {...field('stock')} />
          <Field label="How many for each member (empty: no limit)" inputMode="numeric" {...field('per_member')} />
          <Field label="Days to use it after swapping" inputMode="numeric" {...field('valid_days')} />
          <Field label="Last day, optional" type="date" {...field('last_day')} />
        </div>
        <p className="text-xs text-slate-500">How many there are counts all of them, also those already used. The last day is the last one to swap and to use it.</p>
        <Tick on={d.is_active} onChange={(v) => set('is_active', v)}>On: members can swap points for it</Tick>
        {reward && reward.open > 0 && <Alert kind="info">{reward.open === 1 ? 'One member has' : `${formatPoints(reward.open)} are`} swapped and not used yet. {reward.open === 1 ? 'That one keeps' : 'Those keep'} the words and the last day of before.</Alert>}
        {err && <Alert kind="error">{err}</Alert>}
        <div className="flex flex-wrap gap-3"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save'}</Button><Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button></div>
      </form>
    </Card>
  )
}

function PartnerForm({ partner, companies, onCancel, onSaved }: { partner: Partner | null; companies: { id: string; name: string }[]; onCancel: () => void; onSaved: () => void }) {
  const [d, setD] = useState<PartnerContent>({ name: partner?.name ?? '', about: partner?.about ?? '', company_id: partner?.company_id ?? '', is_active: partner?.is_active ?? true })
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const fixedName = partner ? partner.member_company : !!d.company_id
  async function submit(e: FormEvent) {
    e.preventDefault()
    if (!fixedName && d.name.trim().length < 2) { setErr('Give the partner’s name.'); return }
    setErr(''); setBusy(true)
    try { await backend.savePartner(partner?.id ?? null, d); onSaved() }
    catch (x) { setErr((x as Error).message); setBusy(false) }
  }
  return (
    <Card>
      <h1 className="text-xl font-bold">{partner ? `Change ${partner.name}` : 'Add a partner'}</h1>
      <form onSubmit={submit} className="mt-5 space-y-5" noValidate>
        {!partner && companies.length > 0 && (
          <div className="space-y-1">
            <label htmlFor="partner-company" className="block text-sm font-medium text-slate-700">Member company</label>
            <select id="partner-company" value={d.company_id} onChange={(e) => setD({ ...d, company_id: e.target.value })} className={box}>
              <option value="">Not a member company</option>
              {companies.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
            <p className="text-xs text-slate-500">The owner of a member company can confirm codes for its own offers.</p>
          </div>
        )}
        {fixedName ? partner && <p className="text-sm text-slate-600">The name comes from the member company.</p>
          : <Field id="partner-name" label="Name" maxLength={MAX.partnerName} value={d.name} onChange={(e) => setD({ ...d, name: e.target.value })} />}
        <Words id="partner-about" label="Where to find it, optional" value={d.about} max={MAX.partnerAbout} rows={2} onChange={(v) => setD({ ...d, about: v })} placeholder="Address and opening hours" />
        <Tick on={d.is_active} onChange={(v) => setD({ ...d, is_active: v })}>On: members see its offers</Tick>
        {err && <Alert kind="error">{err}</Alert>}
        <div className="flex flex-wrap gap-3"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save'}</Button><Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button></div>
      </form>
    </Card>
  )
}

/** Settings > Reasons for giving points. Nothing is deleted: the points history keeps the words of the time. */
export function ReasonsPage() {
  const [list, setList] = useState<PointReason[] | null>(null)
  const [editing, setEditing] = useState<'new' | PointReason | null>(null)
  const [label, setLabel] = useState('')
  const [usual, setUsual] = useState('')
  const [on, setOn] = useState(true)
  const [msg, setMsg] = useState<Msg | null>(null)
  const [busy, setBusy] = useState(false)
  const load = () => backend.pointReasons().then((l) => (l ? setList(l) : setMsg({ kind: 'info', text: REWARDS_NOT_READY }))).catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load() }, [])
  function edit(r: 'new' | PointReason) {
    setMsg(null); setEditing(r)
    setLabel(r === 'new' ? '' : r.label); setUsual(r === 'new' || r.usual_points === null ? '' : String(r.usual_points)); setOn(r === 'new' || r.on)
  }
  async function submit(e: FormEvent) {
    e.preventDefault()
    if (label.trim().length < 3) { setMsg({ kind: 'error', text: 'Give the reason in 3 to 60 characters.' }); return }
    if (usual.trim() && !/^[1-9]\d{0,11}$/.test(usual.trim())) { setMsg({ kind: 'error', text: 'The usual points: a whole number from 1, or empty.' }); return }
    setBusy(true); setMsg(null)
    try {
      await backend.savePointReason(editing === 'new' ? null : editing!.id, label.trim(), usual.trim() ? Number(usual.trim()) : null, on)
      setEditing(null); await load(); setMsg({ kind: 'success', text: 'Saved.' })
    } catch (x) { setMsg({ kind: 'error', text: (x as Error).message }) } finally { setBusy(false) }
  }
  const form = (
    <form onSubmit={submit} className="space-y-4" noValidate>
      <Field id="reason-label" label="Reason" maxLength={MAX.reason} value={label} onChange={(e) => setLabel(e.target.value)} placeholder="Helped the club" />
      <Field id="reason-usual" label="Usual points, optional" inputMode="numeric" value={usual} onChange={(e) => setUsual(e.target.value)} />
      <p className="text-xs text-slate-500">Filled in when somebody chooses this reason. They can still change the number.</p>
      <Tick on={on} onChange={setOn}>On: it can be chosen</Tick>
      <div className="flex flex-wrap gap-3"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save'}</Button><Button type="button" variant="ghost" disabled={busy} onClick={() => setEditing(null)}>Cancel</Button></div>
    </form>
  )
  return (
    <div className="space-y-6">
      <div>
        <a href="#admin/settings" className={link}>‹ Settings</a>
        <h1 className="mt-2 text-2xl font-bold">Reasons for giving points</h1>
        <p className="mt-1 text-sm text-slate-600">Whoever gives points chooses one of these. The member sees it in their points history.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!list && !msg && <p className="text-slate-500">Loading…</p>}
      <ul className="space-y-3">
        {list?.map((r) => (
          <li key={r.id}>
            <Card className="!p-4">
              {editing !== 'new' && editing?.id === r.id ? form : (
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div className="min-w-0"><p className="flex flex-wrap items-center gap-2"><span className="font-semibold break-words">{r.label}</span><OnOff on={r.on} /></p><p className="text-sm text-slate-600">{r.usual_points ? `Usually ${formatPoints(r.usual_points)} points` : 'No usual number of points'}</p></div>
                  <Button type="button" variant="ghost" onClick={() => edit(r)}>Change</Button>
                </div>
              )}
            </Card>
          </li>
        ))}
      </ul>
      {list && (editing === 'new' ? <Card>{form}</Card> : <Button type="button" onClick={() => edit('new')}>+ Add a reason</Button>)}
    </div>
  )
}

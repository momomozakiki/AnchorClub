import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { opensCompanies, seesOffers } from '../domain/features'
import { formatPoints } from '../domain/membership'
import { can } from '../domain/permissions'
import { codeOf, RequestKeys } from '../domain/requestKey'
import { dayText, showCode, whyNotSwap, type Claim, type ClaimState, type Reward, type RewardsHome } from '../domain/rewards'
import { AskButton } from './companies'
import { Alert, Button, Card } from './kit'
import { RewardsCounter } from './rewardsCounter'
import { ManageRewards } from './rewardsManage'

export const REWARDS_NOT_READY = 'Rewards show after database step 019 is run (supabase/migrations/019_club_rewards.sql).'
const link = 'text-sm font-semibold text-brand-700 underline'
const btnLink = 'inline-block rounded-lg bg-brand-600 px-4 py-2 text-sm font-medium text-white hover:bg-brand-700'

// Kept while the site is open, so closing the form after a lost answer and trying again is still the same try.
const keys = new RequestKeys()

/** The two kinds of offers side by side: those that take points, and the promo codes, which don't. */
export function OfferTabs({ me, on }: { me: Profile; on: 'rewards' | 'codes' }) {
  if (!seesOffers(me)) return null
  const tab = (href: string, text: string, now: boolean) => (
    <a href={href} aria-current={now ? 'page' : undefined} className={`rounded-lg px-4 py-2 text-center text-sm font-semibold ${now ? 'bg-white text-brand-900 shadow-sm' : 'text-slate-600 hover:text-slate-900'}`}>{text}</a>
  )
  return <nav aria-label="Rewards and offers" className="grid max-w-md grid-cols-2 gap-1 rounded-xl bg-slate-200/70 p-1">{tab('#rewards', 'Use points', on === 'rewards')}{tab('#account', 'My offers', on === 'codes')}</nav>
}

/** #rewards and the pages under it: the list, one reward to swap for, one the member has, the counter, and the staff's list. */
export function RewardsPage({ me, path, onChanged }: { me: Profile; path: string; onChanged: () => void }) {
  const [, , part = '', id = ''] = path.split('/')
  const [data, setData] = useState<RewardsHome | null>(null)
  const [msg, setMsg] = useState<{ kind: 'error' | 'info'; text: string } | null>(null)
  const load = useCallback(() => backend.rewardsHome()
    .then((d) => { if (d) { setData(d); setMsg(null) } else setMsg({ kind: 'info', text: REWARDS_NOT_READY }) })
    .catch((e) => setMsg({ kind: 'error', text: (e as Error).message })), [])
  // Asked again on every page, because the counter or another phone may have changed something.
  useEffect(() => { load() }, [load, path])
  const refresh = () => { onChanged(); return load() }

  if (part === 'manage') return can(me, 'rewards.manage') ? <ManageRewards /> : <p>You don't have permission to open this page.</p>
  if (msg && !data) return <Alert kind={msg.kind}>{msg.text}</Alert>
  if (!data) return <p className="text-slate-500">Loading…</p>
  if (part === 'counter') return data.counter ? <RewardsCounter as={data.counter} /> : <p>You don't have permission to open this page.</p>
  const back = <a href="#rewards" className={link}>‹ All rewards</a>
  if (part === 'swap') {
    const r = data.rewards.find((x) => x.id === id)
    return <div className="space-y-4">{back}{r ? <Swap key={`${r.id} ${r.rev}`} r={r} data={data} refresh={refresh} companyLink={opensCompanies(me)} /> : <Alert kind="info">This isn't offered any more.</Alert>}</div>
  }
  if (part === 'mine') {
    const c = data.mine.find((x) => x.id === id)
    return <div className="space-y-4">{back}{c ? <Voucher c={c} refresh={refresh} /> : <Alert kind="info">This isn't there any more.</Alert>}</div>
  }

  const open = data.mine.filter((c) => c.state === 'open')
  const past = data.mine.filter((c) => c.state !== 'open')
  const club = data.rewards.filter((r) => !r.partner), partners = data.rewards.filter((r) => r.partner)
  return (
    <div className="space-y-8">
      <OfferTabs me={me} on="rewards" />
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold">Use your points</h1>
          <p className="mt-1 text-sm text-slate-600">You have <strong className="text-slate-900">{formatPoints(data.balance)} points</strong>.</p>
        </div>
        <div className="flex flex-wrap gap-x-4 gap-y-1">
          {data.counter && <a href="#rewards/counter" className={link}>Confirm a code</a>}
          {can(me, 'rewards.manage') && <a href="#rewards/manage" className={link}>Change rewards and partners</a>}
        </div>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {open.length > 0 && (
        <section aria-labelledby="yours">
          <h2 id="yours" className="text-lg font-semibold">Ready to use</h2>
          <ul className="mt-3 space-y-3">{open.map((c) => <li key={c.id}><ClaimLine c={c} /></li>)}</ul>
        </section>
      )}
      {data.club && <Rewards title="From the club" none="No club rewards right now." list={club} balance={data.balance} />}
      {data.partners && <Rewards title="From partners" none="No partner offers right now." list={partners} balance={data.balance} />}
      {!data.club && !data.partners && <Alert kind="info">Swapping points is turned off for now.{open.length > 0 && ' What you already have can still be used.'}</Alert>}
      {past.length > 0 && (
        <details>
          <summary className="cursor-pointer text-sm font-semibold text-slate-700">Used, cancelled and ended ({past.length})</summary>
          <ul className="mt-3 space-y-3">{past.map((c) => <li key={c.id}><ClaimLine c={c} /></li>)}</ul>
        </details>
      )}
      <p className="text-xs text-slate-500">Points are free and have no money value. They are used up when you swap them. If you buy something from a partner, you pay the partner directly.</p>
    </div>
  )
}

function Rewards({ title, none, list, balance }: { title: string; none: string; list: Reward[]; balance: number }) {
  return (
    <section>
      <h2 className="text-lg font-semibold">{title}</h2>
      {!list.length && <p className="mt-2 text-sm text-slate-500">{none}</p>}
      <ul className="mt-3 grid gap-4 sm:grid-cols-2">
        {list.map((r) => {
          const no = whyNotSwap(r, balance)
          return (
            <li key={r.id}>
              <a href={`#rewards/swap/${r.id}`} className="block h-full rounded-2xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600">
                <Card className="flex h-full flex-col gap-1 !p-5 transition hover:border-brand-600">
                  <h3 className="font-semibold break-words text-brand-900">{r.title}</h3>
                  {r.partner && <p className="text-sm break-words text-slate-600">{r.partner}</p>}
                  {r.about && <p className="line-clamp-2 text-sm break-words text-slate-600">{r.about}</p>}
                  <p className="mt-auto pt-2 text-lg font-bold text-brand-700">{formatPoints(r.points)} points</p>
                  {no ? <p className="text-xs font-medium text-slate-500">{no}</p> : r.left !== null && r.left <= 5 && <p className="text-xs font-medium text-amber-800">Only {r.left} left</p>}
                </Card>
              </a>
            </li>
          )
        })}
      </ul>
    </section>
  )
}

const states: Record<ClaimState, { tag: string; look: string }> = {
  open: { tag: 'Ready to use', look: 'bg-green-100 text-green-800' },
  used: { tag: 'Used', look: 'bg-slate-100 text-slate-700' },
  cancelled: { tag: 'Cancelled, points returned', look: 'bg-slate-100 text-slate-700' },
  ended: { tag: 'Ended', look: 'bg-amber-100 text-amber-800' },
}
export function ClaimTag({ state }: { state: ClaimState }) {
  return <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold ${states[state].look}`}>{states[state].tag}</span>
}

function ClaimLine({ c }: { c: Claim }) {
  return (
    <a href={`#rewards/mine/${c.id}`} className="block rounded-2xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600">
      <Card className="flex flex-wrap items-center justify-between gap-2 !p-4 transition hover:border-brand-600">
        <div className="min-w-0">
          <p className="font-semibold break-words">{c.title}</p>
          <p className="text-sm break-words text-slate-600">{c.partner ?? 'From the club'}{(c.state === 'open' || c.state === 'ended') && ` · ${c.state === 'open' ? 'use it by' : 'ended'} ${dayText(c.use_by)}`}</p>
        </div>
        <ClaimTag state={c.state} />
      </Card>
    </a>
  )
}

function Part({ title, children }: { title: string; children: ReactNode }) {
  return <div><h2 className="text-sm font-semibold text-slate-900">{title}</h2><p className="mt-1 text-sm whitespace-pre-line break-words text-slate-700">{children}</p></div>
}

function Swap({ r, data, refresh, companyLink }: { r: Reward; data: RewardsHome; refresh: () => Promise<void>; companyLink: boolean }) {
  const [pin, setPin] = useState('')
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  // While it runs the numbers may change already.
  const no = busy ? null : whyNotSwap(r, data.balance)

  async function submit(e: FormEvent) {
    e.preventDefault()
    if (busy) return
    if (!/^\d{6}$/.test(pin)) { setErr('Enter your 6-digit points PIN.'); return }
    setErr(''); setBusy(true)
    try {
      const done = await keys.run([r.id, r.rev], (key) => backend.swapReward(r.id, r.rev, pin, key))
      await refresh()
      // replace: Back goes to the list, not to a form for a second swap.
      window.location.replace(`#rewards/mine/${done.claim.id}`)
    } catch (x) {
      setErr((x as Error).message); setPin(''); setBusy(false)
      if (!['wrong_pin', 'pin_locked', 'network'].includes(codeOf(x))) refresh()
    }
  }
  return (
    <Card className="max-w-2xl space-y-5">
      <div>
        <h1 className="text-2xl font-bold break-words">{r.title}</h1>
        {r.partner && <p className="mt-1 text-sm break-words text-slate-600">{r.partner}{companyLink && r.company_id && <> · <a href={`#companies/${r.company_id}`} className="font-medium text-brand-700 underline">See the company</a></>}</p>}
        <p className="mt-2 text-2xl font-bold text-brand-700">{formatPoints(r.points)} points</p>
      </div>
      {r.about && <p className="whitespace-pre-line break-words text-slate-700">{r.about}</p>}
      {r.how_to_use && <Part title="How to use it">{r.how_to_use}</Part>}
      {r.partner_about && <Part title="Where">{r.partner_about}</Part>}
      <ul className="list-disc space-y-1 pl-5 text-sm text-slate-600">
        <li>If you swap today, use it by {dayText(r.use_by)}.</li>
        {r.per_member !== null && <li>{r.per_member === 1 ? 'One' : `Up to ${r.per_member}`} for each member.</li>}
        {r.left !== null && r.left > 0 && <li>{formatPoints(r.left)} left.</li>}
        <li>{r.partner ? 'After the swap, only the club can cancel it and give the points back.' : 'You can cancel it until it is used, and get your points back.'}</li>
      </ul>
      {err && <Alert kind="error">{err}</Alert>}
      {no ? <Alert kind="info">{no}.</Alert> : !data.pin_set
        ? <Alert kind="info">You need a points PIN first. <a href="#profile" className="font-semibold underline">Set it on your Profile</a></Alert>
        : (
          <form onSubmit={submit} className="space-y-3 border-t border-slate-100 pt-5" noValidate>
            <p className="text-sm text-slate-700">You have {formatPoints(data.balance)} points. After this you have {formatPoints(data.balance - r.points)}.</p>
            <label className="block max-w-xs text-sm font-medium text-slate-700">Your points PIN
              <input type="password" inputMode="numeric" autoComplete="off" maxLength={6} value={pin} onChange={(e) => setPin(e.target.value.replace(/\D/g, ''))}
                className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40" />
            </label>
            <Button type="submit" disabled={busy}>{busy ? 'Swapping…' : `Swap ${formatPoints(r.points)} points`}</Button>
          </form>
        )}
    </Card>
  )
}

function Voucher({ c, refresh }: { c: Claim; refresh: () => Promise<void> }) {
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  async function act(fn: () => Promise<unknown>, done: string) {
    setMsg(null); setBusy(true)
    try { await fn(); setMsg({ kind: 'success', text: done }) }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
    // Also after an error: a lost answer may have worked, and the page then shows it.
    await refresh(); setBusy(false)
  }
  const when = (iso: string) => new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
  return (
    <Card className="max-w-2xl space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0"><h1 className="text-2xl font-bold break-words">{c.title}</h1><p className="mt-1 text-sm break-words text-slate-600">{c.partner ?? 'From the club'}</p></div>
        <ClaimTag state={c.state} />
      </div>
      {c.state === 'open' && (
        <div className="rounded-xl bg-brand-50 p-5 text-center">
          <p className="text-sm text-slate-600">{c.partner ? 'Show this code to the partner or to club staff' : 'Show this code to club staff'}</p>
          <p className="mt-1 font-mono text-3xl font-bold tracking-wider text-brand-900">{showCode(c.code)}</p>
          <p className="mt-1 text-sm font-medium text-slate-700">Use it by {dayText(c.use_by)}</p>
        </div>
      )}
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {c.state === 'used' && c.used_at && <p className="text-sm text-slate-700">Used on {when(c.used_at)}.</p>}
      {c.state === 'cancelled' && c.cancelled_at && <p className="text-sm break-words text-slate-700">Cancelled on {when(c.cancelled_at)}. You got {formatPoints(c.points)} points back.{c.note && ` The club wrote: “${c.note}”`}</p>}
      {c.state === 'ended' && <p className="text-sm text-slate-700">The last day was {dayText(c.use_by)}. Please ask the club if you couldn't use it in time.</p>}
      {c.about && <p className="whitespace-pre-line break-words text-slate-700">{c.about}</p>}
      {c.how_to_use && <Part title="How to use it">{c.how_to_use}</Part>}
      {c.partner_about && <Part title="Where">{c.partner_about}</Part>}
      <p className="text-xs text-slate-500">Swapped for {formatPoints(c.points)} points on {when(c.swapped_at)}. Code {showCode(c.code)}.</p>
      {(c.use_now || c.own_cancel) && (
        <div className="space-y-2 border-t border-slate-100 pt-5">
          {c.use_now && <>
            <p className="text-sm text-slate-600">At {c.partner} now, and they can't check the code? Press this while they watch.</p>
            <AskButton disabled={busy} ask={`Mark "${c.title}" as used now? Only do this in front of ${c.partner}. You can't use it again after this.`} onYes={() => act(() => backend.useRewardNow(c.id), 'Used. Show this page to the partner.')}>Use now</AskButton>
          </>}
          {c.own_cancel && <AskButton disabled={busy} ask={`Cancel "${c.title}" and get ${formatPoints(c.points)} points back?`} onYes={() => act(() => backend.cancelReward(c.id, null), 'Cancelled. Your points are back.')}>Cancel and get my points back</AskButton>}
        </div>
      )}
    </Card>
  )
}

/** On Home, for members who can swap points or still have something to use. */
export function RewardsHomeCard({ open }: { open: number }) {
  return (
    <Card className="flex flex-wrap items-center justify-between gap-4">
      <div>
        <h2 className="text-lg font-semibold">{open ? `You have ${open} ${open === 1 ? 'reward' : 'rewards'} to use` : 'Use your points'}</h2>
        <p className="mt-1 text-sm text-slate-600">Swap points for rewards from the club and offers from partners.</p>
      </div>
      <a href="#rewards" className={btnLink}>See rewards</a>
    </Card>
  )
}

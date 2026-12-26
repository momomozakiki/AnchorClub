import { useEffect, useState, type ReactNode } from 'react'
import { backend } from '../data/backend'
import type { MemberStatus, PointAccount, Profile } from '../data/types'
import { countryName } from '../domain/countries'
import { formatPoints, MEMBERSHIP_TYPES, membershipLabel, parsePoints, type MembershipType } from '../domain/membership'
import { can } from '../domain/permissions'
import { RequestKeys } from '../domain/requestKey'
import type { PointReason } from '../domain/rewards'
import { cardIdOf, changedMeanwhile, draftChanges, draftOf, EARTH_CARD_TIP, statusLabel, type Draft } from '../domain/memberEdit'
import { stockError, topUpError } from '../domain/topups'
import { CountrySelect } from './country'
import { Alert, Button, MemberElement } from './kit'
import { Modal, TipLabel } from './memberTable'

export function StatusTag({ status }: { status: MemberStatus }) {
  const tone = { pending: 'bg-amber-100 text-amber-800', approved: 'bg-green-100 text-green-800', rejected: 'bg-red-100 text-red-800' }[status]
  return <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${tone}`}>{statusLabel[status]}</span>
}

type Action = 'approve' | 'reject' | 'makeAdmin' | 'removeAdmin' | 'reset'

/**
 * One member's full details. Opens read-only; Edit turns the three editable fields into lists and shows what will
 * change; Save writes only the fields that changed, after checking nobody else changed them meanwhile. Each action
 * asks once, in the pop-up, before it runs. Results and errors show inside the pop-up.
 */
export function MemberDetails({ member, me, account, myAccount, onClose, onChanged, onPoints, onReset, resetBusy }: {
  member: Profile
  me: Profile
  /** undefined: balances not available (database step 009 not run). */
  account: PointAccount | undefined
  /** The logged-in admin's own account (for their top-up stock). */
  myAccount: PointAccount | undefined
  /** Reload the points balances after a top-up. */
  onPoints: () => void
  onClose: () => void
  /** Reload the list after a change; resolves with the fresh list. */
  onChanged: () => Promise<Profile[]>
  /** Starts a password reset (the result shows in its own pop-up). */
  onReset: (c: Profile) => void
  resetBusy: boolean
}) {
  const c = member
  const [mode, setMode] = useState<'view' | 'edit'>('view')
  const [opened, setOpened] = useState<Draft>(() => draftOf(c)) // the values when Edit was pressed
  const [draft, setDraft] = useState<Draft>(() => draftOf(c))
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success' | 'info'; text: string } | null>(null)
  const [asking, setAsking] = useState<Action | 'discard' | null>(null)
  // The top-up form that is open, if any.
  const [points, setPoints] = useState<'topUp' | 'stock' | null>(null)
  const changes = draftChanges(opened, draft)
  const isMe = c.id === me.id

  function startEdit() { const d = draftOf(c); setOpened(d); setDraft(d); setMsg(null); setMode('edit') }
  function cancelEdit() { setDraft(opened); setMode('view'); setAsking(null) }
  // Closing with unsaved changes asks first.
  function close() { if (mode === 'edit' && changes.length) setAsking('discard'); else onClose() }

  async function save() {
    if (!changes.length) return
    setBusy(true); setMsg(null)
    try {
      // Someone else may have changed this member since Edit was pressed: don't overwrite it without them knowing.
      const fresh = (await onChanged()).find((x) => x.id === c.id)
      if (!fresh) throw new Error('This member is no longer in the list.')
      const moved = changedMeanwhile(opened, draftOf(fresh), draft)
      if (moved.length) {
        setOpened(draftOf(fresh)); setDraft(draftOf(fresh))
        setMsg({ kind: 'error', text: `Not saved: someone else changed ${moved.map((m) => `${m.label} to ${m.to}`).join(' and ')} while you were editing. Check the new values and edit again.` })
        return
      }
      const done: string[] = []
      for (const ch of changes) {
        try {
          if (ch.key === 'nationality') await backend.setNationality(c.id, draft.nationality || null)
          if (ch.key === 'membershipType') await backend.setMembershipType(c.id, draft.membershipType)
          done.push(ch.label)
        } catch (e) {
          await onChanged()
          setMsg({ kind: 'error', text: `${done.length ? `Saved ${done.join(' and ')}. ` : ''}Couldn't save ${ch.label}: ${(e as Error).message}` })
          return
        }
      }
      await onChanged()
      setMode('view')
      setMsg({ kind: 'success', text: `Saved: ${done.join(', ')}. It's in Recent changes.` })
    } catch (e) {
      setMsg({ kind: 'error', text: (e as Error).message })
    } finally { setBusy(false) }
  }

  const actionText: Record<Action, { ask: string; yes: string; done: string }> = {
    approve: { ask: `Approve ${c.name}? They can log in and see the offers for their element.`, yes: 'Approve', done: `${c.name} is approved.` },
    reject: { ask: `Reject ${c.name}? They won't be able to log in, and companies they listed go off view. You can approve them later.`, yes: 'Reject', done: `${c.name} is rejected.` },
    makeAdmin: { ask: `Make ${c.name} an admin? They will see every member's details and can change elements, promos and admins.`, yes: 'Make admin', done: `${c.name} is now an admin.` },
    removeAdmin: { ask: `Remove admin access from ${c.name}?`, yes: 'Remove admin', done: `${c.name} is no longer an admin.` },
    reset: { ask: `Reset ${c.name}'s password? Their current password stops working. You'll get a temporary password to send them on WhatsApp, and they must choose a new one when they log in.`, yes: 'Reset password', done: '' },
  }
  async function runAction(a: Action) {
    setAsking(null); setMsg(null)
    if (a === 'reset') { onReset(c); return }
    setBusy(true)
    try {
      if (a === 'approve') await backend.setStatus(c.id, 'approved')
      if (a === 'reject') await backend.setStatus(c.id, 'rejected')
      if (a === 'makeAdmin') await backend.setAdmin(c.id, true)
      if (a === 'removeAdmin') await backend.setAdmin(c.id, false)
      await onChanged()
      setMsg({ kind: 'success', text: actionText[a].done })
    } catch (e) {
      setMsg({ kind: 'error', text: (e as Error).message })
    } finally { setBusy(false) }
  }

  // Which actions this person may take on this member: their permissions (Settings > Permissions) and the
  // member rules. The database checks the same. A Super Admin's status and admin access change only in Supabase.
  const actions: Action[] = []
  if (can(me, 'members.approve') && !isMe && !c.isSuperAdmin && c.status !== 'approved') actions.push('approve')
  if (can(me, 'members.approve') && !isMe && !c.isSuperAdmin && c.status === 'pending') actions.push('reject')
  if (can(me, 'members.admin') && !isMe && !c.isAdmin && c.status === 'approved') actions.push('makeAdmin')
  if (can(me, 'members.admin') && !isMe && c.isAdmin && !c.isSuperAdmin) actions.push('removeAdmin')
  const mayTopUp = me.isSuperAdmin || can(me, 'points.topup') || can(me, 'points.take_back')
  const canTopUp = mayTopUp && !isMe && c.status === 'approved' && !!account
  const canStock = can(me, 'points.create') && !isMe && c.isAdmin && !c.isSuperAdmin && c.status === 'approved' && !!account
  if (can(me, 'members.reset_password') && !isMe && !c.isAdmin && c.status === 'approved') actions.push('reset')
  // A Super Admin has all elements, so theirs isn't set.
  const mayEdit = { nationality: can(me, 'members.edit_details'), membershipType: can(me, 'members.set_type') && !c.isSuperAdmin }

  const select = 'w-full max-w-[13rem] rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-base sm:text-sm'
  const editing = mode === 'edit'
  const groups: { title: string; lines: { label: string; tip?: string; value: ReactNode; edit?: boolean }[] }[] = [
    { title: 'Member details', lines: [
      { label: 'Card ID', tip: EARTH_CARD_TIP, value: <span className="font-mono">{cardIdOf(c)}</span> },
      { label: 'Email', value: c.email },
      { label: 'Phone No', value: c.phone },
      { label: 'Nationality', edit: editing && mayEdit.nationality, value: editing && mayEdit.nationality
        ? <CountrySelect aria-label="Nationality" placeholder="Not set" value={draft.nationality} onChange={(e) => setDraft({ ...draft, nationality: e.target.value })} className={select} />
        : countryName(c.nationality) || <span className="text-slate-400">Not set</span> },
    ] },
    { title: 'Points', lines: [
      { label: 'Points balance', value: <span className="font-semibold tabular-nums">{account ? formatPoints(account.balance) : '—'}{account?.frozen && <span className="ml-2 rounded-full bg-slate-200 px-2 py-0.5 text-xs font-semibold text-slate-700">Frozen</span>}</span> },
      ...(c.isAdmin && !c.isSuperAdmin && account ? [{ label: 'Top-up stock', value: <span className="tabular-nums">{formatPoints(account.stock)}</span> }] : []),
    ] },
    { title: 'Membership', lines: [
      { label: 'Membership', edit: editing && mayEdit.membershipType, value: editing && mayEdit.membershipType
        ? <select aria-label="Membership" value={draft.membershipType} onChange={(e) => setDraft({ ...draft, membershipType: e.target.value as MembershipType })} className={select}>
            {MEMBERSHIP_TYPES.map((t) => <option key={t} value={t}>{membershipLabel[t]}</option>)}
          </select>
        : <MemberElement p={c} size={28} /> },
    ] },
    { title: 'Account', lines: [
      { label: 'Status', value: <StatusTag status={c.status} /> },
      { label: 'Admin', value: c.isDeveloper ? 'Yes, Developer' : c.isSuperAdmin ? 'Yes, Super Admin' : c.isAdmin ? 'Yes' : 'No' },
      { label: 'Joined', value: new Date(c.registeredAt).toLocaleDateString() },
      { label: 'Consent given', value: new Date(c.consentAt).toLocaleDateString() },
      { label: 'Member UUID', value: <span className="break-all font-mono text-xs">{c.id}</span> },
    ] },
  ]

  const ask = asking && asking !== 'discard' ? actionText[asking] : null
  return (
    <Modal page backLabel="Clients" onClose={close} title={<>{c.name}{isMe && <span className="ml-1 text-xs font-normal text-slate-500">(you)</span>}</>}>
      {editing && <p className="mt-1 text-sm text-slate-600">Editing. Nothing changes until you press Save. The element decides which promo codes the member gets; it doesn't change their points.</p>}
      {msg && <div className="mt-3"><Alert kind={msg.kind}>{msg.text}</Alert></div>}

      <div className="mt-3 space-y-3">
        {groups.map((g) => (
          <section key={g.title} aria-label={g.title} className="rounded-xl border border-slate-200 bg-white px-3 py-2">
            <h3 className="mb-0.5 text-xs font-semibold text-brand-700">{g.title}</h3>
            <dl className="text-sm leading-6">
              {g.lines.map(({ label, tip, value, edit }) => (
                <div key={label} className={`flex items-center gap-1.5 py-0.5 ${edit ? '-mx-1 rounded bg-brand-50 px-1' : ''}`}>
                  <dt className="w-[7.25rem] shrink-0 text-[13px] text-slate-500">{tip ? <TipLabel label={label} tip={tip} /> : label}</dt>
                  <span aria-hidden="true" className="text-slate-400">:</span>
                  <dd className="min-w-0 flex-1 break-words text-slate-900">{value}</dd>
                </div>
              ))}
            </dl>
          </section>
        ))}
      </div>

      {editing ? (
        <div className="sticky bottom-0 -mx-4 mt-4 border-t border-slate-200 bg-white px-4 pb-3 pt-3">
          {changes.length ? (
            <div className="text-sm">
              <p className="font-medium">You're changing:</p>
              <ul className="mt-1 space-y-0.5 text-slate-700">
                {changes.map((ch) => <li key={ch.key}>{ch.label}: {ch.from} → <b>{ch.to}</b></li>)}
              </ul>
            </div>
          ) : <p className="text-sm text-slate-500">No changes yet.</p>}
          {asking === 'discard' ? (
            <div className="mt-3 rounded-lg bg-amber-50 p-3 text-sm text-amber-900">
              <p>Close without saving your changes?</p>
              <div className="mt-2 flex gap-2">
                <Button variant="ghost" onClick={() => setAsking(null)}>Keep editing</Button>
                <Button variant="ghost" onClick={onClose}>Close without saving</Button>
              </div>
            </div>
          ) : (
            <div className="mt-3 flex gap-2">
              <Button onClick={save} disabled={busy || !changes.length}>{busy ? 'Saving…' : 'Save changes'}</Button>
              <Button variant="ghost" onClick={cancelEdit} disabled={busy}>Cancel</Button>
            </div>
          )}
        </div>
      ) : (
        <div className="mt-4">
          {(mayEdit.nationality || mayEdit.membershipType) && <Button onClick={startEdit} disabled={busy}>Edit details</Button>}
          {(canTopUp || canStock) && (
            <section aria-label="Points actions" className="mt-4">
              <h3 className="mb-2 text-xs font-semibold text-brand-700">Points</h3>
              {points ? (
                <TopUpForm kind={points} member={c} me={me} account={account!} myAccount={myAccount}
                  onCancel={() => setPoints(null)}
                  onDone={(text) => { setPoints(null); setMsg({ kind: 'success', text }); onPoints() }} />
              ) : (
                <div className="flex flex-wrap gap-2">
                  {canTopUp && <Button variant="ghost" onClick={() => { setMsg(null); setAsking(null); setPoints('topUp') }} disabled={busy}>Top up points</Button>}
                  {canStock && <Button variant="ghost" onClick={() => { setMsg(null); setAsking(null); setPoints('stock') }} disabled={busy}>Give top-up stock</Button>}
                </div>
              )}
            </section>
          )}
          {actions.length > 0 && (
            <section aria-label="Actions" className="mt-4">
              <h3 className="mb-2 text-xs font-semibold text-brand-700">Actions</h3>
              {ask ? (
                <div className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">
                  <p>{ask.ask}</p>
                  <div className="mt-2 flex gap-2">
                    <Button onClick={() => runAction(asking as Action)} disabled={busy}>{ask.yes}</Button>
                    <Button variant="ghost" onClick={() => setAsking(null)}>Cancel</Button>
                  </div>
                </div>
              ) : (
                <div className="flex flex-wrap gap-2">
                  {actions.map((a) => (
                    <Button key={a} variant="ghost" onClick={() => { setMsg(null); setAsking(a) }} disabled={busy || (a === 'reset' && resetBusy)}
                      className={a === 'approve' ? '!border-brand-600 !text-brand-700' : ''}>
                      {a === 'reset' && resetBusy ? 'Resetting…' : actionText[a].yes}
                    </Button>
                  ))}
                </div>
              )}
            </section>
          )}
          {isMe && <p className="mt-3 text-xs text-slate-500">You can't approve, reject, remove admin access from or reset the password of your own account.</p>}
        </div>
      )}
    </Modal>
  )
}

// Kept while the site is open, so closing the form after a lost answer and trying again is still the same try.
const keys = new RequestKeys()

/**
 * Top up a member's points, or (Super Admin) give an admin top-up stock. Shows where the points come from
 * and asks for the admin's points PIN, like the phone app. The database checks everything again.
 */
function TopUpForm({ kind, member, me, account, myAccount, onCancel, onDone }: {
  kind: 'topUp' | 'stock'
  member: Profile
  me: Profile
  account: PointAccount
  myAccount: PointAccount | undefined
  onCancel: () => void
  onDone: (text: string) => void
}) {
  const [take, setTake] = useState(false)
  const [amountText, setAmountText] = useState('')
  const [reason, setReason] = useState('')
  const [pin, setPin] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState('')
  const sa = me.isSuperAdmin
  // Giving points needs a reason from the club's list. Null: that database step isn't there yet, so any words will do.
  const [reasons, setReasons] = useState<PointReason[] | null>([])
  useEffect(() => {
    if (kind === 'topUp') backend.pointReasons().then((l) => setReasons(l && l.filter((r) => r.on))).catch((e) => setErr((e as Error).message))
  }, [kind])
  const myStock = myAccount?.stock ?? 0
  const stockMode = kind === 'stock'
  const choose = !stockMode && !take && reasons !== null

  const source = stockMode
    ? `Top-up stock for ${member.name}. They hold ${formatPoints(account.stock)} now and can only use it to top up members.`
    : sa
      ? 'As Super Admin, a top-up creates new points and taking back deletes them.'
      : `Comes from your top-up stock: ${formatPoints(myStock)} points. You can take back only what you topped up to this member.`

  async function submit() {
    setErr('')
    const n = parsePoints(amountText)
    if (n === null || n < 1) { setErr('Enter the number of points.'); return }
    const amount = take ? -n : n
    if (choose && !reason) { setErr('Choose a reason.'); return }
    // given isn't known here: the database checks it; 0 would wrongly block taking back.
    const problem = stockMode
      ? stockError({ superAdmin: sa, self: false, targetIsAdmin: true, targetStock: account.stock, amount, reason, pin })
      : topUpError({ superAdmin: sa, myStock, given: Number.MAX_SAFE_INTEGER, balance: account.balance, self: false, amount, reason, pin })
    if (problem) { setErr(problem); return }
    setBusy(true)
    try {
      if (stockMode) {
        const r = await keys.run(['stock', member.id, amount, reason.trim()], (key) => backend.setAdminStock(member.id, amount, reason.trim(), pin, key))
        onDone(`${take ? 'Took back' : 'Gave'} ${formatPoints(n)} points of top-up stock. ${member.name} now holds ${formatPoints(r.stock)}.`)
      } else {
        const r = await keys.run(['points', member.id, amount, reason.trim()], (key) => backend.topUpPoints(member.id, amount, reason.trim(), pin, key))
        onDone(`${take ? 'Took back' : 'Topped up'} ${formatPoints(n)} points. ${member.name}'s balance is now ${formatPoints(r.balance)}.`
          + (r.stock === null ? '' : ` Your top-up stock: ${formatPoints(r.stock)}.`))
      }
    } catch (e) {
      setErr((e as Error).message)
    } finally { setBusy(false); setPin('') }
  }

  const input = 'w-full rounded-lg border border-slate-300 px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 sm:text-sm'
  return (
    <form className="space-y-2 rounded-lg border border-slate-200 bg-slate-50 p-3 text-sm" onSubmit={(e) => { e.preventDefault(); submit() }}>
      <p className="text-slate-700">{source}</p>
      <div role="radiogroup" aria-label="Top up or take back" className="flex gap-2">
        {[false, true].map((t) => (
          <button key={String(t)} type="button" role="radio" aria-checked={take === t} onClick={() => { if (t !== take) setReason(''); setTake(t) }}
            className={`rounded-full border px-3 py-1 text-xs font-semibold ${take === t ? 'border-brand-600 bg-brand-600 text-white' : 'border-slate-300 bg-white text-slate-700'}`}>
            {t ? 'Take back' : stockMode ? 'Give' : 'Top up'}
          </button>
        ))}
      </div>
      <label className="block">Points<input aria-label="Points" inputMode="numeric" value={amountText} onChange={(e) => setAmountText(e.target.value)} className={input} /></label>
      {choose ? (
        <label className="block">Reason
          <select aria-label="Reason" value={reason} className={`${input} bg-white`} onChange={(e) => {
            const usual = reasons.find((r) => r.label === e.target.value)?.usual_points
            // The usual number, unless something else was typed.
            if (usual && (!amountText.trim() || reasons.some((r) => r.usual_points && String(r.usual_points) === amountText))) setAmountText(String(usual))
            setReason(e.target.value)
          }}>
            <option value="">Choose a reason</option>
            {reasons.map((r) => <option key={r.id} value={r.label}>{r.label}</option>)}
          </select>
        </label>
      ) : <label className="block">Reason<input aria-label="Reason" maxLength={200} value={reason} onChange={(e) => setReason(e.target.value)} className={input} /></label>}
      <label className="block">Your points PIN<input aria-label="Your points PIN" type="password" inputMode="numeric" autoComplete="off" maxLength={6} value={pin}
        onChange={(e) => setPin(e.target.value.replace(/\D/g, ''))} className={input} /></label>
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex gap-2 pt-1">
        <Button type="submit" disabled={busy}>{busy ? 'Saving…' : take ? 'Confirm take back' : stockMode ? 'Give stock' : 'Confirm top-up'}</Button>
        <Button type="button" variant="ghost" onClick={onCancel} disabled={busy}>Cancel</Button>
      </div>
      <p className="text-xs text-slate-500">Each top-up is saved in the points history with your name, and nobody can change it.</p>
    </form>
  )
}

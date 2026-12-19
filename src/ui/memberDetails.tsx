import { useState, type ReactNode } from 'react'
import { backend } from '../data/backend'
import type { MemberStatus, PointAccount, Profile } from '../data/types'
import { countryName } from '../domain/countries'
import { formatPoints, MEMBERSHIP_TYPES, membershipLabel, type MembershipType } from '../domain/membership'
import { cardIdOf, changedMeanwhile, draftChanges, draftOf, EARTH_CARD_TIP, statusLabel, type Draft } from '../domain/memberEdit'
import { TIERS, tierLabel, type Tier } from '../domain/tiers'
import { CountrySelect } from './country'
import { Alert, Button } from './kit'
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
export function MemberDetails({ member, me, account, typePoints, onClose, onChanged, onReset, resetBusy }: {
  member: Profile
  me: Profile
  /** undefined: balances not available (database step 009 not run). */
  account: PointAccount | undefined
  typePoints: number | null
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
          if (ch.key === 'tier') await backend.setTier(c.id, draft.tier)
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
    approve: { ask: `Approve ${c.name}? They can log in and see offers for their tier.`, yes: 'Approve', done: `${c.name} is approved.` },
    reject: { ask: `Reject ${c.name}? They won't be able to log in. You can approve them later.`, yes: 'Reject', done: `${c.name} is rejected.` },
    makeAdmin: { ask: `Make ${c.name} an admin? They will see every member's details and can change tiers, promos and admins.`, yes: 'Make admin', done: `${c.name} is now an admin.` },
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

  // Which actions this admin may take on this member (the database checks the same).
  const actions: Action[] = []
  if (!isMe && c.status !== 'approved') actions.push('approve')
  if (!isMe && c.status === 'pending') actions.push('reject')
  if (!isMe && !c.isAdmin && c.status === 'approved') actions.push('makeAdmin')
  if (!isMe && c.isAdmin) actions.push('removeAdmin')
  if (!isMe && !c.isAdmin && c.status === 'approved') actions.push('reset')

  const select = 'w-full max-w-[13rem] rounded-lg border border-slate-300 bg-white px-2 py-1.5 text-base sm:text-sm'
  const editing = mode === 'edit'
  const groups: { title: string; lines: { label: string; tip?: string; value: ReactNode; edit?: boolean }[] }[] = [
    { title: 'Member details', lines: [
      { label: 'Card ID', tip: EARTH_CARD_TIP, value: <span className="font-mono">{cardIdOf(c)}</span> },
      { label: 'Email', value: c.email },
      { label: 'Phone No', value: c.phone },
      { label: 'Nationality', edit: editing, value: editing
        ? <CountrySelect aria-label="Nationality" placeholder="Not set" value={draft.nationality} onChange={(e) => setDraft({ ...draft, nationality: e.target.value })} className={select} />
        : countryName(c.nationality) || <span className="text-slate-400">Not set</span> },
    ] },
    { title: 'Points', lines: [
      { label: 'Points balance', value: <span className="font-semibold tabular-nums">{account ? formatPoints(account.balance) : '—'}{account?.frozen && <span className="ml-2 rounded-full bg-slate-200 px-2 py-0.5 text-xs font-semibold text-slate-700">Frozen</span>}</span> },
      { label: 'Membership points', value: <span className="tabular-nums">{typePoints === null ? '—' : formatPoints(typePoints)}</span> },
    ] },
    { title: 'Membership', lines: [
      { label: 'Membership', edit: editing, value: editing
        ? <select aria-label="Membership" value={draft.membershipType} onChange={(e) => setDraft({ ...draft, membershipType: e.target.value as MembershipType })} className={select}>
            {MEMBERSHIP_TYPES.map((t) => <option key={t} value={t}>{membershipLabel[t]}</option>)}
          </select>
        : membershipLabel[c.membershipType] },
      { label: 'Tier', edit: editing, value: editing
        ? <select aria-label="Tier" value={draft.tier} onChange={(e) => setDraft({ ...draft, tier: e.target.value as Tier })} className={select}>
            {TIERS.map((t) => <option key={t} value={t}>{tierLabel[t]}</option>)}
          </select>
        : tierLabel[c.tier] },
    ] },
    { title: 'Account', lines: [
      { label: 'Status', value: <StatusTag status={c.status} /> },
      { label: 'Admin', value: c.isAdmin ? 'Yes' : 'No' },
      { label: 'Joined', value: new Date(c.registeredAt).toLocaleDateString() },
      { label: 'Consent given', value: new Date(c.consentAt).toLocaleDateString() },
      { label: 'Member UUID', value: <span className="break-all font-mono text-xs">{c.id}</span> },
    ] },
  ]

  const ask = asking && asking !== 'discard' ? actionText[asking] : null
  return (
    <Modal page backLabel="Clients" onClose={close} title={<>{c.name}{isMe && <span className="ml-1 text-xs font-normal text-slate-500">(you)</span>}</>}>
      {editing && <p className="mt-1 text-sm text-slate-600">Editing. Nothing changes until you press Save.</p>}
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
          <Button onClick={startEdit} disabled={busy}>Edit details</Button>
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

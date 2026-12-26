import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { config, isDemoMode } from '../config'
import { backend } from '../data/backend'
import { newsDate } from '../domain/news'
import { roleLabel } from '../domain/permissions'
import { cleanCode, cleanRecoveryCode, codesWarning, recoveryFile, spaced, type TwoStep, type TwoStepPerson, type TwoStepScreen, type TwoStepStaff } from '../domain/twoStep'
import type { Profile } from '../data/types'
import { Alert, Button, Card, Field } from './kit'

// Two-step login for staff: a code from an authenticator app on their phone, after the password.
// The database gives staff rights only after it (step 022); these screens ask, explain and help.

const message = (e: unknown) => (e as Error).message
const codeBox = { inputMode: 'numeric' as const, autoComplete: 'one-time-code', maxLength: 7, placeholder: '123 456' }

/** One text box and a button that asks the server something. */
function CodeForm({ id, label, action, busyText, run, box = codeBox, clean, problem, children }: {
  id: string; label: string; action: string; busyText: string; run: (code: string) => Promise<void>
  box?: React.InputHTMLAttributes<HTMLInputElement>; clean: (typed: string) => string | null; problem: string; children?: ReactNode
}) {
  const [typed, setTyped] = useState('')
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  async function submit(e: FormEvent) {
    e.preventDefault()
    const code = clean(typed)
    if (!code) { setErr(problem); return }
    setBusy(true); setErr('')
    try { await run(code) } catch (x) { setErr(message(x)); setTyped('') } finally { setBusy(false) }
  }
  return (
    <form onSubmit={submit} className="space-y-4" noValidate>
      <Field id={id} label={label} value={typed} onChange={(e) => setTyped(e.target.value)} {...box} />
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>{busy ? busyText : action}</Button>{children}</div>
    </form>
  )
}

/** Scan, type the first code. */
function SetUp({ onDone, onCancel }: { onDone: () => Promise<unknown>; onCancel?: () => void }) {
  const [start, setStart] = useState<{ id: string; qr: string; secret: string } | null>(null)
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  async function begin() {
    setBusy(true); setErr('')
    try { setStart(await backend.startTwoStep('Phone')) } catch (e) { setErr(message(e)) } finally { setBusy(false) }
  }
  if (!start) return (
    <div className="space-y-3 text-sm text-slate-700">
      <p>You need an authenticator app on your phone, for example <b>Google Authenticator</b>, <b>Microsoft Authenticator</b> or the password app your phone already has. It is free.</p>
      <p>When you finish, your other logins end. Log in again in the phone app.</p>
      {err && <Alert kind="error">{err}</Alert>}
      <div className="flex flex-wrap gap-2">
        <Button type="button" disabled={busy} onClick={begin}>{busy ? 'One moment…' : 'I have the app, start'}</Button>
        {onCancel && <Button type="button" variant="ghost" onClick={onCancel}>Not now</Button>}
      </div>
    </div>
  )
  return (
    <div className="space-y-4 text-sm text-slate-700">
      <p><b>1.</b> In the authenticator app, add an account and scan this code.</p>
      <img src={start.qr} alt="QR code for your authenticator app" width={200} height={200} className="rounded-lg border border-slate-200 bg-white p-2" />
      <details><summary className="cursor-pointer font-medium text-brand-700">I can't scan it</summary>
        <p className="mt-2">Choose "enter a setup key" in the app, and type this key. The kind is "time based".</p>
        <p className="mt-1 select-all break-all rounded bg-slate-50 p-2 font-mono">{spaced(start.secret)}</p>
      </details>
      <p><b>2.</b> The app now shows 6 digits for AnchorClub. Type them here.</p>
      <CodeForm id="two-step-first" label="The 6 digits" action="Finish" busyText="Checking…" clean={cleanCode} problem="Type the 6 digits from the app."
        run={async (code) => { await backend.verifyTwoStep(code, start.id); await onDone() }}>
        {onCancel && <Button type="button" variant="ghost" onClick={onCancel}>Cancel</Button>}
      </CodeForm>
    </div>
  )
}

/** Makes ten codes, shows them once, and goes on only after the person says that they are kept. */
function RecoveryCodes({ email, onDone }: { email: string; onDone: () => Promise<unknown> }) {
  const [codes, setCodes] = useState<string[] | null>(null)
  const [kept, setKept] = useState(false)
  const [copied, setCopied] = useState(false)
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  async function make() {
    setBusy(true); setErr('')
    try { setCodes(await backend.newRecoveryCodes()) } catch (e) { setErr(message(e)) } finally { setBusy(false) }
  }
  const text = codes ? recoveryFile(codes, config.brandName, email, new Date().toLocaleDateString()) : ''
  function save() {
    const url = URL.createObjectURL(new Blob([text], { type: 'text/plain' }))
    const a = document.createElement('a')
    a.href = url; a.download = `${config.brandName.toLowerCase()}-recovery-codes.txt`; a.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  }
  if (!codes) return (
    <div className="space-y-3 text-sm text-slate-700">
      <p>A recovery code lets you in when your phone is lost or broken. You get ten, and each works once.</p>
      {err && <Alert kind="error">{err}</Alert>}
      <Button type="button" disabled={busy} onClick={make}>{busy ? 'Making them…' : 'Make my recovery codes'}</Button>
    </div>
  )
  return (
    <div className="space-y-4 text-sm text-slate-700">
      <p>These show <b>only now</b>. Print them, or save them somewhere that isn't the phone with your authenticator app.</p>
      <ul className="grid grid-cols-2 gap-2 rounded-lg bg-slate-50 p-4 font-mono text-base" aria-label="Recovery codes">{codes.map((c) => <li key={c}>{c}</li>)}</ul>
      <div className="flex flex-wrap gap-2">
        <Button type="button" variant="ghost" onClick={save}>Save as a file</Button>
        <Button type="button" variant="ghost" onClick={() => navigator.clipboard?.writeText(text).then(() => setCopied(true)).catch(() => setErr("Couldn't copy. Please write them down."))}>{copied ? 'Copied ✓' : 'Copy'}</Button>
      </div>
      {err && <Alert kind="error">{err}</Alert>}
      <label className="flex items-center gap-2"><input type="checkbox" checked={kept} onChange={() => setKept(!kept)} className="size-4 accent-brand-600" /> I have kept them in a safe place</label>
      <Button type="button" disabled={!kept} onClick={onDone}>Done</Button>
    </div>
  )
}

/** After the password, before the staff pages. "Not now" goes on with what a member has. */
export function TwoStepGate({ me, screen, onChanged, onSkip }: { me: Profile; screen: TwoStepScreen; onChanged: () => Promise<unknown>; onSkip: () => void }) {
  const [lost, setLost] = useState(false)
  const [note, setNote] = useState('')
  // With a temporary password there is nothing to go on with before the new one.
  const later = !me.mustChangePassword && <button type="button" onClick={onSkip} className="mt-6 block text-sm font-medium text-slate-600 underline">Not now, continue as a member</button>
  return (
    <Card className="mx-auto max-w-md">
      {note && <div className="mb-4"><Alert kind="info">{note}</Alert></div>}
      {screen === 'code' && !lost && <>
        <h1 className="text-2xl font-bold">Your code, please</h1>
        <p className="mb-6 mt-1 text-sm text-slate-600">Hi {me.name.split(' ')[0]}. Open the authenticator app on your phone and type the 6 digits for AnchorClub.</p>
        <CodeForm id="two-step-code" label="The 6 digits" action="Continue" busyText="Checking…" clean={cleanCode} problem="Type the 6 digits from the app."
          run={async (code) => { await backend.verifyTwoStep(code); await onChanged() }}>
          <Button type="button" variant="ghost" onClick={() => setLost(true)}>I don't have my phone</Button>
        </CodeForm>
        {later}
      </>}
      {screen === 'code' && lost && <>
        <h1 className="text-2xl font-bold">Use a recovery code</h1>
        <p className="mb-6 mt-1 text-sm text-slate-600">Type one of the codes you kept when you set this up. It removes your old phone, ends your other logins, and you set up the new phone next.</p>
        <CodeForm id="two-step-recovery" label="Recovery code" action="Use this code" busyText="Checking…" clean={cleanRecoveryCode} problem="A recovery code looks like ABCD-2345."
          box={{ autoComplete: 'off', autoCapitalize: 'characters', spellCheck: false, maxLength: 12, placeholder: 'ABCD-2345' }}
          run={async (code) => { const left = await backend.recoverTwoStep(code); setNote(`Your old phone is removed. ${left} recovery ${left === 1 ? 'code is' : 'codes are'} left.`); await onChanged() }}>
          <Button type="button" variant="ghost" onClick={() => setLost(false)}>Back</Button>
        </CodeForm>
        <p className="mt-6 text-sm text-slate-600">No recovery code either? A Super Admin can remove the old phone under Settings, Two-step login. For a Super Admin, the Developer does it.</p>
        {later}
      </>}
      {screen === 'set_up' && <>
        <h1 className="text-2xl font-bold">Set up two-step login</h1>
        <p className="mb-6 mt-1 text-sm text-slate-600">Staff need it before the staff pages open. A stolen password is then not enough to get in.</p>
        <SetUp onDone={onChanged} />
        {later}
      </>}
      {screen === 'codes' && <>
        <h1 className="text-2xl font-bold">Keep your recovery codes</h1>
        <p className="mb-6 mt-1 text-sm text-slate-600">Two-step login works. One last thing, so that a lost phone never locks you out.</p>
        <RecoveryCodes email={me.email} onDone={onChanged} />
      </>}
    </Card>
  )
}

/** On the Profile page, for staff only. */
export function TwoStepCard({ me, t, onChanged, onAsk }: { me: Profile; t: TwoStep; onChanged: () => Promise<unknown>; onAsk: () => void }) {
  const [part, setPart] = useState<'' | 'set_up' | 'codes'>('')
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  if (!t.on && !(t.setUp && !t.done)) return null
  const done = async () => { setPart(''); await onChanged() }
  async function remove(p: TwoStep['phones'][number]) {
    const last = t.phones.length === 1
    if (!window.confirm(last ? 'Stop using two-step login? Your password alone opens the staff pages again.' : `Remove "${p.name}"? Its codes stop working.`)) return
    setMsg(null)
    try { await backend.removePhone(p.id); await onChanged() } catch (e) { setMsg({ kind: 'error', text: message(e) }) }
  }
  const warning = t.setUp && t.done ? codesWarning(t.codesLeft) : null
  return (
    <Card>
      <h2 className="text-lg font-semibold">Two-step login</h2>
      <p className="mt-1 text-sm text-slate-600">After your password, a code from an app on your phone. Then a stolen password doesn't open the staff pages.</p>
      <div className="mt-4 space-y-4 text-sm">
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        {t.due ? <><Alert kind="info">Your staff pages wait for it.</Alert><Button type="button" onClick={onAsk}>{t.due === 'code' ? 'Type my code' : 'Set it up'}</Button></>
          : t.setUp && !t.done ? <><p>It is turned off for now. Only to change your password you still need the code.</p><Button type="button" variant="ghost" onClick={onAsk}>Type my code</Button></>
            : part === 'set_up' ? <SetUp onDone={done} onCancel={() => setPart('')} />
            : part === 'codes' ? <RecoveryCodes email={me.email} onDone={done} />
              : !t.setUp ? <Button type="button" onClick={() => setPart('set_up')}>Set it up</Button>
                : <>
                  {warning && <Alert kind="info">{warning}</Alert>}
                  <ul className="divide-y divide-slate-100">{t.phones.map((p) => (
                    <li key={p.id} className="flex items-center justify-between gap-3 py-2">
                      <span><b>{p.name}</b><br /><span className="text-xs text-slate-500">since {newsDate(p.since)}</span></span>
                      {(t.phones.length > 1 || !t.required) && <button type="button" onClick={() => remove(p)} className="text-sm font-medium text-red-700 underline">{t.phones.length > 1 ? 'Remove' : 'Stop using it'}</button>}
                    </li>))}
                  </ul>
                  <p className="text-slate-600">{t.codesLeft} of 10 recovery codes left.</p>
                  <div className="flex flex-wrap gap-2">
                    <Button type="button" variant="ghost" onClick={() => setPart('set_up')}>Add another phone</Button>
                    <Button type="button" variant="ghost" onClick={() => setPart('codes')}>Make new recovery codes</Button>
                  </div>
                </>}
      </div>
    </Card>
  )
}

/** Settings > Two-step login, for the Developer and Super Admins. */
export function TwoStepPage() {
  const [d, setD] = useState<TwoStepStaff | null>(null)
  const [missing, setMissing] = useState(false)
  // 'require', or the id of the person being helped.
  const [asking, setAsking] = useState('')
  const [reason, setReason] = useState('')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const load = () => backend.twoStepStaff().then((x) => { if (x) setD(x); else setMissing(true) }).catch((e) => setMsg({ kind: 'error', text: message(e) }))
  useEffect(() => { load() }, [])

  async function act(run: () => Promise<void>, text: string) {
    if (reason.trim().length < 3) { setMsg({ kind: 'error', text: 'Give a reason (at least 3 characters). It is kept with the change.' }); return }
    setBusy(true); setMsg(null)
    try { await run(); setAsking(''); setReason(''); await load(); setMsg({ kind: 'success', text }) } catch (e) { setMsg({ kind: 'error', text: message(e) }) } finally { setBusy(false) }
  }
  const why = (button: string, note: string, run: () => Promise<void>, done: string) => (
    <form className="mt-3 space-y-2 rounded-lg bg-slate-50 p-3" onSubmit={(e) => { e.preventDefault(); act(run, done) }}>
      <p className="text-sm text-slate-700">{note}</p>
      <Field id="two-step-reason" label="Why?" value={reason} maxLength={200} autoFocus onChange={(e) => setReason(e.target.value)} />
      <div className="flex flex-wrap gap-2"><Button type="submit" disabled={busy}>{busy ? 'Saving…' : button}</Button><Button type="button" variant="ghost" onClick={() => setAsking('')}>Cancel</Button></div>
    </form>
  )
  const open = (what: string) => { setAsking(what); setReason(''); setMsg(null) }

  if (missing) return <Alert kind="info">{isDemoMode ? 'There is no two-step login in demo mode.' : 'Two-step login shows after database step 022 is run (supabase/migrations/022_two_step_login.sql).'}</Alert>
  const without = d?.staff.filter((p) => !p.setUp) ?? []
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Two-step login</h1>
        <p className="mt-1 text-sm text-slate-600">Staff type a code from their phone after their password. Until then the database gives them only what a member has.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!d && !msg && <p className="text-slate-500">Loading…</p>}
      {d && !d.on && <Alert kind="info">It is turned off under <a href="#admin/features" className="font-medium underline">Features</a>, so nobody is asked for a code.</Alert>}
      {d && <>
        <Card className="!p-5">
          <h2 className="text-lg font-semibold">{d.required ? 'Required for all staff' : 'Not required yet'}</h2>
          <p className="mt-1 text-sm text-slate-600">{d.required ? 'Staff who have not set it up are asked to do so before the staff pages open.' : 'Those who set it up are asked for the code. The others still get in with their password alone.'}</p>
          {d.changedAt && <p className="mt-1 text-xs text-slate-500">Changed {newsDate(d.changedAt)} by {d.changedBy ?? 'somebody'}</p>}
          {!d.required && d.on && !d.canRequire && <p className="mt-3 text-sm text-slate-700">To require it, first set up your own on your <a href="#profile" className="font-medium text-brand-700 underline">Profile page</a>, log in with it, and make your recovery codes. So it can't lock you out.</p>}
          {asking === 'require'
            ? why(d.required ? 'Stop requiring it' : 'Require it', d.required ? 'Staff without it get in with their password alone again.' : `${without.length ? `${without.map((p) => p.name).join(', ')} will be asked to set it up. ` : ''}Older versions of the phone app can't ask for the code, so there staff see what a member sees.`,
              () => backend.requireTwoStep(!d.required, reason.trim()), d.required ? 'It is no longer required.' : 'It is required for all staff now.')
            : (d.required || d.canRequire) && <Button type="button" variant={d.required ? 'ghost' : 'primary'} className="mt-4" onClick={() => open('require')}>{d.required ? 'Stop requiring it' : 'Require it for all staff'}</Button>}
        </Card>
        <Card className="!p-5">
          <h2 className="text-lg font-semibold">Staff</h2>
          <ul className="mt-2 divide-y divide-slate-100">{d.staff.map((p) => <Row key={p.id} p={p} help={() => open(p.id)}>
            {asking === p.id && why('Remove their two-step login', `Only after you have made sure that it is really ${p.name}, by video or in person. It ends all their logins, and they set it up again with their password.`,
              () => backend.helpTwoStep(p.id, reason.trim()), `${p.name} can log in with their password now and set it up again.`)}
          </Row>)}</ul>
          <p className="mt-4 text-xs text-slate-500">Nobody left to help? The owner of the Supabase project can always get in: supabase/rescue in the repository.</p>
        </Card>
      </>}
    </div>
  )
}

function Row({ p, help, children }: { p: TwoStepPerson; help: () => void; children: ReactNode }) {
  return (
    <li className="py-3 text-sm">
      <div className="flex items-center justify-between gap-3">
        <span><b>{p.name}</b>{p.me && ' (you)'}<br /><span className="text-xs text-slate-500">{roleLabel[p.role]}</span></span>
        <span className="text-right">
          {p.setUp ? <span className="font-medium text-emerald-700">Set up</span> : <span className="font-medium text-amber-800">Not set up</span>}
          {p.setUp && <span className="block text-xs text-slate-500">{p.codesLeft} recovery codes left</span>}
          {p.canHelp && <button type="button" onClick={help} className="block w-full text-right text-xs font-semibold text-brand-700 underline">Lost their phone</button>}
        </span>
      </div>
      {children}
    </li>
  )
}

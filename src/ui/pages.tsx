import { Fragment, useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { config, isDemoMode } from '../config'
import { backend } from '../data/backend'
import { notifyNewRegistration } from '../data/notify'
import { MSG, type MemberChange, type MemberStatus, type PointAccount, type Profile, type Promo, type Redemption } from '../data/types'
import { ALL_ELEMENTS, earthCardLabel, earthCardNo, elementName, formatPoints, MEMBERSHIP_TYPES, membershipLabel, STARTING_TYPE, type MembershipType } from '../domain/membership'
import { memberStart, opensRewards, seesCompanies, seesOffers, seesRewards } from '../domain/features'
import { can, isStaff } from '../domain/permissions'
import { ClosingsNote } from './closeAccount'
import { twoStepChange } from '../domain/twoStep'
import { TwoStepCard } from './twoStep'
import { DEFAULT_COLUMNS, isSortable, MEMBER_COLUMNS, nextSort, readColumns, readView, sortRows, toggleColumn, type MemberColumn, type Sort, type TableView } from '../domain/memberTable'
import { elementsText, formatDiscount, isForAllElements, isForMember, sortElements } from '../domain/tiers'
import { validatePasswordChange, validateRegistration, type PasswordChangeInput, type RegistrationForm, type RegistrationInput } from '../domain/validation'
import { normalizeWhatsappNumber, registrationMessage, resetRequestMessage, whatsappLink } from '../domain/whatsapp'
import { Alert, Button, Card, ElementCoin, Field, MemberElement, MembershipBadge, PasswordField } from './kit'
import { ColumnsDialog, HeadCell } from './memberTable'
import type { Business } from '../domain/introductions'
import type { MyRewards } from './nav'
import { waitingText } from '../domain/introductions'
import { pinProblem } from '../domain/rewards'
import { OfferTabs, RewardsHomeCard } from './rewards'
import { MemberDetails, StatusTag } from './memberDetails'
import { cardIdOf, EARTH_CARD_TIP, statusLabel } from '../domain/memberEdit'
import { CountrySelect } from './country'
import { countryName, DEFAULT_COUNTRY, joinPhone } from '../domain/countries'
import skyPhone from '../assets/sky-phone.webp'
import skyWide from '../assets/sky-wide.webp'

type Go = (path: string) => void

export function Home({ go, me, mine, business }: { go: Go; me: Profile | null; mine?: MyRewards; business?: Business }) {
  return (
    <div className="space-y-10">
      <section className="relative isolate overflow-hidden rounded-3xl bg-[#1b5fbf] text-white shadow-sm">
        {/* One sky behind everything (the Earth Card sky with no words on it); the words are real text on top. */}
        <picture className="absolute inset-0 -z-10">
          <source media="(min-width: 640px)" srcSet={skyWide} />
          <img src={skyPhone} alt="" width={800} height={1000} fetchPriority="high" className="h-full w-full object-cover object-bottom" />
        </picture>
        <div className="px-6 pt-7 pb-32 sm:max-w-xl sm:px-10 sm:pt-10 sm:pb-24 [text-shadow:0_2px_10px_rgb(10_50_120/0.35)]">
          <h1 className="sr-only">{config.brandName}: 地球证 Earth Card</h1>
          <p className="text-[11px] font-semibold tracking-[0.2em] text-sky-100">CHINESE</p>
          <p lang="zh" className="mt-1 text-5xl leading-tight font-bold sm:text-6xl">地球证</p>
          <p className="text-lg text-sky-100">Dì Qiú Zhèng</p>
          <div className="my-4 h-px w-3/5 bg-white/60" />
          <p className="text-[11px] font-semibold tracking-[0.2em] text-sky-100">ENGLISH</p>
          <p className="mt-1 text-3xl font-extrabold sm:text-4xl">Earth Card</p>
          <p className="mt-4 max-w-sm text-xl font-semibold text-sky-50">{config.tagline}</p>
          <div className="mt-5 flex gap-3 [text-shadow:none]">
            {me ? <Button onClick={() => go(seesOffers(me) ? '/account' : '/profile')} className="!bg-white !text-brand-900">{seesOffers(me) ? 'Go to my offers' : 'Go to my profile'}</Button>
              : <><Button onClick={() => go('/register')} className="!bg-white !text-brand-900">Join free</Button>
                <Button variant="ghost" onClick={() => go('/login')} className="!border-white/60 !bg-transparent !text-white hover:!bg-white/10">Log in</Button></>}
          </div>
        </div>
      </section>
      {me && seesCompanies(me) && (
        <Card className="flex flex-wrap items-center justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold">Member companies</h2>
            <p className="mt-1 text-sm text-slate-600">Need a lawyer, a builder or a caterer? Ask a member first.</p>
          </div>
          <Button onClick={() => go('/companies')}>Find a company</Button>
        </Card>
      )}
      {me && (can(me, 'introductions.use') || !!business?.introductions || !!business?.deals) && (
        <Card className="flex flex-wrap items-center justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold">Introductions</h2>
            <p className="mt-1 text-sm text-slate-600">{business?.introductions || business?.deals ? waitingText(business) : 'Know two members who should meet? Introduce them.'}</p>
          </div>
          <Button onClick={() => go(!business?.introductions && business?.deals ? '/deals' : '/introductions')}>{business?.introductions || business?.deals ? 'Have a look' : 'Open'}</Button>
        </Card>
      )}
      {me && (seesRewards(me) || !!mine?.open) && <RewardsHomeCard open={mine?.open ?? 0} />}
      <YouTubeChannel />
      {/* The membership tiers are the five elements (database step 015); each has its own offers. */}
      <section>
        <h2 className="text-lg font-semibold">Five elements, five memberships</h2>
        <p className="mt-1 text-sm text-slate-600">Your element is your membership.{me && seesOffers(me) && ' Each element has its own member offers.'}</p>
        <div className="mt-4 grid grid-cols-2 gap-4 sm:grid-cols-5">
          {MEMBERSHIP_TYPES.map((t) => (
            <Card key={t} className="flex flex-col items-center !p-4 text-center">
              <ElementCoin type={t} size={56} />
              <h3 className="mt-2 font-semibold">{elementName[t]} member</h3>
            </Card>
          ))}
        </div>
      </section>
    </div>
  )
}

/** The club's YouTube channel: its latest uploads in one player, plus Subscribe. */
function YouTubeChannel() {
  const { name, handle, channelId } = config.youtube
  const channelUrl = `https://www.youtube.com/${handle}`
  // A channel's uploads playlist is its ID with "UC" swapped for "UU"; the player always shows the newest videos first.
  // youtube-nocookie.com is YouTube's privacy-enhanced mode.
  const playerUrl = `https://www.youtube-nocookie.com/embed/videoseries?list=UU${channelId.slice(2)}&rel=0`
  return (
    <section aria-labelledby="yt-heading" className="rounded-3xl border border-slate-200 bg-white p-4 shadow-sm sm:p-6">
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-3">
          <svg viewBox="0 0 28 20" aria-hidden="true" className="h-6 w-auto shrink-0">
            <rect width="28" height="20" rx="5" fill="#FF0000" /><path d="M11 5.5v9l8-4.5-8-4.5Z" fill="#fff" />
          </svg>
          <div>
            <h2 id="yt-heading" className="text-lg font-semibold">{name} on YouTube</h2>
            <p className="text-sm text-slate-600">Love Peace &amp; Joy, every day of the year. Subscribe so you never miss a new video.</p>
          </div>
        </div>
        <a href={`${channelUrl}?sub_confirmation=1`} target="_blank" rel="noopener noreferrer"
          className="inline-flex shrink-0 items-center justify-center gap-2 rounded-full bg-[#FF0000] px-5 py-2.5 text-sm font-semibold text-white transition hover:bg-[#d90000] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FF0000]">
          Subscribe<span className="sr-only"> to {name} on YouTube (opens in a new tab)</span>
        </a>
      </div>
      <div className="mt-4 aspect-video overflow-hidden rounded-2xl bg-slate-900">
        <iframe src={playerUrl} title={`Latest ${name} videos`} loading="lazy" className="h-full w-full"
          allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
          referrerPolicy="strict-origin-when-cross-origin" allowFullScreen />
      </div>
      <p className="mt-3 text-right text-sm">
        <a href={channelUrl} target="_blank" rel="noopener noreferrer" className="font-medium text-brand-600 hover:underline">
          See all videos on YouTube<span className="sr-only"> (opens in a new tab)</span>
        </a>
      </p>
    </section>
  )
}

export function Register({ go, onAuth, waNumber }: { go: Go; onAuth: (p: Profile) => void; waNumber: string }) {
  const [f, setF] = useState<RegistrationForm>({ name: '', email: '', phoneCountry: DEFAULT_COUNTRY, phoneLocal: '', nationality: '', password: '', confirm: '', consent: false })
  // Until the member picks a phone country code, it follows the nationality they choose.
  const [codeTouched, setCodeTouched] = useState(false)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const set = (k: keyof RegistrationForm) => (e: React.ChangeEvent<HTMLInputElement>) =>
    setF({ ...f, [k]: e.target.type === 'checkbox' ? e.target.checked : e.target.value })
  const selectCls = (bad: boolean) => `rounded-lg border bg-white px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 sm:text-sm ${bad ? 'border-red-400' : 'border-slate-300'}`

  const [waLink, setWaLink] = useState<string | null>(null)

  async function submit(e: FormEvent) {
    e.preventDefault()
    const v = validateRegistration(f)
    setErrors(v)
    if (Object.keys(v).length) return
    setBusy(true); setMsg(null)
    // Open the WhatsApp tab now, while we still have the click: browsers block
    // pop-ups opened later, after waiting for the server. We fill it in (or close
    // it) once we know whether the registration succeeded.
    const waWindow = window.open('', '_blank')
    if (waWindow) waWindow.opener = null
    try {
      // The second copy of the password stays in the form; only the saved fields go on.
      const input: RegistrationInput = { name: f.name, email: f.email, phone: joinPhone(f.phoneCountry, f.phoneLocal)!, nationality: f.nationality, password: f.password, consent: f.consent }
      const res = await backend.register(input)
      void notifyNewRegistration(input, elementName[STARTING_TYPE]) // never blocks or fails the signup
      const link = whatsappLink(waNumber, registrationMessage(input))
      setWaLink(link)
      if (waWindow) waWindow.location.href = link
      if (!res.profile) setMsg({ kind: 'success', text: res.mail ? MSG.joinedMail : MSG.joinedWaiting })
      else {
        onAuth(res.profile)
        if (waWindow) go('/account')
        else window.location.href = link // pop-up blocked: go to WhatsApp in this tab instead
      }
    } catch (err) {
      waWindow?.close()
      setMsg({ kind: 'error', text: (err as Error).message })
    } finally { setBusy(false) }
  }

  return (
    <Card className="mx-auto max-w-md">
      <h1 className="text-2xl font-bold">Create your membership</h1>
      <p className="mt-1 text-sm text-slate-600">Free to join. You start as a {elementName[STARTING_TYPE]} member.</p>
      <form onSubmit={submit} noValidate className="mt-6 space-y-4">
        <Field id="name" label="Full name" value={f.name} onChange={set('name')} error={errors.name} autoComplete="name" />
        <Field id="email" label="Email" type="email" value={f.email} onChange={set('email')} error={errors.email} autoComplete="email" />
        <div className="space-y-1">
          <label htmlFor="nationality" className="block text-sm font-medium text-slate-700">Nationality</label>
          <CountrySelect id="nationality" placeholder="Choose your nationality" value={f.nationality}
            onChange={(e) => setF({ ...f, nationality: e.target.value, phoneCountry: codeTouched || !e.target.value ? f.phoneCountry : e.target.value })}
            aria-invalid={!!errors.nationality} aria-describedby={errors.nationality ? 'nationality-err' : undefined} className={`w-full ${selectCls(!!errors.nationality)}`} />
          {errors.nationality && <p id="nationality-err" className="text-xs text-red-600">{errors.nationality}</p>}
        </div>
        <div className="space-y-1">
          <label htmlFor="phone" className="block text-sm font-medium text-slate-700">Phone</label>
          <div className="flex gap-2">
            <CountrySelect withDial aria-label="Country code" value={f.phoneCountry}
              onChange={(e) => { setCodeTouched(true); setF({ ...f, phoneCountry: e.target.value }) }}
              className={`w-28 shrink-0 ${selectCls(false)}`} />
            <input id="phone" type="tel" inputMode="tel" autoComplete="tel-national" placeholder="8123 4567" value={f.phoneLocal} onChange={set('phoneLocal')}
              aria-invalid={!!errors.phone} aria-describedby={errors.phone ? 'phone-err' : undefined}
              className={`w-full rounded-lg border px-3 py-2 text-sm outline-none focus:ring-2 focus:ring-brand-600/40 ${errors.phone ? 'border-red-400' : 'border-slate-300'}`} />
          </div>
          {errors.phone && <p id="phone-err" className="text-xs text-red-600">{errors.phone}</p>}
        </div>
        <PasswordField id="password" label="Password" hint="At least 8 characters." value={f.password} onChange={set('password')} error={errors.password} autoComplete="new-password" />
        <PasswordField id="confirm-password" label="Confirm password" value={f.confirm} onChange={set('confirm')} error={errors.confirm} autoComplete="new-password" />
        <div>
          <label className="flex items-start gap-2 text-sm">
            <input id="consent" type="checkbox" checked={f.consent} onChange={set('consent')} className="mt-0.5 size-4 accent-brand-600" />
            <span>I agree that my name, email, phone and nationality are stored to manage my membership, as described in the{' '}
              <a href="#privacy" className="text-brand-600 underline">privacy notice</a>.</span>
          </label>
          {errors.consent && <p className="mt-1 text-xs text-red-600">{errors.consent}</p>}
        </div>
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        <Button type="submit" disabled={busy} className="w-full !bg-[#1fa855] hover:!bg-[#178a45]">{busy ? 'Creating account…' : 'Join & send via WhatsApp'}</Button>
        <p className="text-center text-xs text-slate-500">WhatsApp opens with your details filled in. Tap <b>Send</b> to finish.</p>
        {waLink && <p className="text-center text-sm"><a href={waLink} target="_blank" rel="noopener" className="text-brand-600 underline">WhatsApp didn't open? Tap here</a></p>}
      </form>
      <p className="mt-4 text-center text-sm text-slate-600">Already a member? <a href="#login" className="text-brand-600 underline">Log in</a></p>
    </Card>
  )
}

// onAuth also gets the password just typed, so a member with a temporary password isn't asked to type it twice.
export function Login({ go, onAuth, waNumber }: { go: Go; onAuth: (p: Profile, password: string) => void; waNumber: string }) {
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [err, setErr] = useState('')
  const [sent, setSent] = useState('')
  const [busy, setBusy] = useState(false)
  async function sendAgain() {
    setBusy(true); setSent('')
    try { await backend.resendConfirmation(email); setSent(MSG.mailSent) }
    catch (x) { setSent((x as Error).message) } finally { setBusy(false) }
  }
  async function submit(e: FormEvent) {
    e.preventDefault(); setBusy(true); setErr(''); setSent('')
    try { const p = await backend.login(email, password); onAuth(p, password); go(isStaff(p) ? '/admin' : memberStart(p)) }
    catch (x) { setErr((x as Error).message) } finally { setBusy(false) }
  }
  return (
    <Card className="mx-auto max-w-md">
      <h1 className="text-2xl font-bold">Log in</h1>
      <form onSubmit={submit} className="mt-6 space-y-4">
        <Field id="email" label="Email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" />
        <PasswordField id="password" label="Password" value={password} onChange={(e) => setPassword(e.target.value)} autoComplete="current-password" />
        {err && <Alert kind="error">{err}</Alert>}
        {err === MSG.confirmFirst && <Button type="button" variant="ghost" disabled={busy} className="w-full" onClick={sendAgain}>Send the email again</Button>}
        {sent && <Alert kind="info">{sent}</Alert>}
        <Button type="submit" disabled={busy} className="w-full">{busy ? 'Logging in…' : 'Log in'}</Button>
      </form>
      {isDemoMode && (
        <div className="mt-6"><Alert kind="info">
          <b>Demo accounts</b><br />Admin: admin@demo.test / admin1234<br />Wood: wood@demo.test / member1234<br />Water: water@demo.test / member1234<br />Waiting for approval: new@demo.test / member1234 (an admin can approve it)<br />Or register a new account (starts at Gold).
        </Alert></div>
      )}
      {/* Kept at the very bottom, below a line, so it isn't pressed by mistake instead of Log in. */}
      <div className="mt-8 border-t border-slate-200 pt-6">
        <a href={whatsappLink(waNumber, resetRequestMessage(email))} target="_blank" rel="noopener"
          className="block w-full rounded-lg border border-slate-300 bg-white px-4 py-2 text-center text-sm font-medium text-slate-700 transition hover:bg-slate-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600">
          Reset password
        </a>
        <p className="mt-2 text-center text-xs text-slate-500">Opens WhatsApp to ask us for a temporary password. Tap <b>Send</b> to finish.</p>
      </div>
    </Card>
  )
}

export function Account({ me }: { me: Profile }) {
  const [promos, setPromos] = useState<Promo[]>([])
  const [reds, setReds] = useState<Redemption[]>([])
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const load = () => Promise.all([backend.myPromos(), backend.myRedemptions()]).then(([p, r]) => { setPromos(p); setReds(r) })
  useEffect(() => { load().catch((e) => setMsg({ kind: 'error', text: e.message })) }, [])

  async function redeem(p: Promo) {
    setMsg(null)
    try { await backend.redeem(p.id); setMsg({ kind: 'success', text: `Redeemed ${p.code}! Show this code at checkout.` }); await load() }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
  }
  // The database already sends only this member's codes; the same rule here keeps codes that are off out of view.
  const visible = promos.filter((p) => isForMember(p, me))

  return (
    <div className="space-y-6">
      {opensRewards(me) && <OfferTabs me={me} on="codes" />}
      <Card>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div><h1 className="text-2xl font-bold">Hi, {me.name.split(' ')[0]}</h1><p className="text-sm text-slate-600">{me.email} · {me.phone}</p></div>
          <div className="text-right"><div className="text-xs text-slate-500">Your element</div>{me.isSuperAdmin ? <span className="text-sm font-semibold">{ALL_ELEMENTS}</span> : <MembershipBadge type={me.membershipType} />}</div>
        </div>
      </Card>
      <div>
        <h2 className="text-lg font-semibold">Your offers</h2>
        <p className="mb-3 text-sm text-slate-600">Codes for your element. They use no points.</p>
        {msg && <div className="mb-3"><Alert kind={msg.kind}>{msg.text}</Alert></div>}
        <div className="grid gap-4 sm:grid-cols-2">
          {visible.map((p) => {
            const used = reds.some((r) => r.promoId === p.id)
            return (
              <Card key={p.id} className="flex flex-col">
                <div className="flex items-center justify-between gap-2"><span className="font-mono text-lg font-bold tracking-wider">{p.code}</span><PromoElements elements={p.elements} /></div>
                <p className="mt-1 text-2xl font-bold text-brand-700">{formatDiscount(p.discountType, p.discountValue)}</p>
                <p className="mt-1 flex-1 text-sm text-slate-600">{p.description}</p>
                <Button className="mt-4" disabled={used} onClick={() => redeem(p)}>{used ? 'Redeemed ✓' : 'Redeem'}</Button>
              </Card>
            )
          })}
          {!visible.length && <p className="text-sm text-slate-500">No offers for your element right now.</p>}
        </div>
      </div>
    </div>
  )
}

/** #profile: the member's details and Change password. */
export function ProfilePage({ me, onLogoutEverywhere, onTwoStepChanged, onTwoStepAsk }: { me: Profile; onLogoutEverywhere: () => Promise<void>; onTwoStepChanged: () => Promise<unknown>; onTwoStepAsk: () => void }) {
  // The member's one points balance (points come from top-ups). Undefined while loading, null if not available.
  const [points, setPoints] = useState<number | null | undefined>(undefined)
  useEffect(() => { backend.myPointsBalance().then(setPoints).catch(() => setPoints(null)) }, [])
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Profile</h1>
        <p className="mt-1 text-sm text-slate-600">Your membership details and password.</p>
      </div>
      <Card>
        {me.memberNo !== null && (
          <p className="font-mono text-lg font-bold tracking-wider text-brand-900">{earthCardLabel(me.memberNo)}</p>
        )}
        <dl className={`grid gap-4 text-sm sm:grid-cols-2 ${me.memberNo !== null ? 'mt-4' : ''}`}>
          <div><dt className="text-slate-500">Membership</dt><dd className="mt-1">{me.isSuperAdmin ? <span className="text-sm font-semibold">{ALL_ELEMENTS}</span> : (
            <span className="flex items-center gap-3"><ElementCoin type={me.membershipType} size={64} /><MembershipBadge type={me.membershipType} /></span>
          )}</dd></div>
          <div><dt className="text-slate-500">Points balance</dt><dd className="mt-0.5 font-medium">{typeof points === 'number' ? formatPoints(points) : points === undefined ? '…' : '—'}</dd></div>
          <div className="sm:col-span-2"><dt className="text-slate-500">Member UUID</dt><dd className="mt-0.5 break-all font-mono text-xs text-slate-700">{me.id}</dd></div>
        </dl>
      </Card>
      <Card>
        <dl className="grid gap-4 text-sm sm:grid-cols-2">
          {[['Name', me.name], ['Email', me.email], ['Phone', me.phone], ['Nationality', countryName(me.nationality) || 'Not set']].map(([label, value]) => (
            <div key={label}><dt className="text-slate-500">{label}</dt><dd className="mt-0.5 break-all font-medium">{value}</dd></div>
          ))}
        </dl>
      </Card>
      {me.twoStep && <TwoStepCard me={me} t={me.twoStep} onChanged={onTwoStepChanged} onAsk={onTwoStepAsk} />}
      <ChangePassword />
      <PointsPin />
      <LogoutEverywhere onLogout={onLogoutEverywhere} />
      <p className="text-sm"><a href="#delete-account" className="text-slate-600 underline">Delete my account</a></p>
    </div>
  )
}

/** Log out in the menu ends only this browser's login. This is for a lost phone or a shared computer. */
function LogoutEverywhere({ onLogout }: { onLogout: () => Promise<void> }) {
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  async function run() {
    if (!window.confirm('Log out everywhere? You will need your password to log in again on every phone and computer, this one too.')) return
    setBusy(true); setErr('')
    try { await onLogout() } catch (e) { setErr((e as Error).message); setBusy(false) }
  }
  return (
    <Card>
      <h2 className="text-lg font-semibold">Log out everywhere</h2>
      <p className="mt-1 text-sm text-slate-600">Lost a phone, or used a shared computer? This ends your login on every phone and computer within an hour.</p>
      {err && <div className="mt-3"><Alert kind="error">{err}</Alert></div>}
      <Button variant="ghost" className="mt-4" disabled={busy} onClick={run}>{busy ? 'Logging out…' : 'Log out everywhere'}</Button>
    </Card>
  )
}

/** The 6-digit PIN for using or giving points, the same one as in the phone app. */
function PointsPin() {
  const [f, setF] = useState({ password: '', pin: '', again: '' })
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const digits = (k: 'pin' | 'again') => ({ inputMode: 'numeric' as const, maxLength: 6, autoComplete: 'off', value: f[k], onChange: (e: React.ChangeEvent<HTMLInputElement>) => setF({ ...f, [k]: e.target.value.replace(/\D/g, '') }) })
  async function submit(e: FormEvent) {
    e.preventDefault()
    const problem = !f.password ? 'Enter your login password.' : pinProblem(f.pin) ?? (f.pin !== f.again ? 'The two PINs are not the same.' : null)
    if (problem) { setMsg({ kind: 'error', text: problem }); return }
    setBusy(true); setMsg(null)
    try {
      await backend.setPointsPin(f.password, f.pin)
      setF({ password: '', pin: '', again: '' })
      setMsg({ kind: 'success', text: 'Your points PIN is set. Use it here and in the phone app.' })
    } catch (err) { setMsg({ kind: 'error', text: (err as Error).message }) } finally { setBusy(false) }
  }
  return (
    <Card>
      <h2 className="text-lg font-semibold">Points PIN</h2>
      <p className="mt-1 text-sm text-slate-600">6 digits you enter when you use points, so nobody else can. Set it for the first time here, or choose a new one if you forgot it.</p>
      <form onSubmit={submit} className="mt-4 max-w-md space-y-4" noValidate>
        <PasswordField id="pin-password" label="Your login password" value={f.password} onChange={(e) => setF({ ...f, password: e.target.value })} autoComplete="current-password" />
        <PasswordField id="points-pin" label="New points PIN" hint="6 digits." {...digits('pin')} />
        <PasswordField id="points-pin-again" label="The same PIN again" {...digits('again')} />
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Set the points PIN'}</Button>
      </form>
    </Card>
  )
}

function ChangePassword() {
  const empty: PasswordChangeInput = { current: '', next: '', confirm: '' }
  const [f, setF] = useState(empty)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const set = (k: keyof PasswordChangeInput) => (e: React.ChangeEvent<HTMLInputElement>) => setF({ ...f, [k]: e.target.value })

  async function submit(e: FormEvent) {
    e.preventDefault()
    const v = validatePasswordChange(f)
    setErrors(v); setMsg(null)
    if (Object.keys(v).length) return
    setBusy(true)
    try {
      await backend.changePassword(f.current, f.next)
      setF(empty)
      setMsg({ kind: 'success', text: 'Password changed. Use your new password next time you log in.' })
    } catch (err) {
      setMsg({ kind: 'error', text: (err as Error).message })
    } finally {
      setBusy(false)
    }
  }

  return (
    <Card>
      <h2 className="text-lg font-semibold">Change password</h2>
      <p className="mt-1 text-sm text-slate-600">Enter your current password, then choose a new one.</p>
      <form onSubmit={submit} className="mt-4 max-w-md space-y-4" noValidate>
        <PasswordField id="current-password" label="Current password" value={f.current} onChange={set('current')} error={errors.current} autoComplete="current-password" />
        <PasswordField id="new-password" label="New password" hint="At least 8 characters." value={f.next} onChange={set('next')} error={errors.next} autoComplete="new-password" />
        <PasswordField id="confirm-password" label="Confirm new password" value={f.confirm} onChange={set('confirm')} error={errors.confirm} autoComplete="new-password" />
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Change password'}</Button>
      </form>
    </Card>
  )
}

/**
 * Shown instead of every other page after an admin reset this member's password.
 * knownPassword is the temporary password they just logged in with; after a page reload it's gone,
 * so they type it again. Asking for it means an old login left open on another phone can't set a new password.
 */
export function SetNewPassword({ me, knownPassword, onDone }: { me: Profile; knownPassword: string | null; onDone: () => void }) {
  const [f, setF] = useState<PasswordChangeInput>({ current: knownPassword ?? '', next: '', confirm: '' })
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)
  const set = (k: keyof PasswordChangeInput) => (e: React.ChangeEvent<HTMLInputElement>) => setF({ ...f, [k]: e.target.value })

  async function submit(e: FormEvent) {
    e.preventDefault()
    const v = validatePasswordChange(f)
    setErrors(v); setErr('')
    if (Object.keys(v).length) return
    setBusy(true)
    try { await backend.changePassword(f.current, f.next); onDone() }
    catch (x) { setErr((x as Error).message) } finally { setBusy(false) }
  }

  return (
    <Card className="mx-auto max-w-md">
      <h1 className="text-2xl font-bold">Set a new password</h1>
      <p className="mt-1 text-sm text-slate-600">Hi {me.name.split(' ')[0]}, you logged in with a temporary password. Choose your own password to continue.</p>
      <form onSubmit={submit} className="mt-6 space-y-4" noValidate>
        {knownPassword === null && (
          <PasswordField id="temp-password" label="Temporary password (from WhatsApp)" value={f.current} onChange={set('current')} error={errors.current} autoComplete="current-password" />
        )}
        <PasswordField id="new-password" label="New password" hint="At least 8 characters." value={f.next} onChange={set('next')} error={errors.next} autoComplete="new-password" />
        <PasswordField id="confirm-password" label="Confirm new password" value={f.confirm} onChange={set('confirm')} error={errors.confirm} autoComplete="new-password" />
        {err && <Alert kind="error">{err}</Alert>}
        <Button type="submit" disabled={busy} className="w-full">{busy ? 'Saving…' : 'Save and continue'}</Button>
      </form>
    </Card>
  )
}

// Admin is split into three pages (#admin/clients, #admin/promos, #admin/settings), each loading what it shows.
// Each list is loaded only when the signed-in person may see it (database step 014 checks again).
function useAdminData(me: Profile) {
  const [clients, setClients] = useState<Profile[]>([])
  const [promos, setPromos] = useState<Promo[]>([])
  const [reds, setReds] = useState<Redemption[]>([])
  const [changes, setChanges] = useState<MemberChange[] | null>(null)
  const [err, setErr] = useState('')
  const fetchAll = () => Promise.all([
    can(me, 'clients.view') ? backend.listClients() : Promise.resolve([] as Profile[]),
    can(me, 'promos.manage') ? backend.listAllPromos() : Promise.resolve([] as Promo[]),
    can(me, 'promos.manage') ? backend.allRedemptions() : Promise.resolve([] as Redemption[]),
    can(me, 'changelog.view') ? backend.listChanges() : Promise.resolve(null),
  ] as const)
  const load = () => fetchAll()
    .then(([c, p, r, ch]) => { setClients(c); setPromos(p); setReds(r); setChanges(ch) }).catch((e) => setErr(e.message))
  // Loaded once when the page opens; the permissions come with the signed-in profile and don't change here.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { load() }, [])
  const act = (fn: () => Promise<void>) => { setErr(''); fn().then(load).catch((e) => setErr(e.message)) }
  // Reload the list (and change log) and hand back the fresh members.
  const reload = async () => {
    const [c, p, r, ch] = await fetchAll()
    setClients(c); setPromos(p); setReds(r); setChanges(ch)
    return c
  }
  return { clients, promos, reds, changes, err, act, reload }
}

function AdminHeading({ title, sub }: { title: string; sub: string }) {
  return (
    <div>
      <p className="text-xs font-semibold uppercase tracking-wider text-brand-600">Admin</p>
      <h1 className="text-2xl font-bold">{title}</h1>
      <p className="mt-1 text-sm text-slate-600">{sub}</p>
    </div>
  )
}

const columnLabel = Object.fromEntries(MEMBER_COLUMNS.map((c) => [c.id, c.label])) as Record<MemberColumn, string>
const VIEW_KEY = 'anchorclub-clients-view'
const COLUMNS_KEY = 'anchorclub-clients-columns'
// This device's choice of layout and columns. Private browsing may block storage: then it's just not kept.
const store = {
  get: (k: string) => { try { return localStorage.getItem(k) } catch { return null } },
  set: (k: string, v: string) => { try { localStorage.setItem(k, v) } catch { /* not kept */ } },
}

export function AdminClients({ me }: { me: Profile }) {
  const { clients, promos, reds, changes, err, reload } = useAdminData(me)
  const [q, setQ] = useState('')
  // The reset in progress or its result, shown in a pop-up. The temporary password is kept only until Done: never stored.
  const [reset, setReset] = useState<ResetState | null>(null)
  // Points balances (QR transfers) and points per membership type. Null: not loaded, or the database step isn't run.
  const [accounts, setAccounts] = useState<Record<string, PointAccount> | null>(null)
  const [pointsNote, setPointsNote] = useState('')
  const loadAccounts = () => {
    if (!can(me, 'points.view_all')) return
    backend.listPointAccounts()
      .then((a) => { setAccounts(a); setPointsNote(a ? '' : 'Points balances show after database step 009 is run (see docs/points-transfers.md).') })
      .catch((e) => setPointsNote(`Couldn't load points balances: ${(e as Error).message}`))
  }
  // Loaded once when the page opens.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { loadAccounts() }, [])
  // Table or cards, and which columns: kept on this device.
  const [view, setView] = useState<TableView>(() => readView(store.get(VIEW_KEY)))
  const [cols, setCols] = useState<MemberColumn[]>(() => readColumns(store.get(COLUMNS_KEY)))
  const [picker, setPicker] = useState<{ highlight: MemberColumn | 'name' | null } | null>(null)
  const [sort, setSort] = useState<Sort>(null)
  // The member whose full details are open (by id, so the pop-up shows fresh data after each change).
  const [detailId, setDetailId] = useState<string | null>(null)
  const detail = detailId ? clients.find((c) => c.id === detailId) ?? null : null
  const chooseView = (v: TableView) => { setView(v); store.set(VIEW_KEY, v) }
  const saveCols = (next: MemberColumn[]) => { setCols(next); store.set(COLUMNS_KEY, JSON.stringify(next)) }
  const balanceOf = (c: Profile) => accounts?.[c.id]?.balance ?? null
  // No sort chosen: members waiting for approval come first, then newest first.
  const shown = sortRows(
    clients
      .filter((c) => `${c.name} ${c.email} ${c.phone} ${c.memberNo === null ? '' : earthCardNo(c.memberNo)} ${countryName(c.nationality)}`.toLowerCase().includes(q.toLowerCase()))
      .map((c) => ({ c, name: c.name, memberNo: c.memberNo, balance: balanceOf(c), nationality: c.nationality ? countryName(c.nationality) : null, registeredAt: c.registeredAt, pending: c.status === 'pending' })),
    sort,
  ).map((r) => r.c)
  const waiting = clients.filter((c) => c.status === 'pending').length
  const activeCount = promos.filter((p) => p.isActive).length

  function exportCsv() {
    const esc = (v: string) => `"${v.replace(/"/g, '""')}"`
    // Members type their own name (and email), so one starting with = + - @ could run as a formula when
    // the file is opened in Excel or Google Sheets. A leading ' makes it plain text. Phone is left as is:
    // the database only accepts digits, spaces, ( ) - and a leading +.
    const asText = (v: string) => (/^[=+\-@\t\r]/.test(v) ? `'${v}` : v)
    const num = (n: number | null) => (n === null ? '' : String(n))
    const rows = [['earth_card_id_no', 'member_uuid', 'name', 'email', 'phone', 'nationality_code', 'nationality', 'status', 'membership_type', 'points_balance', 'registered_at', 'consent_at'], ...shown.map((c) => [idNo(c), c.id, asText(c.name), asText(c.email), c.phone, c.nationality ?? '', countryName(c.nationality), c.status, c.isSuperAdmin ? 'all_elements' : c.membershipType, num(balanceOf(c)), c.registeredAt, c.consentAt])]
    const blob = new Blob([rows.map((r) => r.map(esc).join(',')).join('\n')], { type: 'text/csv' })
    const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(blob), download: 'clients.csv' })
    a.click(); URL.revokeObjectURL(a.href)
  }

  // Read-only: the table and cards only show. Editing and actions are in the member's full details.
  const idNo = cardIdOf
  const you = (c: Profile) => c.id === me.id && <span className="ml-1 text-xs font-normal text-slate-500">(you)</span>
  // Reset password: started from the full details (which asks first); the result shows in its own pop-up.
  const resetPassword = (c: Profile) => {
    setReset({ member: c, step: 'working' })
    void backend.resetPassword(c.id)
      .then((r) => setReset({ member: c, step: 'done', ...r }))
      .catch((e) => setReset({ member: c, step: 'error', message: (e as Error).message }))
      .finally(() => { void reload() })
  }
  const nameOf = (id: string | null, email: string | null) => clients.find((c) => c.id === id)?.name ?? email
  const balanceCell = (c: Profile) => {
    const a = accounts?.[c.id]
    if (!a) return '—'
    return <>{formatPoints(a.balance)}{a.frozen && <span className="ml-2 rounded-full bg-slate-200 px-2 py-0.5 text-xs font-semibold text-slate-700">Frozen</span>}</>
  }
  // What each chosen column shows, in the table and on the cards. Name is always first and isn't listed here.
  const cell: Record<MemberColumn, (c: Profile) => ReactNode> = {
    idNo: (c) => <span className="font-mono">{idNo(c)}</span>,
    balance: balanceCell,
    nationality: (c) => countryName(c.nationality) || <span className="text-slate-400">Not set</span>,
    status: (c) => <StatusTag status={c.status} />,
    type: (c) => <MemberElement p={c} />,
    phone: (c) => c.phone,
    email: (c) => <span className="break-all">{c.email}</span>,
    joined: (c) => new Date(c.registeredAt).toLocaleDateString(),
    admin: (c) => (c.isDeveloper ? 'Developer' : c.isSuperAdmin ? 'Super Admin' : c.isAdmin ? 'Yes' : 'No'),
  }
  // On a card, long values (email, phone) take the whole line; the rest sit two to a line.
  const wide: MemberColumn[] = ['email', 'phone']

  return (
    <div className="space-y-6">
      <AdminHeading title="Clients" sub="Approve new members, search, see points balances, change elements, nationality and admin access, reset passwords, and export a CSV." />
      {err && <Alert kind="error">{err}</Alert>}
      {reset && <ResetDialog state={reset} onClose={() => setReset(null)} />}
      {waiting > 0 && <Alert kind="info">{waiting === 1 ? '1 member is' : `${waiting} members are`} waiting for approval. They're at the top of the list.</Alert>}

      {/* Counts: one slim strip on phones, three cards from 768px */}
      <Card className="!p-0 md:hidden">
        <dl className="grid grid-cols-3 divide-x divide-slate-200 text-center">
          {[['Clients', clients.length], ['Live promos', activeCount], ['Redeemed', reds.length]].map(([label, n]) => (
            <div key={label} className="px-2 py-3"><dt className="text-xs text-slate-500">{label}</dt><dd className="text-xl font-bold">{n}</dd></div>
          ))}
        </dl>
      </Card>
      <div className="hidden gap-4 md:grid md:grid-cols-3">
        <Card><div className="text-sm text-slate-500">Clients</div><div className="text-3xl font-bold">{clients.length}</div></Card>
        <Card><div className="text-sm text-slate-500">Active promos</div><div className="text-3xl font-bold">{activeCount}</div></Card>
        <Card><div className="text-sm text-slate-500">Redemptions</div><div className="text-3xl font-bold">{reds.length}</div></Card>
      </div>

      <Card className="!p-4 md:!p-6">
        <div className="mb-3 flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
          <h2 className="text-lg font-semibold">All clients</h2>
          <div className="flex flex-col gap-2 md:flex-row">
            <input aria-label="Search clients" placeholder="Search name, email, phone or Card ID…" value={q} onChange={(e) => setQ(e.target.value)} className="w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:w-56 md:py-1.5 md:text-sm" />
            {can(me, 'clients.export') && <Button variant="ghost" onClick={exportCsv}>Export CSV</Button>}
          </div>
        </div>

        {/* Table or cards, and the columns button */}
        <div className="mb-3 flex flex-wrap items-center gap-2">
          <div role="group" aria-label="Layout" className="inline-flex rounded-lg border border-slate-300 p-0.5">
            {(['table', 'cards'] as const).map((v) => (
              <button key={v} type="button" aria-pressed={view === v} onClick={() => chooseView(v)}
                className={`rounded-md px-3 py-1.5 text-sm font-medium focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${view === v ? 'bg-brand-600 text-white' : 'text-slate-600 hover:bg-slate-50'}`}>
                {v === 'table' ? 'Table' : 'Cards'}
              </button>
            ))}
          </div>
          <Button variant="ghost" onClick={() => setPicker({ highlight: null })} className="!px-3 !py-1.5">
            Columns <span className="text-slate-500">({cols.length + 1})</span>
          </Button>
        </div>
        <p className="mb-3 text-xs text-slate-500">
          {view === 'table'
            ? 'Tap a member to see and edit their full details. Tap a heading to sort; press and hold a heading to choose columns. On a phone, slide the table sideways to see more.'
            : 'Tap a member to see and edit their full details. Columns chooses what each card shows.'}
        </p>
        {detail && (
          <MemberDetails key={detail.id} member={detail} me={me} account={accounts?.[detail.id]} myAccount={accounts?.[me.id]}
            onClose={() => setDetailId(null)} onChanged={reload} onPoints={loadAccounts} onReset={resetPassword} resetBusy={reset?.step === 'working'} />
        )}
        {can(me, 'members.delete') && <ClosingsNote />}
        {pointsNote && <p className="mb-3 text-xs text-amber-800">{pointsNote}</p>}
        {accounts && (
          <p className="mb-3 text-xs text-slate-600" aria-label="Your top-ups">
            {me.isSuperAdmin
              ? `You're ${me.isDeveloper ? 'the Developer' : 'a Super Admin'}: your top-ups create new points. Open an admin to give them top-up stock.`
              : `Your top-up stock: ${formatPoints(accounts[me.id]?.stock ?? 0)} points. Open a member to top them up.`}
          </p>
        )}
        {picker && (
          <ColumnsDialog shown={cols} highlight={picker.highlight} onClose={() => setPicker(null)}
            onToggle={(id) => saveCols(toggleColumn(cols, id))} onDefault={() => saveCols([...DEFAULT_COLUMNS])} />
        )}

        {view === 'cards' && (
          <ul className="grid gap-2 md:grid-cols-2 xl:grid-cols-3">
            {shown.map((c) => (
              <li key={c.id}>
                <button type="button" onClick={() => setDetailId(c.id)} aria-label={`${c.name}: full details`}
                  className={`block w-full rounded-xl border px-3 py-2.5 text-left hover:border-brand-600 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${c.status === 'pending' ? 'border-amber-300 bg-amber-50' : 'border-slate-200 bg-white'}`}>
                  <span className="flex items-center gap-2">
                    <span className="min-w-0 flex-1 truncate font-semibold">{c.name}{you(c)}</span>
                    <span aria-hidden="true" className="text-slate-400">›</span>
                  </span>
                  {cols.length > 0 && (
                    <span className="mt-1 grid grid-cols-2 gap-x-3 gap-y-0.5 text-xs leading-5">
                      {cols.map((id) => (
                        <span key={id} className={`flex min-w-0 gap-1 ${wide.includes(id) ? 'col-span-2' : ''}`}>
                          <span className="shrink-0 text-slate-500" title={id === 'idNo' ? EARTH_CARD_TIP : undefined}>{columnLabel[id]} :</span>
                          <span className="min-w-0 truncate text-slate-900">{cell[id](c)}</span>
                        </span>
                      ))}
                    </span>
                  )}
                </button>
              </li>
            ))}
            {!shown.length && <li className="text-sm text-slate-500">No clients match.</li>}
          </ul>
        )}

        {view === 'table' && <>
          {/* One table on phone and PC. On a phone it slides sideways; the name stays in view on the left. */}
          <div className="-mx-4 overflow-x-auto md:mx-0">
            <table className="min-w-full border-separate border-spacing-0 text-left text-sm">
              <thead>
                <tr>
                  <HeadCell label="Name" sortKey="name" sort={sort} onSort={(k) => setSort(nextSort(sort, k))}
                    onLongPress={() => setPicker({ highlight: 'name' })} className="sticky left-0 z-20 border-r" />
                  {cols.map((id) => (
                    <HeadCell key={id} label={columnLabel[id]} tip={id === 'idNo' ? EARTH_CARD_TIP : undefined} sortKey={isSortable(id) ? id : undefined} sort={sort}
                      onSort={(k) => setSort(nextSort(sort, k))} onLongPress={() => setPicker({ highlight: id })}
                      align={id === 'balance' ? 'right' : 'left'} />
                  ))}
                </tr>
              </thead>
              <tbody>
                {shown.map((c) => {
                  const bg = c.status === 'pending' ? 'bg-amber-50' : 'bg-white'
                  return (
                    // Tapping anywhere on a row opens the member's full details (the name is also a button, for the keyboard).
                    <tr key={c.id} className="cursor-pointer hover:[&>*]:bg-brand-50" onClick={(e) => { if (!(e.target as HTMLElement).closest('button, a')) setDetailId(c.id) }}>
                      <th scope="row" className={`sticky left-0 z-10 max-w-[9.5rem] border-r border-b border-slate-200 px-3 py-2 text-left font-medium md:max-w-xs ${bg}`}>
                        <button type="button" onClick={() => setDetailId(c.id)} title={`${c.name}: full details`}
                          className="block max-w-full truncate text-left text-brand-700 underline decoration-brand-100 underline-offset-4 hover:decoration-brand-600 focus-visible:outline-2 focus-visible:outline-brand-600">
                          {c.name}{you(c)}
                        </button>
                      </th>
                      {cols.map((id) => (
                        <td key={id} className={`whitespace-nowrap border-b border-slate-100 px-3 py-2 ${bg} ${id === 'balance' ? 'text-right tabular-nums' : ''}`}>
                          {cell[id](c)}
                        </td>
                      ))}
                    </tr>
                  )
                })}
                {!shown.length && <tr><td colSpan={cols.length + 1} className="px-3 py-3 text-slate-500">No clients match.</td></tr>}
              </tbody>
            </table>
          </div>
          <p className="mt-3 text-xs text-slate-500">
            {shown.length === clients.length ? `${clients.length} members` : `Showing ${shown.length} of ${clients.length} members`}
            {accounts && ` · Total points balance ${formatPoints(shown.reduce((sum, c) => sum + (balanceOf(c) ?? 0), 0))}`}
          </p>
        </>}
      </Card>

      {changes && (
        <Card className="!p-4 md:!p-6">
          <h2 className="text-lg font-semibold">Recent changes</h2>
          <p className="mt-1 text-sm text-slate-600">The last 50 sign-ups, approvals, element, nationality, name, admin, password and two-step login changes.</p>
          <ul className="mt-4 divide-y divide-slate-100 text-sm">
            {changes.map((ch) => (
              <li key={ch.id} className="py-2">
                <p>{changeText(ch, nameOf(ch.memberId, ch.memberEmail) ?? ch.memberEmail)}</p>
                <p className="text-xs text-slate-500">
                  {ch.changedBy || ch.changedByEmail ? `by ${nameOf(ch.changedBy, ch.changedByEmail)}` : ch.field === 'joined' ? 'At sign-up' : 'In Supabase'} · {new Date(ch.changedAt).toLocaleString()}
                </p>
              </li>
            ))}
            {!changes.length && <li className="py-2 text-slate-500">No changes yet.</li>}
          </ul>
        </Card>
      )}
    </div>
  )
}

/** Shows a temporary password once, right after a reset, with Copy and a WhatsApp message ready to send. */
type ResetState = { member: Profile } & ({ step: 'working' } | { step: 'done'; password: string; loggedOut: boolean | null } | { step: 'error'; message: string })

/** The reset result in a pop-up over the page, so it's seen wherever the admin pressed Reset password. */
function ResetDialog({ state, onClose }: { state: ResetState; onClose: () => void }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    return () => d?.close()
  }, [])
  const working = state.step === 'working'
  return (
    <dialog ref={ref} aria-labelledby="reset-title"
      onCancel={(e) => { e.preventDefault(); if (!working) onClose() }} // Esc closes, but not while waiting
      className="m-auto w-[min(28rem,calc(100%-2rem))] rounded-2xl bg-white p-6 text-slate-900 shadow-xl backdrop:bg-slate-900/50">
      {state.step === 'working' && <>
        <h2 id="reset-title" className="text-lg font-semibold">Resetting {state.member.name}'s password…</h2>
        <p className="mt-2 text-sm text-slate-600" role="status">This takes a few seconds.</p>
      </>}
      {state.step === 'error' && <>
        <h2 id="reset-title" className="text-lg font-semibold">Couldn't reset {state.member.name}'s password</h2>
        <div className="mt-3"><Alert kind="error">{state.message}</Alert></div>
        <div className="mt-4 flex justify-end"><Button variant="ghost" onClick={onClose}>Close</Button></div>
      </>}
      {state.step === 'done' && <TempPassword member={state.member} password={state.password} loggedOut={state.loggedOut} onDone={onClose} />}
    </dialog>
  )
}

function TempPassword({ member, password, loggedOut, onDone }: { member: Profile; password: string; loggedOut: boolean | null; onDone: () => void }) {
  const [copied, setCopied] = useState(false)
  const first = member.name.split(' ')[0]
  const number = normalizeWhatsappNumber(member.phone)
  const text = [
    `Hi ${first}, here is your temporary password for ${config.brandName}: ${password}`,
    `Log in with your email (${member.email}) and this password, then choose your own new password.`,
  ].join('\n\n')
  async function copy() {
    try { await navigator.clipboard.writeText(password); setCopied(true) } catch { setCopied(false) }
  }
  return (
    <>
      <h2 id="reset-title" className="text-lg font-semibold">Temporary password for {member.name}</h2>
      <p className="mt-1 text-sm text-slate-600">It's shown only now and isn't saved anywhere. {first} must choose a new password when they log in.</p>
      {loggedOut === false && (
        <p className="mt-3 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">
          {first} may still be logged in on other phones or computers. To log them out everywhere on future resets, run database step 007 (see "Admin password reset" in the README).
        </p>
      )}
      <p className="mt-4 select-all rounded-lg bg-brand-50 px-4 py-3 text-center font-mono text-2xl font-bold tracking-wider" aria-label="Temporary password">{password}</p>
      <div className="mt-4 flex flex-wrap gap-2">
        {number
          ? <a href={whatsappLink(number, text)} target="_blank" rel="noopener" className="inline-flex items-center rounded-lg bg-[#1fa855] px-4 py-2 text-sm font-semibold text-white hover:bg-[#178a45]">Send on WhatsApp</a>
          : <p className="w-full text-sm text-amber-800">{member.phone} doesn't look like a WhatsApp number, so copy the password and send it yourself.</p>}
        <Button variant="ghost" onClick={copy}>{copied ? 'Copied ✓' : 'Copy password'}</Button>
        <Button variant="ghost" onClick={onDone}>Done</Button>
      </div>
    </>
  )
}


function changeText(ch: MemberChange, who: string) {
  const label = (v: string | null) => {
    if (ch.field === 'status') return statusLabel[v as MemberStatus] ?? v
    // Tier lines are from before database step 015, when there was a Basic / Silver / Gold tier.
    if (ch.field === 'tier') return v ? v.charAt(0).toUpperCase() + v.slice(1) : v
    if (ch.field === 'type') return membershipLabel[v as MembershipType] ?? v
    return v
  }
  if (ch.field === 'joined') return `${who} joined (${ch.newValue === 'approved' ? 'approved' : 'waiting for approval'})`
  if (ch.field === 'password') return ch.newValue === 'changed' ? `${who} changed their temporary password` : `${who}'s password was reset`
  if (ch.field === 'admin') return ch.newValue === 'true' ? `${who} was made an admin` : `${who} lost admin access`
  if (ch.field === 'status') return `${who}: ${label(ch.oldValue)} → ${label(ch.newValue)}`
  if (ch.field === 'type') return `${who}: membership ${label(ch.oldValue)} → ${label(ch.newValue)}`
  if (ch.field === 'super_admin') return ch.newValue === 'true' ? `${who} was made a Super Admin` : `${who} is no longer a Super Admin`
  if (ch.field === 'developer') return ch.newValue === 'true' ? `${who} was made the Developer` : `${who} is no longer the Developer`
  if (ch.field === 'card_id') return `${who}: Earth Card ID No. ${ch.oldValue ?? ''} → ${ch.newValue ?? ''}`
  if (ch.field === 'nationality') return `${who}: nationality ${countryName(ch.oldValue) || 'not set'} → ${countryName(ch.newValue) || 'not set'}`
  if (ch.field === 'two_step') return twoStepChange(who, ch.newValue, ch.oldValue)
  // Names, from database step 021 on. An empty display name means the registered name.
  if (ch.field === 'name') return `${who}: registered name ${ch.oldValue ?? ''} → ${ch.newValue ?? ''}`
  if (ch.field === 'display_name') return `${who}: display name ${ch.oldValue ?? 'not set'} → ${ch.newValue ?? 'not set'}`
  return `${who}: tier ${label(ch.oldValue)} → ${label(ch.newValue)}`
}

/** The elements a promo code is for: "All elements", or each element's coin and name. */
function PromoElements({ elements }: { elements: MembershipType[] }) {
  if (isForAllElements(elements)) return <span className="rounded-full bg-slate-100 px-2.5 py-0.5 text-xs font-semibold text-slate-700">All elements</span>
  return (
    <span className="flex flex-wrap justify-end gap-1" title={elementsText(elements)}>
      {sortElements(elements).map((t) => <MembershipBadge key={t} type={t} />)}
    </span>
  )
}

/** Tick the elements a code is for. "All elements" ticks or clears all five. */
function ElementPicker({ value, onChange, idPrefix }: { value: MembershipType[]; onChange: (v: MembershipType[]) => void; idPrefix: string }) {
  const all = isForAllElements(value)
  const flip = (t: MembershipType) => onChange(sortElements(value.includes(t) ? value.filter((x) => x !== t) : [...value, t]))
  const box = 'size-4 accent-brand-600'
  return (
    <fieldset className="space-y-2">
      <legend className="text-sm font-medium text-slate-700">For which elements?</legend>
      <div className="flex flex-wrap gap-x-4 gap-y-2 text-sm">
        <label htmlFor={`${idPrefix}-all`} className="flex items-center gap-2 font-medium">
          <input id={`${idPrefix}-all`} type="checkbox" checked={all} onChange={() => onChange(all ? [] : [...MEMBERSHIP_TYPES])} className={box} />All elements
        </label>
        {MEMBERSHIP_TYPES.map((t) => (
          <label key={t} htmlFor={`${idPrefix}-${t}`} className="flex items-center gap-1.5">
            <input id={`${idPrefix}-${t}`} type="checkbox" checked={value.includes(t)} onChange={() => flip(t)} className={box} />
            <ElementCoin type={t} size={20} decorative />{elementName[t]}
          </label>
        ))}
      </div>
      {!value.length && <p className="text-xs text-red-600">Tick at least one element.</p>}
    </fieldset>
  )
}

export function AdminPromos({ me }: { me: Profile }) {
  const { promos, reds, err, act } = useAdminData(me)
  const [draft, setDraft] = useState({ code: '', description: '', discountType: 'percentage' as Promo['discountType'], discountValue: 10, elements: [...MEMBERSHIP_TYPES] as MembershipType[] })
  // The code whose elements are being changed, and the ticks so far.
  const [editing, setEditing] = useState<{ id: string; elements: MembershipType[] } | null>(null)
  const toggle = (p: Promo) => act(() => backend.savePromo({ ...p, isActive: !p.isActive }))
  const used = (p: Promo) => reds.filter((r) => r.promoId === p.id).length
  const input = 'w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:text-sm'
  const saveElements = (p: Promo) => {
    if (!editing?.elements.length) return
    act(async () => { await backend.savePromo({ ...p, elements: editing.elements }); setEditing(null) })
  }
  // Shown under a code on the phone, and in its own row on a PC, while its elements are being changed.
  const elementsEditor = (p: Promo) => editing?.id === p.id && (
    <div className="space-y-3 rounded-lg bg-slate-50 p-3">
      <ElementPicker idPrefix={`edit-${p.id}`} value={editing.elements} onChange={(v) => setEditing({ id: p.id, elements: v })} />
      <div className="flex gap-2">
        <Button type="button" disabled={!editing.elements.length} onClick={() => saveElements(p)}>Save elements</Button>
        <Button type="button" variant="ghost" onClick={() => setEditing(null)}>Cancel</Button>
      </div>
    </div>
  )
  const changeButton = (p: Promo) => editing?.id !== p.id && (
    <button type="button" onClick={() => setEditing({ id: p.id, elements: [...p.elements] })} className="text-xs font-semibold text-brand-700 underline">Change elements</button>
  )

  return (
    <div className="space-y-6">
      <AdminHeading title="Promo codes" sub="Turn offers on or off, add new ones and choose which elements each code is for." />
      {!seesOffers(me) && <Alert kind="info">My offers is off, so members can't see or redeem these codes. You can still get them ready.</Alert>}
      {err && <Alert kind="error">{err}</Alert>}

      {/* Phone: one card per code */}
      <ul className="space-y-3 md:hidden">
        {promos.map((p) => (
          <li key={p.id}>
            <Card className="!p-4">
              <div className="flex items-start justify-between gap-3">
                <span className="font-mono text-lg font-bold tracking-wider">{p.code}</span>
                <PromoElements elements={p.elements} />
              </div>
              <p className="mt-1 text-lg font-bold text-brand-700">{formatDiscount(p.discountType, p.discountValue)}</p>
              <p className="text-sm text-slate-600">{p.description}</p>
              <div className="mt-2">{changeButton(p)}{elementsEditor(p)}</div>
              <div className="mt-3 flex items-center justify-between border-t border-slate-100 pt-3 text-sm">
                <span className="text-slate-600">Redeemed <b className="text-slate-800">{used(p)}</b></span>
                <span className="flex items-center gap-2 text-slate-600">{p.isActive ? 'On' : 'Off'} <AdminSwitch on={p.isActive} label={`Active ${p.code}`} onChange={() => toggle(p)} /></span>
              </div>
            </Card>
          </li>
        ))}
        {!promos.length && <li><Card className="!p-4 text-sm text-slate-500">No promo codes yet.</Card></li>}
      </ul>

      {/* PC: table */}
      <Card className="hidden md:block">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead className="text-xs uppercase text-slate-500"><tr><th className="py-2">Code</th><th>Offer</th><th>Elements</th><th>Redeemed</th><th>Active</th></tr></thead>
            <tbody>
              {promos.map((p) => (
                <Fragment key={p.id}>
                  <tr className="border-t border-slate-100 align-top">
                    <td className="py-2 font-mono font-semibold">{p.code}</td>
                    <td className="py-2">{formatDiscount(p.discountType, p.discountValue)} — {p.description}</td>
                    <td className="py-2"><div className="flex flex-col items-start gap-1"><PromoElements elements={p.elements} />{changeButton(p)}</div></td>
                    <td className="py-2">{used(p)}</td>
                    <td className="py-2"><input type="checkbox" aria-label={`Active ${p.code}`} checked={p.isActive} onChange={() => toggle(p)} className="size-4 accent-brand-600" /></td>
                  </tr>
                  {editing?.id === p.id && <tr><td colSpan={5} className="pb-3">{elementsEditor(p)}</td></tr>}
                </Fragment>
              ))}
              {!promos.length && <tr><td colSpan={5} className="py-3 text-slate-500">No promo codes yet.</td></tr>}
            </tbody>
          </table>
        </div>
      </Card>

      <Card className="!p-4 md:!p-6">
        <h2 className="mb-4 text-lg font-semibold">Add a promo code</h2>
        <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); if (!draft.elements.length) return; act(async () => { await backend.savePromo({ ...draft, isActive: true }); setDraft({ ...draft, code: '', description: '' }) }) }}>
          <div className="grid gap-3 md:grid-cols-5">
            <input aria-label="New code" placeholder="CODE" value={draft.code} onChange={(e) => setDraft({ ...draft, code: e.target.value.toUpperCase() })} className={`${input} font-mono`} required />
            <input aria-label="Description" placeholder="Description" value={draft.description} onChange={(e) => setDraft({ ...draft, description: e.target.value })} className={`${input} md:col-span-2`} required />
            <div className="grid grid-cols-2 gap-3 md:col-span-2">
              <select aria-label="Discount type" value={draft.discountType} onChange={(e) => setDraft({ ...draft, discountType: e.target.value as Promo['discountType'] })} className={`${input} bg-white px-2`}><option value="percentage">%</option><option value="fixed">$ fixed</option></select>
              <input aria-label="Discount value" type="number" min={0.01} step="0.01" value={draft.discountValue} onChange={(e) => setDraft({ ...draft, discountValue: Number(e.target.value) })} className={input} />
            </div>
          </div>
          <ElementPicker idPrefix="new-promo" value={draft.elements} onChange={(v) => setDraft({ ...draft, elements: v })} />
          <Button type="submit" disabled={!draft.elements.length}>Add</Button>
        </form>
      </Card>
    </div>
  )
}

export function AdminSettings({ me, waNumber, onWaNumberSaved }: { me: Profile; waNumber: string; onWaNumberSaved: (n: string) => void }) {
  return (
    <div className="space-y-6">
      <AdminHeading title="Settings" sub="Business details used across the site." />
      {can(me, 'settings.whatsapp') && <WhatsappSetting current={waNumber} onSaved={onWaNumberSaved} />}
      {can(me, 'points.reasons') && (
        <Card>
          <h2 className="text-lg font-semibold">Reasons for giving points</h2>
          <p className="mt-1 text-sm text-slate-600">The list that staff choose from when they give points.</p>
          <a href="#admin/reasons" className="mt-3 inline-block text-sm font-semibold text-brand-700 underline">Open the list</a>
        </Card>
      )}
      {can(me, 'features.manage') && (
        <Card>
          <h2 className="text-lg font-semibold">Features</h2>
          <p className="mt-1 text-sm text-slate-600">Turn a feature on or off for everybody, on the website and in the phone app.</p>
          <a href="#admin/features" className="mt-3 inline-block text-sm font-semibold text-brand-700 underline">Open Features</a>
        </Card>
      )}
      {can(me, 'features.manage') && (
        <Card>
          <h2 className="text-lg font-semibold">Phone app</h2>
          <p className="mt-1 text-sm text-slate-600">Offer a new version: where members get it, and what is new.</p>
          <a href="#admin/phone-app" className="mt-3 inline-block text-sm font-semibold text-brand-700 underline">Open Phone app</a>
        </Card>
      )}
      {can(me, 'permissions.manage') && (
        <Card>
          <h2 className="text-lg font-semibold">Permissions</h2>
          <p className="mt-1 text-sm text-slate-600">Choose what each role can see and do.</p>
          <a href="#admin/permissions" className="mt-3 inline-block text-sm font-semibold text-brand-700 underline">Open Permissions</a>
        </Card>
      )}
      {can(me, 'permissions.manage') && (
        <Card>
          <h2 className="text-lg font-semibold">Two-step login</h2>
          <p className="mt-1 text-sm text-slate-600">See which staff use a code from their phone, require it, or help somebody who lost theirs.</p>
          <a href="#admin/two-step" className="mt-3 inline-block text-sm font-semibold text-brand-700 underline">Open Two-step login</a>
        </Card>
      )}
    </div>
  )
}

function WhatsappSetting({ current, onSaved }: { current: string; onSaved: (n: string) => void }) {
  const [value, setValue] = useState('+' + current)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [busy, setBusy] = useState(false)
  useEffect(() => { setValue('+' + current) }, [current])
  const normalized = normalizeWhatsappNumber(value)

  async function save(e: FormEvent) {
    e.preventDefault(); setMsg(null)
    if (!normalized) { setMsg({ kind: 'error', text: 'Enter the full number with country code, e.g. +65 8279 2132.' }); return }
    if (!window.confirm(`Change the business WhatsApp number to +${normalized}? New registrations and the footer link will use it straight away.`)) return
    setBusy(true)
    try { await backend.saveSettings({ whatsappNumber: normalized }); onSaved(normalized); setMsg({ kind: 'success', text: `Saved. Registrations now go to +${normalized}.` }) }
    catch (err) { setMsg({ kind: 'error', text: (err as Error).message }) }
    finally { setBusy(false) }
  }

  return (
    <Card>
      <h2 className="text-lg font-semibold">Business WhatsApp number</h2>
      <p className="mt-1 text-sm text-slate-600">New members' registration messages and the footer "Message us on WhatsApp" link go to this number.</p>
      <form onSubmit={save} className="mt-4 flex flex-wrap items-end gap-3">
        <div className="min-w-56 flex-1">
          <Field id="wa-number" label="Number with country code" type="tel" value={value} onChange={(e) => setValue(e.target.value)} placeholder="+65 8279 2132" />
        </div>
        <Button type="submit" disabled={busy || normalized === current}>{busy ? 'Saving…' : 'Save'}</Button>
        <a href={whatsappLink(normalized ?? current, 'Test message from the AnchorClub admin page')} target="_blank" rel="noopener"
          className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50">Test in WhatsApp</a>
      </form>
      {msg && <div className="mt-3"><Alert kind={msg.kind}>{msg.text}</Alert></div>}
    </Card>
  )
}

function AdminSwitch({ on, label, disabledReason, onChange }: { on: boolean; label: string; disabledReason?: string; onChange: (next: boolean) => void }) {
  return (
    <button
      type="button" role="switch" aria-checked={on} aria-label={label}
      disabled={!!disabledReason} title={disabledReason}
      onClick={() => onChange(!on)}
      className={`relative inline-flex h-6 w-11 shrink-0 items-center rounded-full transition focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 disabled:cursor-not-allowed disabled:opacity-60 ${on ? 'bg-brand-600' : 'bg-slate-300'}`}
    >
      <span className={`inline-block size-5 rounded-full bg-white shadow transition ${on ? 'translate-x-5' : 'translate-x-0.5'}`} />
    </button>
  )
}

export function Privacy() {
  return (
    <Card className="prose mx-auto max-w-2xl space-y-3 text-sm leading-relaxed">
      <h1 className="text-2xl font-bold">Privacy notice</h1>
      <p><b>Who we are.</b> {config.brandName} (“we”) runs this website, the phone app and the club behind them.</p>
      <p><b>What we keep about you.</b> Your name, email address, phone number, nationality, Earth Card ID number, element, the name and look you chose for your card, and the time you gave consent. Also what you do in the club: your points and every movement of them, the promo codes and rewards you use, the companies you list, and the introductions and deals you take part in. Your password is kept only in a form that nobody can read back.</p>
      <p><b>Why.</b> To run your membership, show you what is for your element, and contact you about it. We use nationality only to count members by country. We do this with your consent, given when you register.</p>
      <p><b>Who sees it.</b> Our staff, each only what their role allows. For a company you list, every approved member, who sees only what you typed about that company. For an introduction, the other member, who sees the contact details you typed for it only after both of you said yes. For a deal, the other member in it and the staff who handle deals. When you send or receive points, the other member sees your name.</p>
      <p><b>Chat.</b> Your chats are kept on your own phone, locked with a key that never leaves it. Our server only passes a message on, and drops it when every phone has it, or after 30 days. Photos, documents and voice messages go the same way, each locked with its own key, for 14 days at most. The people in a chat see your name, what you write, and when you received and read their messages. Every approved member finds you in chat’s list of members, with the name you show, your registered name, Earth Card ID number and element, and can write to you there; you can block them. For 12 months the server remembers that a message was sent, by whom and when, without its words, so that a report can be checked. When somebody reports a message, staff who handle reports see it, the few messages around it and the reported file; the file is deleted when the report is closed and the words 90 days after the report is closed. If you remove the app or lose your phone, your chats are gone.</p>
      <p><b>The phone app.</b> It uses the camera to read a QR code, and to take a photo when you send one in chat. It never looks through your photos: you choose one, and where it was taken is left out. It uses the microphone only while you record a voice message. Your fingerprint or face is checked by your phone; we never receive it. If you turn on chat alerts, Google delivers them, and they never hold what was written or by whom.</p>
      <p><b>Who works for us.</b> Our database and login are at Supabase, and our website is served by GitHub or Cloudflare. If our registration alert is on, Formspree forwards your registration details to our WhatsApp. When you register, WhatsApp (Meta) opens with your name, email, phone and nationality filled in; they are sent to us only if you tap Send. The home page shows videos from our YouTube channel in YouTube’s privacy-enhanced mode; loading or playing them connects your browser to YouTube (Google).</p>
      <p><b>How long.</b> While you are a member, and up to 12 months after you ask us to close your membership.</p>
      <p><b>Your rights.</b> You can ask us at any time to show, correct, export or delete what we have about you, or take back your consent. Message us on WhatsApp with the link at the bottom of this page. To have your account deleted you can also <a href="#delete-account" className="underline">ask here</a> or in the phone app.</p>
    </Card>
  )
}

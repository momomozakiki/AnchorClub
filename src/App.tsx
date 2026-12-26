import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { config, isDemoMode } from './config'
import { backend } from './data/backend'
import { resetDemoData } from './data/demoBackend'
import type { Profile } from './data/types'
import { Alert, Button, Card } from './ui/kit'
import { BottomNav, MobileTopBar, SideNav, type MyRewards } from './ui/nav'
import { Account, AdminClients, AdminPromos, AdminSettings, Home, Login, Privacy, ProfilePage, Register, SetNewPassword } from './ui/pages'
import { EMAIL_LINK_TEXT, openedWith } from './domain/emailLink'
import { movedLink } from './domain/moved'
import { whatsappLink } from './domain/whatsapp'
import { hasUnseenNews, lastSeenNews, markNewsSeen } from './domain/news'
import { NewsPage } from './ui/news'
import { ChatStaffPage } from './ui/chatStaff'
import { FeaturesPage } from './ui/featuresPage'
import { PhoneAppPage, PhoneAppSettings } from './ui/phoneApp'
import { ClosingsPage, DeleteAccountPage } from './ui/closeAccount'
import { CompaniesPage } from './ui/companies'
import { DealsPage } from './ui/deals'
import { IntroductionsPage } from './ui/introductions'
import type { Business } from './domain/introductions'
import { RewardsPage } from './ui/rewards'
import { ReasonsPage } from './ui/rewardsManage'
import { PermissionsPage } from './ui/permissionsPage'
import { memberStart, opensCompanies, opensNews, seesOffers } from './domain/features'
import { twoStepScreen } from './domain/twoStep'
import { TwoStepGate, TwoStepPage } from './ui/twoStep'
import { can, isStaff, settingsKeys, type PermissionKey } from './domain/permissions'

// Hash routing (#register) so the site works on any static host, incl. GitHub Pages.
const currentPath = () => '/' + window.location.hash.replace(/^#\/?/, '')

/** The website's old address after a move: says where it is now, and goes there by itself after a moment. */
function Moved({ to }: { to: string }) {
  useEffect(() => { const t = setTimeout(() => window.location.replace(to), 6000); return () => clearTimeout(t) }, [to])
  return (
    <main className="mx-auto max-w-md px-4 py-16">
      <Card className="space-y-4 text-center">
        <h1 className="text-2xl font-bold">{config.brandName} has moved</h1>
        <p className="text-sm text-slate-600">Our website has a new address. Your account and your points are the same. Log in once more there, and save the new address.</p>
        <a href={to} className="block rounded-lg bg-brand-600 px-4 py-2 font-medium break-all text-white hover:bg-brand-700">{new URL(to).host}</a>
      </Card>
    </main>
  )
}

export default function App() {
  const moved = movedLink(config.movedTo, window.location)
  return moved ? <Moved to={moved} /> : <Site />
}

function Site() {
  const [path, setPath] = useState(currentPath())
  const [me, setMe] = useState<Profile | null>(null)
  const [ready, setReady] = useState(false)
  // Live WhatsApp number from the database; falls back to config until loaded (or if not set up yet).
  const [waNumber, setWaNumber] = useState(config.whatsappNumber)
  // The password typed at login, kept in memory only for the "Set a new password" screen after an admin reset.
  const [loginPassword, setLoginPassword] = useState<string | null>(null)
  // Two-step login: 'later' is "Not now", so they go on as a member; 'now' is the button on their Profile page.
  const [code, setCode] = useState<'later' | 'now' | null>(null)

  useEffect(() => {
    const on = () => { setPath(currentPath()); window.scrollTo(0, 0) }
    window.addEventListener('hashchange', on)
    backend.getSettings().then((st) => setWaNumber(st.whatsappNumber)).catch(() => {})
    backend.currentProfile().then(setMe).catch(() => setMe(null)).finally(() => setReady(true))
    return () => window.removeEventListener('hashchange', on)
  }, [])

  // Red dot on the News tab when there is a post this member hasn't seen on this device.
  const [newsDot, setNewsDot] = useState(false)
  useEffect(() => {
    if (!me || me.mustChangePassword) { setNewsDot(false); return }
    if (path === '/news') { setNewsDot(false); return }
    let live = true
    backend.latestNewsAt().then((latest) => { if (live) setNewsDot(hasUnseenNews(latest, lastSeenNews(me.id))) }).catch(() => {})
    return () => { live = false }
  }, [me, path])
  const onNewsSeen = useCallback((latest: string | null) => { if (me) markNewsSeen(me.id, latest); setNewsDot(false) }, [me])

  // Red dot on Member companies for staff while a company waits for a check. Asked again on every page they open.
  const [waiting, setWaiting] = useState(0)
  useEffect(() => {
    if (!me || !can(me, 'companies.check')) { setWaiting(0); return }
    let live = true
    backend.companiesWaiting().then((n) => { if (live) setWaiting(n) }).catch(() => {})
    return () => { live = false }
  }, [me, path])

  // What this member still has to use and whether they confirm codes. The menu keeps Rewards for them while it is turned off.
  const [mine, setMine] = useState<MyRewards | undefined>()
  const askMine = useCallback(() => { if (me && !me.mustChangePassword) backend.rewardsMe().then(setMine).catch(() => {}); else setMine(undefined) }, [me])
  useEffect(askMine, [askMine, path])

  // Introductions and deals that wait for this person, and whether they have any at all, for the menu.
  const [business, setBusiness] = useState<Business | undefined>()
  const askBusiness = useCallback(() => { if (me && !me.mustChangePassword) backend.introductionsMe().then(setBusiness).catch(() => {}); else setBusiness(undefined) }, [me])
  useEffect(askBusiness, [askBusiness, path])

  // Open chat reports this staff member may handle.
  const [reports, setReports] = useState(0)
  const askReports = useCallback(() => { if (can(me, 'chat.moderate')) backend.chatReportsOpen().then(setReports).catch(() => {}); else setReports(0) }, [me])
  useEffect(askReports, [askReports, path])

  // The link to the phone app shows only when there is one to get.
  const [hasApp, setHasApp] = useState(false)
  const askApp = useCallback(() => { backend.phoneApp('android').then((a) => setHasApp(!!a)).catch(() => {}) }, [])
  useEffect(askApp, [askApp])

  const go = useCallback((p: string) => { window.location.hash = p.replace(/^\//, '') }, [])
  const logout = async (everywhere = false) => { await backend.logout(everywhere); setMe(null); setLoginPassword(null); setCode(null); go('/') }
  const onLogin = (p: Profile, password: string) => { setMe(p); setLoginPassword(p.mustChangePassword ? password : null) }

  // An admin page for those who hold any of these permissions (the database checks each action again).
  const allowed = (keys: PermissionKey[], el: ReactNode) => me ? (keys.some((k) => can(me, k)) ? el : <p>You don't have permission to open this page.</p>) : <Login go={go} onAuth={onLogin} waNumber={waNumber} />

  // A link or an open page may still lead to a feature that was turned off.
  const switchedOff = <p>This part of the club is turned off for now. <a href="#" className="font-medium text-brand-600 underline">Go to Home</a></p>
  // After a switch: this person's own menu follows at once. Others see it when they next open the site.
  const reloadMe = useCallback(async () => { const p = await backend.currentProfile().catch(() => null); if (p) setMe(p); return p }, [])

  // What the link in an email brought. Shown once, above whatever page opens; the address is an ordinary one again after the next click.
  const [mail, setMail] = useState(openedWith)
  useEffect(() => { if (mail && (me || path === '/login' || path === '/register')) setMail(null) }, [mail, me, path])

  let page
  if (!ready) page = <p className="text-slate-500">Loading…</p>
  else if (path === '/register') page = <Register go={go} onAuth={setMe} waNumber={waNumber} />
  else if (path === '/login') page = <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/privacy') page = <Privacy />
  else if (path === '/delete-account') page = <DeleteAccountPage key={me?.id} me={me} waNumber={waNumber} />
  else if (path === '/app') page = <PhoneAppPage />
  else if (path === '/account') page = me ? (seesOffers(me) ? <Account key={me.id + me.membershipType} me={me} /> : switchedOff) : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/news') page = me ? (opensNews(me) ? <NewsPage me={me} onSeen={onNewsSeen} /> : switchedOff) : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/companies' || path.startsWith('/companies/')) page = me ? (opensCompanies(me) ? <CompaniesPage me={me} path={path} waiting={waiting} business={business} /> : switchedOff) : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  // These always open and say themselves when they are turned off, because somebody may have one from before.
  else if (path === '/introductions' || path.startsWith('/introductions/')) page = me ? <IntroductionsPage key={me.id} me={me} path={path} business={business} onChanged={askBusiness} /> : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/deals' || path.startsWith('/deals/')) page = me ? <DealsPage key={me.id} me={me} path={path} business={business} onChanged={askBusiness} /> : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  // Always opens, and says itself when it is turned off: somebody who uses their last one then must still see that it is used.
  else if (path === '/rewards' || path.startsWith('/rewards/')) page = me ? <RewardsPage key={me.id} me={me} path={path} onChanged={askMine} /> : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/profile') page = me ? <ProfilePage me={me} onLogoutEverywhere={() => logout(true)} onTwoStepChanged={reloadMe} onTwoStepAsk={() => setCode('now')} /> : <Login go={go} onAuth={onLogin} waNumber={waNumber} />
  else if (path === '/admin' || path === '/admin/clients') page = allowed(['clients.view'], me && <AdminClients me={me} />)
  else if (path === '/admin/deletions') page = allowed(['members.delete'], <ClosingsPage />)
  else if (path === '/admin/promos') page = allowed(['promos.manage'], me && <AdminPromos me={me} />)
  else if (path === '/admin/chat' || path.startsWith('/admin/chat/')) page = allowed(['chat.moderate', 'chat.settings', 'chat.open_groups'], me && <ChatStaffPage key={me.id} me={me} path={path} onChanged={askReports} />)
  else if (path === '/admin/settings') page = allowed(settingsKeys, me && <AdminSettings me={me} waNumber={waNumber} onWaNumberSaved={setWaNumber} />)
  else if (path === '/admin/features') page = allowed(['features.manage'], <FeaturesPage onChanged={reloadMe} />)
  else if (path === '/admin/phone-app') page = allowed(['features.manage'], <PhoneAppSettings onChanged={askApp} />)
  else if (path === '/admin/reasons') page = allowed(['points.reasons'], <ReasonsPage />)
  else if (path === '/admin/two-step') page = allowed(['permissions.manage'], <TwoStepPage />)
  else if (path === '/admin/permissions') page = allowed(['permissions.manage'], <PermissionsPage />)
  else page = <Home go={go} me={me} mine={mine} business={business} />

  const demoBanner = isDemoMode && (
    <div className="bg-amber-100 px-4 py-2 text-center text-xs text-amber-900">
      Demo mode — data is stored only in this browser.{' '}
      <button className="underline" onClick={() => { resetDemoData(); window.location.reload() }}>Reset demo data</button>
    </div>
  )
  const footer = (
    <footer className="border-t border-slate-200 py-6 text-center text-xs text-slate-500">
      © {new Date().getFullYear()} {config.brandName} · <a href="#privacy" className="underline">Privacy</a> ·{' '}
      {hasApp && <><a href="#app" className="underline">Phone app</a> ·{' '}</>}
      <a href={whatsappLink(waNumber)} target="_blank" rel="noopener" className="underline">Message us on WhatsApp</a>
    </footer>
  )

  // One thing to do before the rest opens: the code of two-step login for staff, or a new password after a reset.
  const start = (p: Profile | null) => go(isStaff(p) ? '/admin' : memberStart(p))
  const step = twoStepScreen(me, code)
  const first = !me ? null
    : step ? <TwoStepGate key={me.id} me={me} screen={step} onSkip={() => setCode('later')}
        onChanged={async () => { const p = await reloadMe(); if (p && !p.mustChangePassword && !twoStepScreen(p)) { setCode(null); if (!isStaff(me)) start(p) } }} />
    : me.mustChangePassword ? <SetNewPassword me={me} knownPassword={loginPassword}
        onDone={() => { const done = { ...me, mustChangePassword: false }; setMe(done); setLoginPassword(null); reloadMe().then((p) => start(p ?? done)) }} />
    : null
  if (first) {
    return (
      <div className="flex min-h-screen flex-col">
        {demoBanner}
        <header className="border-b border-slate-200 bg-white">
          <nav className="mx-auto flex max-w-5xl items-center justify-between px-4 py-3">
            <span className="font-bold text-brand-900">{config.brandName}</span>
            <Button variant="ghost" onClick={() => logout()}>Log out</Button>
          </nav>
        </header>
        <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-10">{first}</main>
        {footer}
      </div>
    )
  }

  // Logged in: side bar on PC (768px and up), top bar + bottom tabs on phones.
  if (me) {
    return (
      <div className="md:flex">
        <SideNav me={me} path={path} onLogout={() => logout()} dots={{ news: newsDot, companies: waiting, business, reports }} mine={mine} />
        <div className="flex min-h-dvh min-w-0 flex-1 flex-col">
          {demoBanner}
          <MobileTopBar me={me} path={path} onLogout={() => logout()} />
          <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-6 md:px-8 md:py-10">{page}</main>
          <div className="pb-[calc(4.5rem+env(safe-area-inset-bottom))] md:pb-0">{footer}</div>
        </div>
        <BottomNav me={me} path={path} dots={{ news: newsDot, companies: waiting, business, reports }} mine={mine} />
      </div>
    )
  }

  // Visitors: the simple top header.
  return (
    <div className="flex min-h-screen flex-col">
      {demoBanner}
      <header className="border-b border-slate-200 bg-white">
        <nav className="mx-auto flex max-w-5xl items-center justify-between px-4 py-3">
          <a href="#" className="font-bold text-brand-900">{config.brandName}</a>
          <div className="flex items-center gap-3 text-sm">
            <a href="#login" className="text-slate-600 hover:text-brand-700">Log in</a>
            <Button onClick={() => go('/register')}>Join free</Button>
          </div>
        </nav>
      </header>
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-10">{mail && <div className="mb-6"><Alert kind={mail === 'confirmed' ? 'success' : 'info'}>{EMAIL_LINK_TEXT[mail]}</Alert></div>}{page}</main>
      {footer}
    </div>
  )
}

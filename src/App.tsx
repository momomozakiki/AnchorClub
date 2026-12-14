import { useCallback, useEffect, useState } from 'react'
import { config, isDemoMode } from './config'
import { backend } from './data/backend'
import { resetDemoData } from './data/demoBackend'
import type { Profile } from './data/types'
import { Button, TierBadge } from './ui/kit'
import { Account, Admin, Home, Login, Privacy, Register } from './ui/pages'
import { whatsappLink } from './domain/whatsapp'

// Hash routing (#register) so the site works on any static host, incl. GitHub Pages.
const currentPath = () => '/' + window.location.hash.replace(/^#\/?/, '')

export default function App() {
  const [path, setPath] = useState(currentPath())
  const [me, setMe] = useState<Profile | null>(null)
  const [ready, setReady] = useState(false)
  // Live WhatsApp number from the database; falls back to config until loaded (or if not set up yet).
  const [waNumber, setWaNumber] = useState(config.whatsappNumber)

  useEffect(() => {
    const on = () => setPath(currentPath())
    window.addEventListener('hashchange', on)
    backend.getSettings().then((st) => setWaNumber(st.whatsappNumber)).catch(() => {})
    backend.currentProfile().then(setMe).catch(() => setMe(null)).finally(() => setReady(true))
    return () => window.removeEventListener('hashchange', on)
  }, [])

  const go = useCallback((p: string) => { window.location.hash = p.replace(/^\//, '') }, [])
  const logout = async () => { await backend.logout(); setMe(null); go('/') }

  let page
  if (!ready) page = <p className="text-slate-500">Loading…</p>
  else if (path === '/register') page = <Register go={go} onAuth={setMe} waNumber={waNumber} />
  else if (path === '/login') page = <Login go={go} onAuth={setMe} />
  else if (path === '/privacy') page = <Privacy />
  else if (path === '/account') page = me ? <Account key={me.id + me.tier} me={me} /> : <Login go={go} onAuth={setMe} />
  else if (path === '/admin') page = me?.isAdmin ? <Admin me={me} waNumber={waNumber} onWaNumberSaved={setWaNumber} /> : me ? <p>Admins only.</p> : <Login go={go} onAuth={setMe} />
  else page = <Home go={go} me={me} />

  return (
    <div className="flex min-h-screen flex-col">
      {isDemoMode && (
        <div className="bg-amber-100 px-4 py-2 text-center text-xs text-amber-900">
          Demo mode — data is stored only in this browser.{' '}
          <button className="underline" onClick={() => { resetDemoData(); window.location.reload() }}>Reset demo data</button>
        </div>
      )}
      <header className="border-b border-slate-200 bg-white">
        <nav className="mx-auto flex max-w-5xl items-center justify-between px-4 py-3">
          <a href="#" className="font-bold text-brand-900">{config.brandName}</a>
          <div className="flex items-center gap-3 text-sm">
            {me ? (
              <>
                {me.isAdmin && <a href="#admin" className="text-slate-600 hover:text-brand-700">Admin</a>}
                <a href="#account" className="text-slate-600 hover:text-brand-700">My offers</a>
                <TierBadge tier={me.tier} />
                <Button variant="ghost" onClick={logout}>Log out</Button>
              </>
            ) : (
              <>
                <a href="#login" className="text-slate-600 hover:text-brand-700">Log in</a>
                <Button onClick={() => go('/register')}>Join free</Button>
              </>
            )}
          </div>
        </nav>
      </header>
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-10">{page}</main>
      <footer className="border-t border-slate-200 py-6 text-center text-xs text-slate-500">
        © {new Date().getFullYear()} {config.brandName} · <a href="#privacy" className="underline">Privacy</a> ·{' '}
        <a href={whatsappLink(waNumber)} target="_blank" rel="noopener" className="underline">Message us on WhatsApp</a>
      </footer>
    </div>
  )
}

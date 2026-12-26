import { opensCompanies, opensDeals, opensIntroductions, opensNews, opensRewards, seesOffers } from '../domain/features'
import type { Business } from '../domain/introductions'
import type { Counter } from '../domain/rewards'
import { opensChatCare } from '../domain/chatCare'
import { can, settingsKeys } from '../domain/permissions'
import type { ReactNode } from 'react'
import { config } from '../config'
import type { Profile } from '../data/types'
import { MembershipBadge } from './kit'

// Navigation for logged-in users: a side bar on screens 768px and wider (Tailwind `md`),
// and a top bar plus a bottom tab bar on phones. Visitors who aren't logged in keep the top header in App.tsx.

type IconName = 'home' | 'news' | 'companies' | 'offers' | 'chat' | 'clients' | 'promos' | 'settings' | 'logout' | 'profile'
/** dot: something new; its words are for screen readers. */
type NavItem = { href: string; label: string; short: string; icon: IconName; active: (path: string) => boolean; dot?: string | false }
/** What the menu marks with a red dot. companies: how many wait for this person's check. business: their introductions and deals.
 *  reports: open chat reports they may handle. */
export type Dots = { news?: boolean; companies?: number; business?: Business; reports?: number }
/** What this member still has to use, and whether they confirm other people's codes. */
export type MyRewards = { open: number; counter: Counter }

function navItems(me: Profile, dots: Dots = {}, mine?: MyRewards): { main: NavItem[]; admin: NavItem[] } {
  const main: NavItem[] = [
    { href: '#', label: 'Home', short: 'Home', icon: 'home', active: (p) => p === '/' },
    // Gone while the feature is off (Settings > Features).
    ...(opensNews(me) ? [{ href: '#news', label: 'News & Affairs', short: 'News', icon: 'news', active: (p: string) => p === '/news', dot: dots.news && 'new posts' } as NavItem] : []),
    // One place for doing business with each other, with a tab for each part that is on.
    ...businessItem(me, dots),
    // One place for both kinds of offers, with a tab for each: those that take points, and the promo codes.
    ...(opensRewards(me, mine) ? [{ href: '#rewards', label: seesOffers(me) ? 'Rewards and offers' : 'Rewards', short: 'Rewards', icon: 'offers', active: (p: string) => p.startsWith('/rewards') || p === '/account' } as NavItem]
      : seesOffers(me) ? [{ href: '#account', label: 'My offers', short: 'Offers', icon: 'offers', active: (p: string) => p === '/account' } as NavItem] : []),
  ]
  // Each admin page shows only for those who may use it (Settings > Permissions).
  const admin: NavItem[] = [
    ...(can(me, 'clients.view') ? [{ href: '#admin/clients', label: 'Clients', short: 'Clients', icon: 'clients', active: (p: string) => p === '/admin' || p === '/admin/clients' } as NavItem] : []),
    ...(can(me, 'promos.manage') ? [{ href: '#admin/promos', label: 'Promo codes', short: 'Promos', icon: 'promos', active: (p: string) => p === '/admin/promos' } as NavItem] : []),
    ...(opensChatCare(me) ? [{ href: '#admin/chat', label: 'Chat', short: 'Chat', icon: 'chat', active: (p: string) => p.startsWith('/admin/chat'), dot: !!dots.reports && 'open reports' } as NavItem] : []),
    ...(settingsKeys.some((k) => can(me, k)) ? [{ href: '#admin/settings', label: 'Settings', short: 'Settings', icon: 'settings', active: (p: string) => ['/admin/settings', '/admin/features', '/admin/phone-app', '/admin/permissions', '/admin/reasons'].includes(p) } as NavItem] : []),
  ]
  return { main, admin }
}

function businessItem(me: Profile, { companies, business }: Dots): NavItem[] {
  const intro = opensIntroductions(me, business), deals = opensDeals(me, business)
  if (!opensCompanies(me) && !intro && !deals) return []
  const href = opensCompanies(me) ? '#companies' : intro ? '#introductions' : '#deals'
  const label = opensCompanies(me) ? (intro ? 'Companies and introductions' : 'Member companies') : intro ? 'Introductions' : 'Deals'
  return [{ href, label, short: opensCompanies(me) ? 'Companies' : label, icon: 'companies', active: (p) => /^\/(companies|introductions|deals)/.test(p),
    dot: !!companies ? 'waiting for a check' : (business?.introductions || business?.deals) ? 'waiting for your answer' : false }]
}

const iconPaths: Record<IconName, ReactNode> = {
  home: <><path d="M3 10.5 12 3l9 7.5" /><path d="M5 9v12h14V9" /><path d="M10 21v-6h4v6" /></>,
  news: <><rect x="4" y="4" width="16" height="16" rx="2" /><path d="M8 8h8M8 12h8M8 16h5" /></>,
  companies: <><rect x="3" y="7" width="18" height="13" rx="2" /><path d="M9 7V5a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2M3 12.5h18M12 11.5v2" /></>,
  offers: <><path d="M3 7h18v3a2 2 0 0 0 0 4v3H3v-3a2 2 0 0 0 0-4Z" /><path d="M14 7v10" strokeDasharray="2 2" /></>,
  chat: <><path d="M4 5h16v11H9l-5 4Z" /><path d="M8 9h8M8 12h5" /></>,
  clients: <><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20a6.5 6.5 0 0 1 13 0" /><circle cx="17" cy="9" r="2.5" /><path d="M16.5 14.5A5 5 0 0 1 21.5 20" /></>,
  promos: <><path d="M3 12V3h9l9 9-9 9Z" /><circle cx="7.5" cy="7.5" r="1.5" /></>,
  settings: <><path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1" /><circle cx="15" cy="6" r="2" /><circle cx="9" cy="12" r="2" /><circle cx="17" cy="18" r="2" /></>,
  profile: <><circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0" /></>,
  logout: <><path d="M14 4h5v16h-5" /><path d="M9 8l-4 4 4 4" /><path d="M5 12h11" /></>,
}

export function Icon({ name, className = 'size-5' }: { name: IconName; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" className={className}>
      {iconPaths[name]}
    </svg>
  )
}

/** A small red dot on an icon: something new to see. */
function NewDot() {
  return <span className="absolute -top-0.5 -right-0.5 size-2.5 rounded-full bg-love-500 ring-2 ring-white" />
}

function SideLink({ item, path }: { item: NavItem; path: string }) {
  const on = item.active(path)
  return (
    <a href={item.href} aria-current={on ? 'page' : undefined}
      className={`flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition ${on ? 'bg-brand-50 text-brand-700' : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'}`}>
      <span className="relative"><Icon name={item.icon} />{item.dot && <NewDot />}</span>
      {item.label}
      {item.dot && <span className="sr-only">({item.dot})</span>}
    </a>
  )
}

/** Left side bar, shown from 768px wide. */
export function SideNav({ me, path, onLogout, dots, mine }: { me: Profile; path: string; onLogout: () => void; dots?: Dots; mine?: MyRewards }) {
  const { main, admin } = navItems(me, dots, mine)
  return (
    <aside className="sticky top-0 hidden h-dvh w-60 shrink-0 flex-col border-r border-slate-200 bg-white md:flex">
      <a href="#" className="px-6 py-5 text-lg font-bold text-brand-900">{config.brandName}</a>
      <nav aria-label="Main" className="flex-1 space-y-1 overflow-y-auto px-3">
        {main.map((i) => <SideLink key={i.href} item={i} path={path} />)}
        {admin.length > 0 && (
          <>
            <p className="px-3 pt-5 pb-1 text-xs font-semibold uppercase tracking-wider text-slate-400">Admin</p>
            {admin.map((i) => <SideLink key={i.href} item={i} path={path} />)}
          </>
        )}
      </nav>
      <div className="border-t border-slate-200 p-4">
        {/* Your name opens your Profile page (details and Change password). */}
        <a href="#profile" aria-current={path === '/profile' ? 'page' : undefined} title="Profile and password"
          className={`-m-2 flex items-center justify-between gap-2 rounded-lg p-2 transition ${path === '/profile' ? 'bg-brand-50' : 'hover:bg-slate-100'}`}>
          <div className="min-w-0">
            <p className="truncate text-sm font-medium">{me.name}</p>
            <p className="truncate text-xs text-slate-500">{me.email}</p>
          </div>
          {!me.isSuperAdmin && <MembershipBadge type={me.membershipType} />}
        </a>
        <button onClick={onLogout}
          className="mt-3 flex w-full items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium text-slate-600 transition hover:bg-slate-100 hover:text-slate-900">
          <Icon name="logout" />
          Log out
        </button>
      </div>
    </aside>
  )
}

/** Slim top bar for phones (under 768px). */
export function MobileTopBar({ me, path, onLogout }: { me: Profile; path: string; onLogout: () => void }) {
  return (
    <header className="sticky top-0 z-20 flex items-center justify-between gap-3 border-b border-slate-200 bg-white/95 px-4 py-3 backdrop-blur md:hidden">
      <a href="#" className="font-bold text-brand-900">{config.brandName}</a>
      <div className="flex items-center gap-2">
        {!me.isSuperAdmin && <MembershipBadge type={me.membershipType} />}
        <a href="#profile" aria-label="Profile and password" aria-current={path === '/profile' ? 'page' : undefined}
          className={`rounded-lg p-1.5 hover:bg-slate-100 ${path === '/profile' ? 'text-brand-600' : 'text-slate-600'}`}>
          <Icon name="profile" />
        </a>
        <button onClick={onLogout} aria-label="Log out" className="rounded-lg p-1.5 text-slate-600 hover:bg-slate-100">
          <Icon name="logout" />
        </button>
      </div>
    </header>
  )
}

/** Bottom tab bar for phones (under 768px). Leaves room for the iPhone home bar. */
export function BottomNav({ me, path, dots, mine }: { me: Profile; path: string; dots?: Dots; mine?: MyRewards }) {
  const { main, admin } = navItems(me, dots, mine)
  const items = [...main, ...admin]
  return (
    <nav aria-label="Main" className="fixed inset-x-0 bottom-0 z-20 border-t border-slate-200 bg-white/95 pb-[env(safe-area-inset-bottom)] backdrop-blur md:hidden">
      <ul className="grid" style={{ gridTemplateColumns: `repeat(${items.length}, minmax(0, 1fr))` }}>
        {items.map((i) => {
          const on = i.active(path)
          return (
            <li key={i.href}>
              <a href={i.href} aria-current={on ? 'page' : undefined}
                className={`flex flex-col items-center gap-0.5 py-2 font-medium ${items.length > 6 ? 'text-[10px] tracking-tight' : 'text-[11px]'} ${on ? 'text-brand-600' : 'text-slate-500'}`}>
                <span className="relative"><Icon name={i.icon} className="size-6" />{i.dot && <NewDot />}</span>
                {i.short}
                {i.dot && <span className="sr-only">({i.dot})</span>}
              </a>
            </li>
          )
        })}
      </ul>
    </nav>
  )
}

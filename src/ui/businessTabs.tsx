import type { Profile } from '../data/types'
import { opensCompanies, opensDeals, opensIntroductions } from '../domain/features'
import type { Business } from '../domain/introductions'

/** One place for doing business with other members: finding a company, being introduced, and the deals that came from it. */
export function BusinessTabs({ me, business, on }: { me: Profile; business?: Business; on: 'companies' | 'introductions' | 'deals' }) {
  const tabs = [
    opensCompanies(me) && { key: 'companies', href: '#companies', text: 'Companies', count: 0 },
    opensIntroductions(me, business) && { key: 'introductions', href: '#introductions', text: 'Introductions', count: business?.introductions ?? 0 },
    opensDeals(me, business) && { key: 'deals', href: '#deals', text: 'Deals', count: business?.deals ?? 0 },
  ].filter((x) => x !== false)
  if (tabs.length < 2) return null
  return (
    <nav aria-label="Business with members" className="grid max-w-lg auto-cols-fr grid-flow-col gap-1 rounded-xl bg-slate-200/70 p-1">
      {tabs.map((x) => (
        <a key={x.key} href={x.href} aria-current={x.key === on ? 'page' : undefined}
          className={`min-w-0 rounded-lg px-1 py-2 text-center text-sm font-semibold sm:px-4 ${x.key === on ? 'bg-white text-brand-900 shadow-sm' : 'text-slate-600 hover:text-slate-900'}`}>
          {x.text}{x.count > 0 && <span className="ml-1 rounded-full bg-love-500 px-1.5 text-xs text-white">{x.count}<span className="sr-only"> waiting for you</span></span>}
        </a>
      ))}
    </nav>
  )
}

export const toneClass = { good: 'bg-green-100 text-green-800', wait: 'bg-amber-100 text-amber-800', todo: 'bg-love-50 text-love-700', off: 'bg-slate-100 text-slate-600' }
export const inputClass = 'w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm'
export const linkClass = 'text-sm font-semibold text-brand-700 underline'
export const BUSINESS_NOT_READY = 'Introductions and deals show after database step 020 is run (supabase/migrations/020_introductions_deals.sql).'
export type Msg = { kind: 'error' | 'success' | 'info'; text: string }

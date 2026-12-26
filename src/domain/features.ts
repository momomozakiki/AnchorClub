// Pure business rules: no React, no Supabase, no fetch.
// Feature switches (database steps 017 and later). The database is the real guard: while a feature is off, has_perm() says no for the
// permission a member needs, so that permission is simply missing from my_permissions(). The site hides what it doesn't find
// there; only the Features page asks for the switches themselves.
import { can, type PermissionKey } from './permissions'

/** One switch, as the Features page shows it. Names and explanations come from the database, so a new one needs no new page. */
export interface FeatureSwitch {
  key: string
  label: string
  /** What members lose while it is off. */
  about: string
  on: boolean
  /** Null when nobody has changed it yet. */
  changedAt: string | null
  changedBy: string | null
  reason: string | null
}

/** The first switches, for demo mode. tests/features.test.ts checks this list against the database step. */
export const FEATURES: { key: string; label: string; about: string; permission: PermissionKey }[] = [
  { key: 'news', label: 'News', about: "Members can't see News. Staff can still write posts.", permission: 'news.read' },
  { key: 'offers', label: 'My offers', about: "Members can't see or redeem promo codes. Staff can still prepare them.", permission: 'offers.use' },
  { key: 'points_between_members', label: 'Points between members', about: 'Nobody can send points to another member. Top-ups and balances go on.', permission: 'points.send' },
  { key: 'companies', label: 'Member companies', about: "Members can't see or list companies. Staff can still check them.", permission: 'companies.use' },
]

/** The feature a permission belongs to, or null when no switch turns it off. */
export const featureOf = (key: PermissionKey): string | null => FEATURES.find((f) => f.permission === key)?.key ?? null

type Holder = { permissions?: readonly string[] } | null | undefined
export const seesNews = (me: Holder) => can(me, 'news.read')
export const seesOffers = (me: Holder) => can(me, 'offers.use')
/** Staff who write News keep the page while it is off for members. */
export const opensNews = (me: Holder) => seesNews(me) || can(me, 'news.post') || can(me, 'news.edit')

export const seesCompanies = (me: Holder) => can(me, 'companies.use')
/** Staff who check companies keep the page while it is off for members. */
export const opensCompanies = (me: Holder) => seesCompanies(me) || can(me, 'companies.check')

/** Where a member lands after logging in. */
export const memberStart = (me: Holder) => (seesOffers(me) ? '/account' : '/')

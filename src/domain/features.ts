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

/** The first switches, for demo mode. tests/features.test.ts checks this list against the database steps. The switch for
 *  two-step login (step 022) isn't here: no permission hangs on it, and demo mode has no such login. */
export const FEATURES: { key: string; label: string; about: string; permission: PermissionKey }[] = [
  { key: 'news', label: 'News', about: "Members can't see News. Staff can still write posts.", permission: 'news.read' },
  { key: 'offers', label: 'My offers', about: "Members can't see or redeem promo codes. Staff can still prepare them.", permission: 'offers.use' },
  { key: 'points_between_members', label: 'Points between members', about: 'Nobody can send points to another member. Top-ups and balances go on.', permission: 'points.send' },
  { key: 'companies', label: 'Member companies', about: "Members can't see or list companies. Staff can still check them.", permission: 'companies.use' },
  { key: 'club_rewards', label: 'Club rewards', about: 'Nobody can swap points for a club reward. A reward somebody already has can still be used.', permission: 'rewards.use' },
  { key: 'partner_offers', label: 'Partner offers', about: "Nobody can swap points for a partner's offer. An offer somebody already has can still be used.", permission: 'partner_offers.use' },
  { key: 'introductions', label: 'Introductions', about: "Nobody can start an introduction or say yes to one. Members who have met still see each other's details.", permission: 'introductions.use' },
  { key: 'deal_records', label: 'Deal records', about: "Members can't record new deals. Old records are kept and can still be confirmed or corrected.", permission: 'deals.use' },
  { key: 'chat', label: 'Chat', about: 'Nobody can write or receive messages. Chats stay on the phones, and waiting messages wait up to 30 days.', permission: 'chat.use' },
  { key: 'chat_direct', label: 'Club chat and one to one', about: "Members can't write to the club, and staff can't write to one person. Group chats go on.", permission: 'chat.direct' },
  { key: 'chat_members', label: 'Members write to each other', about: "Members don't see each other in chat, and can't write to each other. Groups, the club chat and staff go on.", permission: 'chat.members' },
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

type Business = { any: boolean }
/** Introductions and deals stay for staff, and for whoever has one already, while they are turned off. */
export const opensIntroductions = (me: Holder, mine?: Business) => can(me, 'introductions.use') || can(me, 'introductions.manage') || !!mine?.any
export const opensDeals = (me: Holder, mine?: Business) => can(me, 'deals.use') || can(me, 'deals.manage') || !!mine?.any

/** Something to swap points for: from the club, from partners, or both. */
export const seesRewards = (me: Holder) => can(me, 'rewards.use') || can(me, 'partner_offers.use')
/** Rewards also stays in the menu for staff, for whoever still has something to use, and for the owner of a partner company. */
export const opensRewards = (me: Holder, mine?: { open: number; counter: unknown }) =>
  seesRewards(me) || can(me, 'rewards.manage') || can(me, 'rewards.confirm') || !!mine?.open || !!mine?.counter

/** Where a member lands after logging in. */
export const memberStart = (me: Holder) => (seesOffers(me) ? '/account' : '/')

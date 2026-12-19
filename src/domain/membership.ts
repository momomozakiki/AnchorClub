// Pure business rules: no React, no Supabase, no fetch.
// Membership types are the five elements: 金 Gold, 木 Wood, 水 Water, 火 Fire, 土 Earth (from database step 014;
// before it they were Fire, Wind, Wood, Water, Earth, and Wind became Gold). No members under other members.
// They are separate from the Basic / Silver / Gold tier, which decides which promos a member sees.
// The same list is in the database: public.membership_type (supabase/migrations/008 and 014).
export const MEMBERSHIP_TYPES = ['gold', 'wood', 'water', 'fire', 'earth'] as const
export type MembershipType = (typeof MEMBERSHIP_TYPES)[number]

export const membershipLabel: Record<MembershipType, string> = { gold: '金 Gold', wood: '木 Wood', water: '水 Water', fire: '火 Fire', earth: '土 Earth' }

/** The element's name without its character, for beside its coin, which already shows the character. */
export const elementName: Record<MembershipType, string> = { gold: 'Gold', wood: 'Wood', water: 'Water', fire: 'Fire', earth: 'Earth' }

/** A Super Admin (or the Developer) has no element: they create any element's points (database step 014). */
export const ALL_ELEMENTS = 'All elements (Super Admin)'

/** A member's element as shown, or "All elements (Super Admin)". */
export const membershipText = (p: { membershipType: MembershipType; isSuperAdmin?: boolean }) =>
  p.isSuperAdmin ? ALL_ELEMENTS : membershipLabel[p.membershipType] ?? p.membershipType

/** New members start as this type. */
export const STARTING_TYPE: MembershipType = 'gold'

/** The starting points for each type. Admins can change them on the Settings page. */
export const DEFAULT_POINTS: Record<MembershipType, number> = {
  gold: 1_000_000,
  wood: 3_000_000,
  water: 7_000_000,
  fire: 10_000_000,
  earth: 12_000_000,
}

/** Highest points amount the database accepts (public.membership_types.points). */
export const MAX_POINTS = 999_999_999_999

/** Earth Card ID numbers are 8 digits, from 00000000 (the Developer) to 99999999. */
export const EARTH_CARD_DIGITS = 8

/** 1 -> "00000001" */
export const earthCardNo = (n: number) => String(n).padStart(EARTH_CARD_DIGITS, '0')

/** 1 -> "[ Earth Card ID No. 00000001 ]" */
export const earthCardLabel = (n: number) => `[ Earth Card ID No. ${earthCardNo(n)} ]`

/** 1000000 -> "1,000,000" */
export const formatPoints = (n: number) => n.toLocaleString('en-US')

/** What an admin typed in a points box -> a whole number, or null if it isn't one.
 *  Accepts "1000000", "1,000,000", "1.000.000" and "1 000 000". */
export function parsePoints(text: string): number | null {
  const t = text.trim()
  // Plain digits, or digits in groups of three (so "1.5" is refused, not read as 15).
  if (!/^[0-9]+$/.test(t) && !/^[0-9]{1,3}([,. ][0-9]{3})+$/.test(t)) return null
  const digits = t.replace(/[,. ]/g, '')
  if (digits.length > 12) return null
  const n = Number(digits)
  return n <= MAX_POINTS ? n : null
}

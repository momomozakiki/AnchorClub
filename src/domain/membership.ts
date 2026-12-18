// Pure business rules: no React, no Supabase, no fetch.
// Membership types are all on the same level: no ranking, and no members under other members.
// They are separate from the Basic / Silver / Gold tier, which decides which promos a member sees.
// The same list is in the database: public.membership_type (supabase/migrations/008_earth_card_and_membership.sql).
export const MEMBERSHIP_TYPES = ['fire', 'wind', 'wood', 'water', 'earth'] as const
export type MembershipType = (typeof MEMBERSHIP_TYPES)[number]

export const membershipLabel: Record<MembershipType, string> = { fire: 'Fire', wind: 'Wind', wood: 'Wood', water: 'Water', earth: 'Earth' }

/** New members start as this type. */
export const STARTING_TYPE: MembershipType = 'fire'

/** The starting points for each type. Admins can change them on the Settings page. */
export const DEFAULT_POINTS: Record<MembershipType, number> = {
  fire: 1_000_000,
  wind: 3_000_000,
  wood: 7_000_000,
  water: 10_000_000,
  earth: 12_000_000,
}

/** Highest points amount the database accepts (public.membership_types.points). */
export const MAX_POINTS = 999_999_999_999

/** Earth Card ID numbers are 8 digits, from 00000001 to 99999999. */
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

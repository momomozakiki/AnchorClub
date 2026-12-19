// Rules for top-ups, the same ones the database enforces in
// supabase/migrations/013_super_admin_topups.sql. The website and the demo use them
// to check a form before sending it; the database checks everything again.

export const PIN_RE = /^\d{6}$/

export interface TopUpCheck {
  /** The one doing it is the Super Admin (creates and deletes points). */
  superAdmin: boolean
  /** Their own top-up stock (admins). */
  myStock: number
  /** Points they topped up to this member and haven't taken back (admins can take back only these). */
  given: number
  /** The member's points balance now. */
  balance: number
  self: boolean
  /** Positive: top up. Negative: take back. */
  amount: number
  reason: string
  pin: string
}

/** Null when allowed, otherwise what to tell the admin. */
export function topUpError(c: TopUpCheck): string | null {
  if (c.self) return 'Another admin must change your own points.'
  if (!Number.isSafeInteger(c.amount) || c.amount === 0 || Math.abs(c.amount) > 999_999_999_999) return 'Enter an amount other than 0.'
  const reason = c.reason.trim()
  if (reason.length < 3 || c.reason.length > 200) return 'Give a reason (3 to 200 characters).'
  if (!PIN_RE.test(c.pin)) return 'Enter your 6-digit points PIN.'
  if (c.amount < 0 && c.balance < -c.amount) return `This member only has ${c.balance} points.`
  if (c.amount < 0 && !c.superAdmin && c.given < -c.amount)
    return `You can take back at most the ${c.given} points you topped up to this member. The Super Admin can remove more.`
  if (c.amount > 0 && !c.superAdmin && c.myStock < c.amount) return `Your top-up stock is ${c.myStock} points. Ask the Super Admin for more.`
  return null
}

export interface StockCheck {
  superAdmin: boolean
  self: boolean
  /** The target is an approved admin who isn't the Super Admin. */
  targetIsAdmin: boolean
  targetStock: number
  amount: number
  reason: string
  pin: string
}

export function stockError(c: StockCheck): string | null {
  if (!c.superAdmin) return 'Only the Super Admin can give or take back top-up stock.'
  if (c.self) return "The Super Admin doesn't need stock."
  if (!Number.isSafeInteger(c.amount) || c.amount === 0 || Math.abs(c.amount) > 999_999_999_999) return 'Enter an amount other than 0.'
  const reason = c.reason.trim()
  if (reason.length < 3 || c.reason.length > 200) return 'Give a reason (3 to 200 characters).'
  if (!PIN_RE.test(c.pin)) return 'Enter your 6-digit points PIN.'
  if (c.amount > 0 && !c.targetIsAdmin) return "Only an approved admin whose points aren't on hold can hold stock."
  if (c.amount < 0 && c.targetStock < -c.amount) return `This admin only holds ${c.targetStock} stock.`
  return null
}

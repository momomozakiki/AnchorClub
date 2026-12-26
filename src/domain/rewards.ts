// Pure business rules: no React, no Supabase, no fetch.
// Club rewards, partner offers and the reasons for giving points (database step 019, docs/club-rewards.md). The database
// decides everything; this file has the shapes (with the names the database uses), the words and the form checks.

/** Something a member can swap points for. partner is empty for a reward from the club itself. */
export interface Reward {
  id: string
  /** Goes up with every change, so nobody pays a price they didn't see. */
  rev: number
  title: string
  about: string | null
  how_to_use: string | null
  points: number
  partner: string | null
  partner_about: string | null
  /** Set when the partner is a member company. */
  company_id: string | null
  /** Null: no limit. */
  left: number | null
  per_member: number | null
  mine_left: number | null
  last_day: string | null
  /** The last day to use it when it is swapped today. */
  use_by: string
}

/** open: can be used. ended: its last day has passed. */
export type ClaimState = 'open' | 'used' | 'cancelled' | 'ended'
/** One swap, in the words of that moment. */
export interface Claim {
  id: string
  code: string
  title: string
  about?: string
  how_to_use?: string
  partner?: string
  partner_about?: string
  points: number
  state: ClaimState
  swapped_at: string
  use_by: string
  used_at: string | null
  cancelled_at: string | null
  /** Why staff cancelled it. */
  note: string | null
  /** The member may cancel it: a club reward that can still be used. */
  own_cancel: boolean
  /** The member marks it as used in front of the partner. */
  use_now: boolean
}
/** At the counter. who and used_by only for staff. */
export type CounterClaim = Claim & { who: string | null; me?: boolean; used_by: string | null; cancelled_by?: string | null; why_not?: string | null }
/** What the owner of a partner company sees of what was used with them. */
export type PartnerUse = Pick<Claim, 'id' | 'title' | 'points' | 'state' | 'used_at'>
export type Counter = 'staff' | 'partner' | null

export interface RewardsHome {
  /** The two switches, for this person. */
  club: boolean
  partners: boolean
  counter: Counter
  balance: number
  pin_set: boolean
  rewards: Reward[]
  mine: Claim[]
}

export interface RewardContent {
  title: string
  about: string
  how_to_use: string
  points: string
  stock: string
  per_member: string
  valid_days: string
  last_day: string
  is_active: boolean
  /** Only when it is added. Empty: from the club. */
  partner_id: string
}
export interface ManagedReward {
  id: string; rev: number; partner_id: string | null; title: string; about: string | null; how_to_use: string | null; points: number
  stock: number | null; per_member: number | null; valid_days: number; last_day: string | null; is_active: boolean
  used: number; open: number
}
export interface Partner { id: string; name: string; about: string | null; company_id: string | null; member_company: boolean; is_active: boolean; on_view: boolean }
export interface PartnerContent { name: string; about: string; company_id: string; is_active: boolean }
export interface RewardsDesk { today: string; rewards: ManagedReward[]; partners: Partner[]; companies: { id: string; name: string }[] }

export interface PointReason { id: number; label: string; usual_points: number | null; on: boolean }

/** The part of the Backend for this feature. Those that can answer null do so while database step 019 hasn't been run. */
export interface RewardsBackend {
  rewardsHome(): Promise<RewardsHome | null>
  /** For the menu: how many this member can still use, and whether they confirm other people's. */
  rewardsMe(): Promise<{ open: number; counter: Counter }>
  /** Throws a Refusal; its code 'network' means nobody knows yet, and the same key can be tried again safely. */
  swapReward(id: string, rev: number, pin: string, key: string): Promise<{ balance: number; claim: Claim }>
  useRewardNow(id: string): Promise<Claim>
  /** Gives the points back. reason: only from staff. */
  cancelReward(id: string, reason: string | null): Promise<void>
  lookAtCode(code: string): Promise<CounterClaim>
  confirmCode(code: string): Promise<Claim>
  /** Staff: the newest swaps, or those that fit a name, Card ID, code or title. The owner of a partner company: what was used there. */
  recentClaims(find: string): Promise<(CounterClaim | PartnerUse)[]>
  rewardsDesk(): Promise<RewardsDesk | null>
  /** Without id: a new one. */
  saveReward(id: string | null, rev: number, content: RewardContent): Promise<void>
  savePartner(id: string | null, content: PartnerContent): Promise<void>
  /** The reasons for giving points. Null before step 019: then any words will do. */
  pointReasons(): Promise<PointReason[] | null>
  savePointReason(id: number | null, label: string, usualPoints: number | null, on: boolean): Promise<void>
  /** Sets the 6-digit points PIN. Needs the login password. */
  setPointsPin(password: string, pin: string): Promise<void>
}

export const REWARD_LIMITS = { title: 80, about: 1000, howToUse: 300, partnerName: 80, partnerAbout: 300, cancelReason: 100, reason: 60 }

/** "ABCDEFGH" -> "ABCD-EFGH", easier to read out. */
export const showCode = (code: string) => `${code.slice(0, 4)}-${code.slice(4)}`

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
/** "2027-01-25" -> "25 Jan 2027". A day, not a moment, so no time zone can shift it. */
export function dayText(day: string): string {
  const [y, m, d] = day.split('-').map(Number)
  return `${d} ${months[m - 1]} ${y}`
}

/** Why this member can't swap for it now, or null. The PIN isn't part of it. */
export function whyNotSwap(r: Reward, balance: number): string | null {
  if (r.left === 0) return 'None left'
  if (r.mine_left === 0) return r.per_member === 1 ? 'You’ve had this one' : 'You’ve had the most for each member'
  if (balance < r.points) return `You need ${(r.points - balance).toLocaleString('en-US')} more points`
  return null
}

export const emptyReward = (partnerId = ''): RewardContent => ({ title: '', about: '', how_to_use: '', points: '', stock: '', per_member: '1', valid_days: '30', last_day: '', is_active: true, partner_id: partnerId })
export const rewardContent = (r: ManagedReward): RewardContent => ({
  title: r.title, about: r.about ?? '', how_to_use: r.how_to_use ?? '', points: String(r.points), stock: r.stock === null ? '' : String(r.stock),
  per_member: r.per_member === null ? '' : String(r.per_member), valid_days: String(r.valid_days), last_day: r.last_day ?? '', is_active: r.is_active, partner_id: r.partner_id ?? '',
})

const whole = (t: string, low: number, high: number) => /^\d{1,9}$/.test(t.trim()) && Number(t) >= low && Number(t) <= high
/** The first things to mend, by box. The database checks all of it again. */
export function rewardProblems(c: RewardContent, today: string): Record<string, string> {
  const e: Record<string, string> = {}
  if (c.title.trim().length < 2) e.title = 'Give it a name.'
  if (!whole(c.points, 1, 999_999_999)) e.points = 'A whole number from 1.'
  if (c.stock.trim() && !whole(c.stock, 0, 1_000_000)) e.stock = 'A whole number, or empty.'
  if (c.per_member.trim() && !whole(c.per_member, 1, 1000)) e.per_member = 'From 1, or empty.'
  if (!whole(c.valid_days, 1, 365)) e.valid_days = 'From 1 to 365.'
  if (c.is_active && c.last_day && c.last_day < today) e.last_day = 'This day has passed.'
  return e
}
/** How many can still be swapped. Null: no limit. */
export const leftOf = (r: ManagedReward) => (r.stock === null ? null : Math.max(0, r.stock - r.used - r.open))

/** The rules of points_set_pin(). */
export function pinProblem(pin: string): string | null {
  if (!/^\d{6}$/.test(pin)) return 'The PIN must be 6 digits.'
  if (/^(\d)\1{5}$/.test(pin) || ['123456', '654321', '012345', '543210'].includes(pin)) return 'Please choose a PIN that is harder to guess.'
  return null
}

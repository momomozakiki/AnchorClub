// Pure rules for the admin Clients table: which columns there are, which are shown,
// how the admin's choice is remembered on this device, and how rows are sorted.
// No React, no Supabase. The name column is always shown, so it isn't in this list.

export const MEMBER_COLUMNS = [
  { id: 'idNo', label: 'Card ID' },
  { id: 'balance', label: 'Points balance' },
  { id: 'typePoints', label: 'Membership points' },
  { id: 'nationality', label: 'Nationality' },
  { id: 'status', label: 'Status' },
  { id: 'type', label: 'Membership' },
  { id: 'tier', label: 'Tier' },
  { id: 'phone', label: 'Phone' },
  { id: 'email', label: 'Email' },
  { id: 'joined', label: 'Joined' },
  { id: 'admin', label: 'Admin' },
  { id: 'password', label: 'Password reset' },
] as const

export type MemberColumn = (typeof MEMBER_COLUMNS)[number]['id']

/** Shown until the admin picks their own: short enough to read on a phone with a little sideways scroll. */
export const DEFAULT_COLUMNS: MemberColumn[] = ['idNo', 'balance', 'nationality', 'status', 'type', 'tier']

const ALL_IDS: readonly string[] = MEMBER_COLUMNS.map((c) => c.id)

/** Saved text -> the columns to show, in table order. Anything unknown or broken gives the default. */
export function readColumns(saved: string | null): MemberColumn[] {
  if (!saved) return [...DEFAULT_COLUMNS]
  try {
    const v: unknown = JSON.parse(saved)
    if (!Array.isArray(v)) return [...DEFAULT_COLUMNS]
    const picked = new Set(v.filter((x): x is string => typeof x === 'string' && ALL_IDS.includes(x)))
    // An empty list is a real choice (name only), so it is kept.
    return MEMBER_COLUMNS.map((c) => c.id).filter((id) => picked.has(id))
  } catch {
    return [...DEFAULT_COLUMNS]
  }
}

/** Turns one column on or off, keeping table order. */
export function toggleColumn(shown: MemberColumn[], id: MemberColumn): MemberColumn[] {
  const next = new Set(shown)
  if (next.has(id)) next.delete(id)
  else next.add(id)
  return MEMBER_COLUMNS.map((c) => c.id).filter((c) => next.has(c))
}

export type TableView = 'table' | 'cards'

export const readView = (saved: string | null): TableView => (saved === 'cards' ? 'cards' : 'table')

/** Columns the admin can sort by tapping the heading. */
export type SortKey = 'name' | 'idNo' | 'balance' | 'typePoints' | 'nationality' | 'joined'
export type Sort = { key: SortKey; dir: 'asc' | 'desc' } | null

export const isSortable = (id: string): id is SortKey => ['name', 'idNo', 'balance', 'typePoints', 'nationality', 'joined'].includes(id)

/** Tapping a heading: first tap sorts (numbers biggest first, names A to Z), the second flips it, the third goes back to the usual order. */
export function nextSort(current: Sort, key: SortKey): Sort {
  const first: 'asc' | 'desc' = key === 'balance' || key === 'typePoints' || key === 'joined' ? 'desc' : 'asc'
  if (!current || current.key !== key) return { key, dir: first }
  if (current.dir === first) return { key, dir: first === 'asc' ? 'desc' : 'asc' }
  return null
}

/** What one row needs for sorting. A missing number (no points account, no ID yet) always goes last. */
export interface SortRow {
  name: string
  memberNo: number | null
  balance: number | null
  typePoints: number | null
  /** The country's name, so it sorts A to Z by name; null when not set. */
  nationality: string | null
  registeredAt: string
  pending: boolean
}

/** No sort: members waiting for approval first, then newest first (as before). */
export function sortRows<T extends SortRow>(rows: T[], sort: Sort): T[] {
  const out = [...rows]
  if (!sort) {
    return out.sort((a, b) => Number(b.pending) - Number(a.pending) || b.registeredAt.localeCompare(a.registeredAt))
  }
  const sign = sort.dir === 'asc' ? 1 : -1
  const num = (a: number | null, b: number | null) => (a === null ? (b === null ? 0 : 1) : b === null ? -1 : sign * (a - b))
  return out.sort((a, b) => {
    let r = 0
    if (sort.key === 'name') r = sign * a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
    else if (sort.key === 'idNo') r = num(a.memberNo, b.memberNo)
    else if (sort.key === 'balance') r = num(a.balance, b.balance)
    else if (sort.key === 'typePoints') r = num(a.typePoints, b.typePoints)
    else if (sort.key === 'nationality') {
      // Not set always goes last.
      r = a.nationality === null ? (b.nationality === null ? 0 : 1) : b.nationality === null ? -1 : sign * a.nationality.localeCompare(b.nationality)
    }
    else r = sign * a.registeredAt.localeCompare(b.registeredAt)
    // Same value: keep a fixed order so rows don't jump about.
    return r || a.registeredAt.localeCompare(b.registeredAt)
  })
}

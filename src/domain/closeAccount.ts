// Asking for an account to be deleted (database step 032). Pure rules: no React, no Supabase.

/** Staff can delete an account this many days after the member asked. Until then the member can take it back. */
export const CLOSE_DAYS = 7

/** What a member sees about their own request. */
export interface MyClosing { on: boolean; asked: string | null; from: string | null; points: number; staff: boolean }

export interface Closing { id: string; name: string; card: number; phone: string; note: string | null; asked: string; from: string; ready: boolean; points: number; staff: boolean; code: boolean }
export interface Closed { card: number; at: string; by: string | null }

export interface CloseAccountBackend {
  /** Null when step 032 isn't there yet. */
  myClosing(): Promise<MyClosing | null>
  askClosing(note: string): Promise<void>
  stopClosing(): Promise<void>
  closings(): Promise<{ asked: Closing[]; closed: Closed[] } | null>
  /** Deletes the account for good. card: typed by staff. */
  closeAccount(id: string, card: number): Promise<void>
}

/** What has to happen before staff can delete this account, or null. The database checks the same. */
export function inTheWay(c: Pick<Closing, 'staff' | 'code' | 'points' | 'ready' | 'from'>, day: (iso: string) => string): string | null {
  if (c.staff) return 'This account is on the club’s staff. Take the role away first.'
  if (c.code) return 'An open Send code holds points. Cancel it first.'
  if (c.points > 0) return `There are still ${c.points.toLocaleString('en')} points. Ask the member what should happen with them.`
  if (!c.ready) return `Can be deleted from ${day(c.from)}. Until then the member can take it back.`
  return null
}

/** The number staff typed, or null. "00000012" and "12" are the same card. */
export const typedCard = (t: string): number | null => (/^\d{1,8}$/.test(t.trim()) ? Number(t.trim()) : null)

// News & Affairs 多管闲事: limits and helpers shared by the page, the demo and the tests.
// The database checks the same limits (supabase/migrations/010_news.sql); these are for friendly messages.

export const NEWS_TITLE_MAX = 120
export const NEWS_BODY_MAX = 5000

export interface NewsDraft {
  title: string
  body: string
  pinned: boolean
}

export function validateNews(d: NewsDraft): Record<string, string> {
  const e: Record<string, string> = {}
  const title = d.title.trim()
  const body = d.body.trim()
  if (!title) e.title = 'Please add a title.'
  else if (title.length > NEWS_TITLE_MAX) e.title = `Keep the title to ${NEWS_TITLE_MAX} characters.`
  if (!body) e.body = 'Please write the announcement.'
  else if (body.length > NEWS_BODY_MAX) e.body = `Keep it to ${NEWS_BODY_MAX.toLocaleString('en')} characters.`
  return e
}

/** Splits text into plain parts and web links, so links can be shown as links without running any HTML. */
export function linkParts(text: string): { text: string; href?: string }[] {
  const parts: { text: string; href?: string }[] = []
  const re = /\bhttps?:\/\/[^\s<>"']+/gi
  let last = 0
  for (const m of text.matchAll(re)) {
    // Leave a full stop, comma or closing bracket at the end of a sentence out of the link.
    const url = m[0].replace(/[.,;:!?)\]]+$/, '')
    const start = m.index ?? 0
    if (start > last) parts.push({ text: text.slice(last, start) })
    parts.push({ text: url, href: url })
    last = start + url.length
  }
  if (last < text.length) parts.push({ text: text.slice(last) })
  return parts
}

/** Pinned posts first, then newest first. */
export function sortNews<T extends { pinned: boolean; createdAt: string }>(posts: T[]): T[] {
  return [...posts].sort((a, b) => Number(b.pinned) - Number(a.pinned) || b.createdAt.localeCompare(a.createdAt))
}

/** "18 Dec 2026" in the reader's own time zone. */
export function newsDate(iso: string): string {
  return new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

// The News tab shows a dot when there is a post newer than the last one this member saw on this device.
const seenKey = (userId: string) => `anchorclub-news-seen-${userId}`
export function lastSeenNews(userId: string): string | null {
  try { return localStorage.getItem(seenKey(userId)) } catch { return null }
}
export function markNewsSeen(userId: string, latest: string | null) {
  if (!latest) return
  try { localStorage.setItem(seenKey(userId), latest) } catch { /* private mode: the dot just shows again */ }
}
export function hasUnseenNews(latest: string | null, seen: string | null): boolean {
  return !!latest && (!seen || Date.parse(latest) > Date.parse(seen))
}

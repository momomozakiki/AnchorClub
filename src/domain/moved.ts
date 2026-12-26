// Pure rules: no React, no Supabase, no fetch.
// The website's old address after a move (docs/own-address.md). VITE_MOVED_TO is set only where the old address is built.

/** The same page at the new address, or null while nothing has moved or this is the new address already. */
export function movedLink(movedTo: string | undefined, here: { origin: string; hash: string }): string | null {
  if (!movedTo) return null
  let to: URL
  try { to = new URL(movedTo) } catch { return null }
  if (to.protocol !== 'https:' || to.origin === here.origin) return null
  // Never carries a login over: what an email link brought stays behind.
  return `${to.origin}${to.pathname}${/^#\/?[a-z][a-z0-9/-]*$/i.test(here.hash) ? here.hash : ''}`
}

// Pure rules, and one look at the address: no React, no Supabase, no fetch.
// The link in the email "Confirm your email" (Supabase's own, once "Confirm email" is on: docs/own-address.md) opens the website with the
// answer behind the #. Supabase's code takes it away at once, so it is read here first: main.tsx loads this file before anything else.

export type EmailLink = 'confirmed' | 'expired' | 'failed'

/** What the link in an email brought, or null for an ordinary page. */
export function emailLink(hash: string): EmailLink | null {
  const q = new URLSearchParams(hash.replace(/^#\/?/, ''))
  if (q.get('access_token')) return q.get('type') === 'signup' || q.get('type') === 'email' ? 'confirmed' : null
  if (q.get('error') || q.get('error_code')) return q.get('error_code') === 'otp_expired' ? 'expired' : 'failed'
  return null
}

export const EMAIL_LINK_TEXT: Record<EmailLink, string> = {
  confirmed: 'Thank you, your email is confirmed. You can log in as soon as an admin has approved your membership.',
  expired: 'This link was used already, or it is too old. If you joined, try to log in: your email may be confirmed. Otherwise ask for a new link under Log in.',
  failed: 'This link doesn’t work. Ask for a new one under Log in, or message us on WhatsApp.',
}

/** What stood behind the # when the page opened. */
export const openedWith: EmailLink | null = typeof window === 'undefined' ? null : emailLink(window.location.hash)

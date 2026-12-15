// Temporary passwords that an admin sends a member on WhatsApp after a reset.
// The same code is copied into supabase/functions/admin-reset-password/index.ts, which makes
// the real ones; this copy is used by demo mode and the tests. Keep the two the same.

// No 0 O o 1 l I, so the password is easy to read and type from a phone screen.
export const TEMP_PASSWORD_ALPHABET = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'

/** 12 random characters in three groups, e.g. "kX7m-Q2wd-9hPa" (about 70 bits), with a lower case letter, a capital and a digit. */
export function makeTempPassword(): string {
  const a = TEMP_PASSWORD_ALPHABET
  const limit = 256 - (256 % a.length) // skip bytes above this, so every character is equally likely
  const byte = new Uint8Array(1)
  for (;;) {
    const chars: string[] = []
    while (chars.length < 12) {
      crypto.getRandomValues(byte)
      if (byte[0] < limit) chars.push(a[byte[0] % a.length])
    }
    const pw = [chars.slice(0, 4), chars.slice(4, 8), chars.slice(8)].map((g) => g.join('')).join('-')
    if (/[a-z]/.test(pw) && /[A-Z]/.test(pw) && /[0-9]/.test(pw)) return pw
  }
}

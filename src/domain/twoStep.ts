// Pure business rules: no React, no Supabase, no fetch.
// Two-step login for staff (database step 022). The database is the real guard: until the code is typed, my_permissions() has
// only what a member has. The site asks for the code, helps to set it up, and explains.

/** Where the logged-in staff member stands. Null for members, and while step 022 isn't there. */
export interface TwoStep {
  /** Its switch under Settings > Features. */
  on: boolean
  /** Every staff member has to use it. */
  required: boolean
  setUp: boolean
  /** This login passed the code. */
  done: boolean
  /** What their staff rights wait for. */
  due: 'code' | 'set_up' | null
  codesLeft: number
  phones: { id: string; name: string; since: string }[]
}

export interface TwoStepPerson { id: string; name: string; role: 'developer' | 'super_admin' | 'admin'; me: boolean; setUp: boolean; codesLeft: number; canHelp: boolean }
export interface TwoStepStaff { on: boolean; required: boolean; changedAt: string | null; changedBy: string | null; canRequire: boolean; staff: TwoStepPerson[] }

export interface TwoStepBackend {
  /** Starts setting it up: what the authenticator app has to scan or be told. Nothing counts until verifyTwoStep(). */
  startTwoStep(phoneName: string): Promise<{ id: string; qr: string; secret: string }>
  /** Checks the 6 digits. id: the one being set up; without it, any phone of theirs. */
  verifyTwoStep(code: string, id?: string): Promise<void>
  /** Ten new recovery codes, shown once. The old ones stop working. */
  newRecoveryCodes(): Promise<string[]>
  /** The phone is lost: a recovery code takes the authenticator away. Returns how many codes are left. */
  recoverTwoStep(code: string): Promise<number>
  removePhone(id: string): Promise<void>
  /** For the Developer and Super Admins. Null while step 022 isn't there. */
  twoStepStaff(): Promise<TwoStepStaff | null>
  /** Takes the two-step login of somebody else away, after checking that it is really them. */
  helpTwoStep(id: string, reason: string): Promise<void>
  requireTwoStep(on: boolean, reason: string): Promise<void>
}

/** The 6 digits as typed: "123 456" is fine. Null when it can't be a code. */
export const cleanCode = (typed: string): string | null => {
  const digits = typed.replace(/\D/g, '')
  return digits.length === 6 && !/[a-z]/i.test(typed) ? digits : null
}

/** A recovery code as typed, "abcd efgh" too. Null when it can't be one. */
export const cleanRecoveryCode = (typed: string): string | null => {
  const c = typed.toUpperCase().replace(/[^A-Z0-9]/g, '')
  return /^[2-9A-HJKMNP-Z]{8}$/.test(c) ? `${c.slice(0, 4)}-${c.slice(4)}` : null
}

/** The secret in groups of four, to read and type. */
export const spaced = (secret: string) => secret.replace(/(.{4})(?=.)/g, '$1 ')

export type TwoStepScreen = 'code' | 'set_up' | 'codes'
/** Which screen comes first after logging in, or null for none.
 *  A temporary password: the code comes before the new password, because Supabase takes one only from a login that has it, also while
 *  the switch is off. Setting it up comes after. "Not now" skips all but that. */
export function twoStepScreen(me: { mustChangePassword: boolean; twoStep?: TwoStep | null } | null | undefined, asked: 'later' | 'now' | null = null): TwoStepScreen | null {
  const t = me?.twoStep
  if (!t) return null
  const code = t.setUp && !t.done ? 'code' : null
  if (me.mustChangePassword) return code
  if (asked === 'later') return null
  if (asked === 'now' && code) return code
  if (!t.on) return null
  // Without recovery codes a lost phone needs somebody else's help, so they are made before anything else.
  return t.due ?? (t.done && t.setUp && t.codesLeft === 0 ? 'codes' : null)
}

/** A warning worth showing on the Profile page, or null. */
export const codesWarning = (left: number) =>
  left === 0 ? 'You have no recovery codes. Without them a lost phone means asking somebody else for help.'
    : left <= 3 ? `Only ${left} recovery ${left === 1 ? 'code is' : 'codes are'} left. Make new ones soon.` : null

export const recoveryFile = (codes: string[], brand: string, email: string, day: string) =>
  `${brand} recovery codes for ${email}\nMade on ${day}. Each works once, when you don't have your phone.\nKeep them away from that phone. Making new ones stops these.\n\n${codes.join('\n')}\n`

/** The words for a line in the change log. */
export function twoStepChange(who: string, what: string | null, reason: string | null): string {
  switch (what) {
    case 'set_up': return `${who} set up two-step login`
    case 'codes': return `${who} made new recovery codes`
    case 'recovered': return `${who} used a recovery code for two-step login`
    case 'wrong_codes': return `${who}: 5 wrong recovery codes. If it wasn't them, somebody knows their password`
    case 'phone_removed': return `${who} removed a phone from two-step login`
    case 'off': return `${who} stopped using two-step login`
    case 'helped': return `${who}'s two-step login was taken away${reason ? `: ${reason}` : ''}`
    default: return `${who}: two-step login changed`
  }
}

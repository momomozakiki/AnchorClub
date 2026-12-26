// The phone app: which version is the newest, and where to get it (database step 026). No React, no Supabase.
// The database checks everything again; these rules only help the person who types.

export type Platform = 'android' | 'iphone'
export const PLATFORMS: { key: Platform; name: string }[] = [{ key: 'android', name: 'Android' }, { key: 'iphone', name: 'iPhone' }]

/** What everybody may see. */
export interface NewestApp { version: string; build: number; link: string; notes: string | null; print: string | null; at: string }
/** What staff see and change. oldest: apps with a lower number ask for the update at each start. */
export interface AppVersion extends NewestApp { platform: Platform; oldest: number; by_email: string | null }
export type AppDraft = { version: string; build: string; link: string; notes: string; print: string; oldest: string }

export interface PhoneAppBackend {
  /** The app to offer for this kind of phone. Null: none, turned off, or step 026 isn't there yet. */
  phoneApp(platform: Platform): Promise<NewestApp | null>
  /** Staff: what is set now. Null when step 026 isn't there yet. */
  phoneApps(): Promise<{ site: string | null; versions: AppVersion[] } | null>
  /** Null instead of a version: nothing is offered for this kind of phone any more. */
  savePhoneApp(platform: Platform, v: AppDraft | null): Promise<void>
  /** The website's address for the links in the app. Empty: the one the app was built with. */
  saveSiteAddress(site: string): Promise<void>
}

export const draftOf = (v?: AppVersion): AppDraft =>
  ({ version: v?.version ?? '', build: v ? `${v.build}` : '', link: v?.link ?? '', notes: v?.notes ?? '', print: v?.print ?? '', oldest: `${v?.oldest ?? 0}` })

/** What is wrong with it, or null. */
export function draftProblem(d: AppDraft, was?: AppVersion): string | null {
  const whole = (s: string) => /^\d{1,7}$/.test(s.trim())
  if (!/^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(d.version.trim())) return 'Write the version like 0.13.0.'
  if (!whole(d.build) || Number(d.build) < 1) return 'Write the number after the plus sign, like 14.'
  if (was && Number(d.build) < was.build) return `The number must not go down: phones have ${was.build} already.`
  if (!/^https:\/\/[^\s<>"']{4,500}$/.test(d.link.trim())) return 'The link must start with https://'
  if (d.print.trim() && !/^[0-9a-f]{64}$/i.test(d.print.trim())) return "The SHA-256 has 64 letters and digits. Leave it empty if you don't have it."
  if (d.notes.length > 500) return 'What is new: 500 characters at most.'
  if (!whole(d.oldest) || Number(d.oldest) > Number(d.build)) return "The oldest number that is still fine can't be higher than the newest."
  return null
}

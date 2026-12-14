import type { Tier } from '../domain/tiers'
import type { RegistrationInput } from '../domain/validation'

export interface Profile {
  id: string
  email: string
  name: string
  phone: string
  tier: Tier
  isAdmin: boolean
  consentAt: string
  registeredAt: string
  /** Admin views only: false = the member hasn't confirmed their email yet. Undefined = not known. */
  emailConfirmed?: boolean
}

export interface Promo {
  id: string
  code: string
  description: string
  discountType: 'percentage' | 'fixed'
  discountValue: number
  minTier: Tier
  isActive: boolean
}

export interface Redemption {
  id: string
  userId: string
  promoId: string
  redeemedAt: string
}

export interface SiteSettings {
  /** Digits only, with country code, e.g. 6582792132 */
  whatsappNumber: string
}

export const EMAIL_NOT_CONFIRMED = "Your email isn't confirmed yet. Click the link we emailed you, or message us on WhatsApp and we'll confirm it for you."

/** The boundary between UI and storage. Two implementations: demo (localStorage) and Supabase. */
export interface Backend {
  mode: 'demo' | 'supabase'
  currentProfile(): Promise<Profile | null>
  /** Public settings, readable without logging in. */
  getSettings(): Promise<SiteSettings>
  /** Admins only. */
  saveSettings(s: SiteSettings): Promise<void>
  register(input: RegistrationInput): Promise<{ profile: Profile | null; needsEmailConfirm: boolean }>
  login(email: string, password: string): Promise<Profile>
  logout(): Promise<void>
  /** Returns only promos the current user is allowed to see. */
  myPromos(): Promise<Promo[]>
  myRedemptions(): Promise<Redemption[]>
  redeem(promoId: string): Promise<void>
  // admin
  listClients(): Promise<Profile[]>
  setTier(userId: string, tier: Tier): Promise<void>
  /** Give or remove admin access. Refuses removing yourself or the last admin. */
  setAdmin(userId: string, makeAdmin: boolean): Promise<void>
  /** Mark a member's email as confirmed so they can log in. */
  confirmEmail(userId: string): Promise<void>
  listAllPromos(): Promise<Promo[]>
  savePromo(p: Omit<Promo, 'id'> & { id?: string }): Promise<void>
  allRedemptions(): Promise<Redemption[]>
}

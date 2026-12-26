import type { MembershipType } from '../domain/membership'
import type { ChatCareBackend } from '../domain/chatCare'
import type { CloseAccountBackend } from '../domain/closeAccount'
import type { PhoneAppBackend } from '../domain/phoneApp'
import type { CompaniesBackend } from '../domain/companies'
import type { IntroductionsBackend } from '../domain/introductions'
import type { RewardsBackend } from '../domain/rewards'
import type { FeatureSwitch } from '../domain/features'
import type { PermissionChange, PermissionGrid, PermissionKey } from '../domain/permissions'
import type { TwoStep, TwoStepBackend } from '../domain/twoStep'
import type { NewsDraft } from '../domain/news'
import type { RegistrationInput } from '../domain/validation'

export interface Profile {
  id: string
  email: string
  name: string
  phone: string
  isAdmin: boolean
  /** A Super Admin creates points and gives admins top-up stock. Set only in the Supabase SQL Editor (database steps 013, 014). */
  isSuperAdmin: boolean
  /** The Developer: a Super Admin who always has every permission. One at most (database step 014). */
  isDeveloper: boolean
  /** What the signed-in person may do (database step 014). Empty for anyone else's profile. */
  permissions: PermissionKey[]
  consentAt: string
  registeredAt: string
  /** New members wait for an admin to approve them. */
  status: MemberStatus
  /** On after an admin resets their password: they must choose a new one before anything else. */
  mustChangePassword: boolean
  /** Staff only, for the logged-in person: where they stand with two-step login (database step 022). */
  twoStep?: TwoStep | null
  /** Earth Card ID No., given by the database at sign-up, never changed or reused. Null until database step 008 is run. */
  memberNo: number | null
  /** 金 Gold, 木 Wood, 水 Water, 火 Fire or 土 Earth: the membership tier, which decides the member's promo codes (database step 015). */
  membershipType: MembershipType
  /** Two-letter country code (e.g. SG), chosen at sign-up or set by an admin. Null: not set (members from before database step 012). */
  nationality: string | null
}

/** A member's transferable points balance (the QR transfers balance, separate from membership points). */
export interface PointAccount {
  balance: number
  /** An admin froze this member's points: they can't send or receive. */
  frozen: boolean
  /** Admins only: points they hold to top up members (given by the Super Admin). 0 before database step 013. */
  stock: number
}

export type MemberStatus = 'pending' | 'approved' | 'rejected'

/** One entry in the admin change log (who changed a member's status, admin access, element, nationality or password, and when). */
export interface MemberChange {
  id: number
  changedAt: string
  /** Null: at sign-up, or changed in the Supabase dashboard / SQL Editor. */
  changedBy: string | null
  changedByEmail: string | null
  memberId: string | null
  memberEmail: string
  /** For 'password', newValue is 'reset' (by an admin) or 'changed' (the member replaced the temporary one).
   *  'tier' lines are from before database step 015, when there was a Basic / Silver / Gold tier. */
  field: 'joined' | 'status' | 'admin' | 'tier' | 'password' | 'type' | 'nationality' | 'super_admin' | 'developer' | 'card_id' | 'name' | 'display_name' | 'two_step'
  oldValue: string | null
  newValue: string | null
}

export interface Promo {
  id: string
  code: string
  description: string
  discountType: 'percentage' | 'fixed'
  discountValue: number
  /** The elements this code is for (one to five). Super Admins can use any code. */
  elements: MembershipType[]
  isActive: boolean
}

export interface Redemption {
  id: string
  userId: string
  promoId: string
  redeemedAt: string
}

/** One News & Affairs announcement. Who posted and when are filled in by the database. */
export interface NewsPost {
  id: string
  title: string
  body: string
  pinned: boolean
  createdAt: string
  /** The admin's name at the time; null if not known. Shown to admins only. */
  createdByName: string | null
  /** Set when the title or text was changed after posting. */
  updatedAt: string | null
  updatedByName: string | null
}

export interface SiteSettings {
  /** Digits only, with country code, e.g. 6582792132 */
  whatsappNumber: string
}

// What members are told in each situation. Kept here so the demo and the real site say the same thing.
export const MSG = {
  joinedWaiting: "Thanks for joining! Your membership is waiting for an admin to approve it. You don't need to register again.",
  joinedMail: 'Thanks for joining! We sent you an email: press the link in it to confirm your address. Then an admin approves your membership. You don\'t need to register again.',
  confirmFirst: 'Your email isn\'t confirmed yet. Press the link in the email we sent you, or ask for a new one below. Look in your spam folder too.',
  mailSent: 'Sent. Look in your inbox, and in your spam folder.',
  stillWaiting: "Your membership is still waiting for admin approval. You don't need to register again. You can log in as soon as it's approved.",
  rejected: "Your membership wasn't approved. Message us on WhatsApp if you think this is a mistake.",
  alreadyRegistered: 'This email is already registered. Log in instead. If you joined recently, your membership may still be waiting for approval.',
  wrongLogin: 'Wrong email or password.',
  wrongCurrentPassword: 'Your current password is wrong.',
  samePassword: 'Choose a new password that is different from your current one.',
  newsNotSetUp: 'Database update needed: run supabase/migrations/010_news.sql in the Supabase SQL Editor.',
  resetNotSetUp: "Couldn't reach the password reset service. If it isn't set up yet, see \"Admin password reset\" in the README.",
  topupNotSetUp: 'Database update needed: run supabase/migrations/013_super_admin_topups.sql in the Supabase SQL Editor.',
}

/** Thrown when a member who isn't approved tries to log in; the message is one of MSG. */
export const loginRefusal = (status: MemberStatus) => (status === 'rejected' ? MSG.rejected : MSG.stillWaiting)

/** The boundary between UI and storage. Two implementations: demo (localStorage) and Supabase. */
export interface Backend extends CompaniesBackend, RewardsBackend, IntroductionsBackend, TwoStepBackend, ChatCareBackend, PhoneAppBackend, CloseAccountBackend {
  mode: 'demo' | 'supabase'
  currentProfile(): Promise<Profile | null>
  /** Public settings, readable without logging in. */
  getSettings(): Promise<SiteSettings>
  /** Admins only. */
  saveSettings(s: SiteSettings): Promise<void>
  /** profile is null when the new member has to wait for an admin to approve them. mail: they were sent an email to confirm their address first. */
  register(input: RegistrationInput): Promise<{ profile: Profile | null; mail?: boolean }>
  /** Sends the email "Confirm your email" again. The answer is the same for an address nobody registered. */
  resendConfirmation(email: string): Promise<void>
  login(email: string, password: string): Promise<Profile>
  /** Ends the login in this browser. everywhere: also in the phone app and every other browser. */
  logout(everywhere?: boolean): Promise<void>
  /** The logged-in member changes their own password (checks the current one first). Clears mustChangePassword. */
  changePassword(currentPassword: string, newPassword: string): Promise<void>
  /** Returns only promos the current user is allowed to see: for their element, or all of them for promo managers. */
  myPromos(): Promise<Promo[]>
  myRedemptions(): Promise<Redemption[]>
  redeem(promoId: string): Promise<void>
  // admin
  listClients(): Promise<Profile[]>
  /** The logged-in member's own points balance. Null when database step 009 hasn't been run yet. */
  myPointsBalance(): Promise<number | null>
  /** Admins only: every member's points balance, by member id. Null when database step 009 hasn't been run yet. */
  listPointAccounts(): Promise<Record<string, PointAccount> | null>
  /** Change a member's element (金 Gold to 土 Earth), which is their membership tier. Adds no points. Logged in the change log. */
  setMembershipType(userId: string, type: MembershipType): Promise<void>
  /** Admins only. Set (two-letter code) or clear (null) a member's nationality. Logged in the change log. */
  setNationality(userId: string, nationality: string | null): Promise<void>
  /** Give or remove admin access. Refuses removing yourself or the last admin. */
  setAdmin(userId: string, makeAdmin: boolean): Promise<void>
  /** Approve, reject or set back to waiting. Approving also lets them log in. */
  setStatus(userId: string, status: MemberStatus): Promise<void>
  /** Admins: top up (positive) or take back (negative) a member's points, with the admin's 6-digit points PIN. A top-up needs a
   *  reason from pointReasons(); taking back needs a few words. The same key again never moves points twice.
   *  An admin uses their top-up stock and can take back only what they topped up; the Super Admin creates and deletes points. */
  topUpPoints(userId: string, amount: number, reason: string, pin: string, key: string): Promise<{ balance: number; stock: number | null }>
  /** Super Admin only: give (positive) or take back (negative) an admin's top-up stock. */
  setAdminStock(userId: string, amount: number, reason: string, pin: string, key: string): Promise<{ stock: number }>
  /** Gives a member who isn't an admin a temporary password and returns it (shown once, never stored).
   *  They must choose a new password at their next login, and are logged out everywhere. Refuses yourself and other admins.
   *  loggedOut is false when the log-out step failed (database step 007 not run), null when the function didn't say. */
  resetPassword(userId: string): Promise<{ password: string; loggedOut: boolean | null }>
  /** Latest entries of the change log, newest first. Null when the database step hasn't been run yet. */
  listChanges(): Promise<MemberChange[] | null>
  /** News posts for approved members, pinned first then newest. Null when database step 010 hasn't been run yet. */
  listNews(): Promise<NewsPost[] | null>
  /** When the newest post was made (for the dot on the News tab); null if there are none. */
  latestNewsAt(): Promise<string | null>
  /** Admins only. Without id: a new post. */
  saveNews(p: NewsDraft & { id?: string }): Promise<void>
  /** Admins only. */
  deleteNews(id: string): Promise<void>
  listAllPromos(): Promise<Promo[]>
  savePromo(p: Omit<Promo, 'id'> & { id?: string }): Promise<void>
  allRedemptions(): Promise<Redemption[]>
  // permissions (database step 014)
  /** The Permissions page grid, for the Developer and Super Admins. Null when database step 014 hasn't been run yet. */
  permissionsGrid(): Promise<PermissionGrid | null>
  /** Saves changed cells with a reason (3 to 200 characters); all or nothing. Returns how many changed. */
  savePermissions(changes: PermissionChange[], reason: string): Promise<number>
  /** Puts the columns this person may change back to their defaults. Returns how many changed. */
  resetPermissions(reason: string): Promise<number>
  // feature switches (database step 017)
  /** Every switch, in order. Null when database step 017 hasn't been run yet. */
  listFeatures(): Promise<FeatureSwitch[] | null>
  /** Turns one feature on or off for everybody, with a reason (3 to 200 characters). */
  setFeature(key: string, on: boolean, reason: string): Promise<void>
}

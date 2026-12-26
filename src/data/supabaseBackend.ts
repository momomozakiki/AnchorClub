import { createClient, FunctionsHttpError } from '@supabase/supabase-js'
import { config } from '../config'
import { MEMBERSHIP_TYPES, STARTING_TYPE, type MembershipType } from '../domain/membership'
import type { FeatureSwitch } from '../domain/features'
import { defaultPermissions, PERMISSION_KEYS, roleOf, type PermissionGrid, type PermissionKey } from '../domain/permissions'
import { supabaseCompanies } from './supabaseCompanies'
import { supabaseChat } from './supabaseChat'
import { supabaseClose } from './supabaseClose'
import { supabasePhoneApp } from './supabasePhoneApp'
import { supabaseIntroductions } from './supabaseIntroductions'
import { askPoints, supabaseRewards } from './supabaseRewards'
import { supabaseTwoStep } from './supabaseTwoStep'
import { loginRefusal, MSG, type Backend, type MemberChange, type MemberStatus, type NewsPost, type PointAccount, type Profile, type Promo, type Redemption, type SiteSettings } from './types'

// Row shapes as stored in Postgres (snake_case) -> app shapes (camelCase).
// status is missing until supabase/migrations/005_approval_and_change_log.sql is run; everyone counts as approved then.
// must_change_password is missing until 006_password_reset.sql is run; member_no and membership_type until 008.
type ProfileRow = { id: string; email: string; name: string; phone: string; is_admin: boolean; consent_at: string; registered_at: string; status?: MemberStatus; must_change_password?: boolean; member_no?: number | string | null; membership_type?: MembershipType; nationality?: string | null; is_super_admin?: boolean; is_developer?: boolean }
type PromoRow = { id: string; code: string; description: string; discount_type: Promo['discountType']; discount_value: number | string; elements?: MembershipType[] | null; is_active: boolean }
type RedemptionRow = { id: string; user_id: string; promo_id: string; redeemed_at: string }
type ChangeRow = { id: number; changed_at: string; changed_by: string | null; changed_by_email: string | null; member_id: string | null; member_email: string; field: MemberChange['field']; old_value: string | null; new_value: string | null }

type NewsRow = { id: string; title: string; body: string; pinned: boolean; created_at: string; created_by_name: string | null; updated_at: string | null; updated_by_name: string | null }
const toNews = (r: NewsRow): NewsPost => ({ id: r.id, title: r.title, body: r.body, pinned: r.pinned, createdAt: r.created_at, createdByName: r.created_by_name, updatedAt: r.updated_at, updatedByName: r.updated_by_name })
// Table missing: database step 010 hasn't been run yet.
const newsMissing = (e: { code?: string } | null) => e?.code === 'PGRST205' || e?.code === '42P01'

const toProfile = (r: ProfileRow): Profile => ({ id: r.id, email: r.email, name: r.name, phone: r.phone, isAdmin: r.is_admin, isSuperAdmin: r.is_super_admin ?? false, isDeveloper: r.is_developer ?? false, permissions: [], consentAt: r.consent_at, registeredAt: r.registered_at, status: r.status ?? 'approved', mustChangePassword: r.must_change_password ?? false, memberNo: r.member_no == null ? null : Number(r.member_no), membershipType: r.membership_type ?? STARTING_TYPE, nationality: r.nationality ?? null })
const toPromo = (r: PromoRow): Promo => ({ id: r.id, code: r.code, description: r.description, discountType: r.discount_type, discountValue: Number(r.discount_value), elements: r.elements?.length ? r.elements : [...MEMBERSHIP_TYPES], isActive: r.is_active })
const toRedemption = (r: RedemptionRow): Redemption => ({ id: r.id, userId: r.user_id, promoId: r.promo_id, redeemedAt: r.redeemed_at })
const toChange = (r: ChangeRow): MemberChange => ({ id: r.id, changedAt: r.changed_at, changedBy: r.changed_by, changedByEmail: r.changed_by_email, memberId: r.member_id, memberEmail: r.member_email, field: r.field, oldValue: r.old_value, newValue: r.new_value })

function check<T>(res: { data: T | null; error: { message: string; code?: string } | null }): T {
  if (res.error) {
    if (res.error.code === '23505') throw new Error('Already exists (duplicate).')
    if (res.error.code === '42501') throw new Error('Not allowed.')
    // Function missing: the site was updated before the database step was run.
    if (res.error.code === '42P01' || res.error.code === 'PGRST205') throw new Error('Database update needed: run supabase/migrations/003_site_settings.sql in the Supabase SQL Editor.')
    if (res.error.code === '23514') throw new Error('That value is not valid.')
    if (res.error.code === 'PGRST202') throw new Error('Database update needed: run supabase/migrations/002_admin_switch.sql in the Supabase SQL Editor.')
    throw new Error(res.error.message)
  }
  return res.data as T
}

const STEP_017 = 'Database update needed: run supabase/migrations/017_feature_switches.sql in the Supabase SQL Editor.'
const STEP_014 = 'Database update needed: run supabase/migrations/014_roles_permissions.sql in the Supabase SQL Editor.'
const STEP_012 = 'Database update needed: run supabase/migrations/012_nationality.sql in the Supabase SQL Editor.'
const STEP_008 = 'Database update needed: run supabase/migrations/008_earth_card_and_membership.sql in the Supabase SQL Editor.'

/** Where the link in an email leads: this website, at whatever address it runs. */
const here = () => (typeof window === 'undefined' ? config.siteAddress : window.location.origin + window.location.pathname)

export function makeSupabaseBackend(): Backend {
  const sb = createClient(config.supabaseUrl!, config.supabaseAnonKey!)

  const twoStep = supabaseTwoStep(sb)

  // Ends the login in this browser only. Without a scope, Supabase also ends the member's login in the phone app.
  const endLogin = () => sb.auth.signOut({ scope: 'local' })

  async function profileFor(userId: string) {
    return toProfile(check(await sb.from('profiles').select('*').eq('id', userId).single()) as ProfileRow)
  }

  // The signed-in person's permissions. Before database step 014 everyone has their role's defaults.
  async function withPermissions(p: Profile): Promise<Profile> {
    // Staff may still have to type a code; until then the list below is a member's.
    const step = p.isAdmin ? await twoStep.twoStepMe().catch(() => null) : null
    const res = await sb.rpc('my_permissions')
    if (res.error?.code === 'PGRST202') return { ...p, twoStep: step, permissions: defaultPermissions(roleOf(p)) }
    const keys = (check(res) as string[] | null) ?? []
    return { ...p, twoStep: step, permissions: keys.filter((k): k is PermissionKey => (PERMISSION_KEYS as string[]).includes(k)) }
  }

  // The permission and feature functions answer { ok, message, ... } and never raise.
  async function permissionsCall(fn: string, args?: Record<string, unknown>) {
    const res = await sb.rpc(fn, args)
    if (res.error?.code === 'PGRST202') return null
    const r = check(res) as { ok?: boolean; message?: string; [k: string]: unknown }
    if (!r?.ok) throw new Error(r?.message ?? 'Something went wrong. Please try again.')
    return r
  }

  async function pointsCall(fn: string, args: Record<string, unknown>) {
    const r = await askPoints(sb, fn, args)
    // Function missing (or the old 4-argument version): database step 013 hasn't been run yet.
    if (!r) throw new Error(MSG.topupNotSetUp)
    return r
  }

  return {
    ...supabaseCompanies(sb),
    ...supabaseRewards(sb),
    ...supabaseIntroductions(sb),
    ...supabaseChat(sb),
    ...supabasePhoneApp(sb),
    ...supabaseClose(sb),
    ...twoStep,
    mode: 'supabase',
    async currentProfile() {
      const { data } = await sb.auth.getUser()
      if (!data.user) return null
      const p = await profileFor(data.user.id)
      // A member who isn't approved (or was rejected later) is signed out.
      if (p.status !== 'approved') { await endLogin(); return null }
      return withPermissions(p)
    },
    async getSettings(): Promise<SiteSettings> {
      const row = check(await sb.from('site_settings').select('whatsapp_number').single()) as { whatsapp_number: string }
      return { whatsappNumber: row.whatsapp_number }
    },
    async saveSettings(s) {
      const rows = check(await sb.from('site_settings')
        .update({ whatsapp_number: s.whatsappNumber, updated_at: new Date().toISOString() })
        .eq('id', true).select('id')) as unknown[]
      if (!rows.length) throw new Error('Not allowed.') // RLS hides the row from non-admins
    },
    async register(i) {
      const { data, error } = await sb.auth.signUp({
        email: i.email.trim(),
        password: i.password,
        options: { emailRedirectTo: here(), data: { name: i.name.trim(), phone: i.phone.trim(), nationality: i.nationality, consent: i.consent } },
      })
      if (error) {
        if (error.code === 'user_already_exists' || /already registered/i.test(error.message)) throw new Error(MSG.alreadyRegistered)
        throw new Error(error.message)
      }
      // With "Confirm email" on, Supabase hides an existing account behind a stand-in user with no identities.
      if (data.user?.identities?.length === 0) throw new Error(MSG.alreadyRegistered)
      // With "Confirm email" on there is no session yet: Supabase has sent an email. Approving the member confirms it too.
      if (!data.session || !data.user) return { profile: null, mail: true }
      const profile = await profileFor(data.user.id)
      if (profile.status !== 'approved') { await endLogin(); return { profile: null } }
      return { profile: await withPermissions(profile) }
    },
    async resendConfirmation(email) {
      const { error } = await sb.auth.resend({ type: 'signup', email: email.trim(), options: { emailRedirectTo: here() } })
      if (error?.status === 429) throw new Error('Too many emails. Wait a few minutes, then try again.')
      if (error) throw new Error(error.message)
    },
    async login(email, password) {
      const { data, error } = await sb.auth.signInWithPassword({ email: email.trim(), password })
      if (error) {
        // Only with "Confirm email" on: they haven't pressed the link, and nobody has approved them yet.
        if (error.code === 'email_not_confirmed' || /email not confirmed/i.test(error.message)) throw new Error(MSG.confirmFirst)
        if (error.code === 'invalid_credentials' || /invalid login credentials/i.test(error.message)) throw new Error(MSG.wrongLogin)
        throw new Error(error.message)
      }
      const p = await profileFor(data.user.id)
      if (p.status !== 'approved') { await endLogin(); throw new Error(loginRefusal(p.status)) }
      return withPermissions(p)
    },
    async logout(everywhere = false) {
      if (!everywhere) { await endLogin(); return }
      const { error } = await sb.auth.signOut({ scope: 'global' })
      if (error) throw new Error("Couldn't log out everywhere. Check your connection and try again.")
    },
    async changePassword(currentPassword, newPassword) {
      const { data } = await sb.auth.getUser()
      if (!data.user?.email) throw new Error('Please log in.')
      // Check the current password first, so a phone left logged in can't be used to take the account over.
      // With two-step login the check uses a login of its own, which ends right after: logging in again here would lose the code
      // that was typed, and Supabase changes a password only for a login that has it.
      const { data: level } = await sb.auth.mfa.getAuthenticatorAssuranceLevel()
      const second = level?.nextLevel === 'aal2'
      const checker = second ? createClient(config.supabaseUrl!, config.supabaseAnonKey!, { auth: { persistSession: false, autoRefreshToken: false, storageKey: 'password-check' } }) : sb
      const checked = await checker.auth.signInWithPassword({ email: data.user.email, password: currentPassword })
      if (checked.error) {
        if (checked.error.code === 'invalid_credentials' || /invalid login credentials/i.test(checked.error.message)) throw new Error(MSG.wrongCurrentPassword)
        throw new Error(checked.error.message)
      }
      if (second) await checker.auth.signOut({ scope: 'local' })
      const { error } = await sb.auth.updateUser({ password: newPassword })
      if (error) {
        if (error.code === 'insufficient_aal') throw new Error('Type the code from your authenticator app first, then change your password.')
        if (error.code === 'same_password') throw new Error(MSG.samePassword)
        throw new Error(error.message)
      }
      // Turns off "must change password" after an admin reset, and logs it. Does nothing otherwise.
      const done = await sb.rpc('finish_password_change')
      if (done.error && done.error.code !== 'PGRST202') throw new Error(done.error.message) // PGRST202: 006 not run yet
    },
    async myPromos() {
      // The database returns only active promos for the caller's element (any, for a Super Admin), or all of them for promo managers.
      return (check(await sb.from('promo_codes').select('*').order('created_at')) as PromoRow[]).map(toPromo)
    },
    async myRedemptions() {
      const { data } = await sb.auth.getUser()
      return (check(await sb.from('promo_redemptions').select('*').eq('user_id', data.user!.id)) as RedemptionRow[]).map(toRedemption)
    },
    async redeem(promoId) {
      const { data } = await sb.auth.getUser()
      check(await sb.from('promo_redemptions').insert({ user_id: data.user!.id, promo_id: promoId }))
    },
    async listClients() {
      return (check(await sb.from('profiles').select('*').order('registered_at', { ascending: false })) as ProfileRow[]).map(toProfile)
    },
    async setMembershipType(userId, type) {
      const res = await sb.rpc('set_member_type', { target: userId, new_type: type })
      if (res.error?.code === 'PGRST202') throw new Error(STEP_008)
      check(res)
    },
    async setNationality(userId, nationality) {
      const res = await sb.rpc('set_member_nationality', { target: userId, new_nationality: nationality ?? '' })
      if (res.error?.code === 'PGRST202') throw new Error(STEP_012)
      check(res)
    },
    async setAdmin(userId, makeAdmin) {
      check(await sb.rpc('set_member_admin', { target: userId, make_admin: makeAdmin }))
    },
    async setStatus(userId, status) {
      const res = await sb.rpc('set_member_status', { target: userId, new_status: status })
      if (res.error?.code === 'PGRST202') throw new Error('Database update needed: run supabase/migrations/005_approval_and_change_log.sql in the Supabase SQL Editor.')
      check(res)
    },
    async resetPassword(userId) {
      // Runs in the admin-reset-password Edge Function, which holds the secret key (see README).
      const { data, error } = await sb.functions.invoke('admin-reset-password', { body: { memberId: userId } })
      if (error) {
        if (error instanceof FunctionsHttpError) {
          const body = await error.context.json().catch(() => null) as { error?: string } | null
          if (body?.error) throw new Error(body.error)
          if (error.context.status === 401) throw new Error('Please log in again.')
          if (error.context.status === 404) throw new Error(MSG.resetNotSetUp)
        }
        throw new Error(MSG.resetNotSetUp)
      }
      const res = data as { password?: string; loggedOut?: string } | null
      if (!res?.password) throw new Error('Could not reset the password. Please try again.')
      // An older copy of the function doesn't say, so null: show no warning.
      return { password: res.password, loggedOut: res.loggedOut === 'yes' ? true : res.loggedOut === 'no' ? false : null }
    },
    async myPointsBalance() {
      const { data: auth } = await sb.auth.getUser()
      if (!auth.user) return null
      // A member reads only their own row (policy "read own points or admin").
      const res = await sb.from('point_accounts').select('balance').eq('member_id', auth.user.id).maybeSingle()
      if (res.error?.code === 'PGRST205' || res.error?.code === '42P01') return null
      const row = check(res) as { balance: number | string } | null
      return row ? Number(row.balance) : 0
    },
    async listPointAccounts() {
      // Admins can read every row (policy "read own points or admin" in 009_points_transfers.sql).
      const withStock = await sb.from('point_accounts').select('member_id, balance, frozen, stock')
      // Column missing: database step 013 hasn't been run yet, so nobody holds stock.
      const res = withStock.error?.code === '42703' ? await sb.from('point_accounts').select('member_id, balance, frozen') : withStock
      // Table missing: database step 009 hasn't been run yet.
      if (res.error?.code === 'PGRST205' || res.error?.code === '42P01') return null
      const out: Record<string, PointAccount> = {}
      for (const r of check(res) as { member_id: string; balance: number | string; frozen: boolean; stock?: number | string }[]) {
        out[r.member_id] = { balance: Number(r.balance), frozen: r.frozen, stock: Number(r.stock ?? 0) }
      }
      return out
    },
    async topUpPoints(userId, amount, reason, pin, key) {
      const r = await pointsCall('points_admin_adjust', { target: userId, amount, reason, pin, idem_key: key })
      return { balance: Number(r.balance), stock: r.stock == null ? null : Number(r.stock) }
    },
    async setAdminStock(userId, amount, reason, pin, key) {
      const r = await pointsCall('points_sa_stock', { target: userId, amount, reason, pin, idem_key: key })
      return { stock: Number(r.stock) }
    },
    async listChanges() {
      const res = await sb.from('member_changes').select('*').order('changed_at', { ascending: false }).order('id', { ascending: false }).limit(50)
      // Table missing: the database step hasn't been run yet.
      if (res.error?.code === 'PGRST205' || res.error?.code === '42P01') return null
      return (check(res) as ChangeRow[]).map(toChange)
    },
    async listNews() {
      // RLS returns posts only to approved members.
      const res = await sb.from('news_posts').select('*').order('pinned', { ascending: false }).order('created_at', { ascending: false }).limit(100)
      if (newsMissing(res.error)) return null
      return (check(res) as NewsRow[]).map(toNews)
    },
    async latestNewsAt() {
      const res = await sb.from('news_posts').select('created_at').order('created_at', { ascending: false }).limit(1)
      if (res.error) return null // not set up yet, or not allowed: no dot
      return (res.data as { created_at: string }[])[0]?.created_at ?? null
    },
    async saveNews(p) {
      // Only these three columns can be written; the database fills in who and when.
      const row = { title: p.title.trim(), body: p.body.trim(), pinned: p.pinned }
      const res = p.id ? await sb.from('news_posts').update(row).eq('id', p.id).select('id') : await sb.from('news_posts').insert(row).select('id')
      if (newsMissing(res.error)) throw new Error(MSG.newsNotSetUp)
      const rows = check(res) as unknown[]
      if (!rows.length) throw new Error('Not allowed.') // RLS: not an admin (or the post was deleted meanwhile)
    },
    async deleteNews(id) {
      const res = await sb.from('news_posts').delete().eq('id', id).select('id')
      if (newsMissing(res.error)) throw new Error(MSG.newsNotSetUp)
      if (!(check(res) as unknown[]).length) throw new Error('Not allowed.')
    },
    async listAllPromos() {
      return (check(await sb.from('promo_codes').select('*').order('created_at')) as PromoRow[]).map(toPromo)
    },
    async savePromo(p) {
      const row = { code: p.code.trim().toUpperCase(), description: p.description, discount_type: p.discountType, discount_value: p.discountValue, elements: p.elements, is_active: p.isActive }
      check(p.id ? await sb.from('promo_codes').update(row).eq('id', p.id) : await sb.from('promo_codes').insert(row))
    },
    async allRedemptions() {
      return (check(await sb.from('promo_redemptions').select('*')) as RedemptionRow[]).map(toRedemption)
    },
    async permissionsGrid() {
      const r = await permissionsCall('permissions_grid')
      if (!r) return null
      type Cell = { on: boolean; default: boolean; lock: string | null; why_not: string | null }
      type Row = { key: PermissionKey; group: PermissionGrid['rows'][number]['group']; label: string; cells: Record<string, Cell> }
      return {
        me: r.me as PermissionGrid['me'],
        rows: (r.rows as Row[]).map((row) => ({
          key: row.key, group: row.group, label: row.label,
          cells: Object.fromEntries(Object.entries(row.cells).map(([role, c]) => [role, { on: c.on, default: c.default ?? c.on, lock: c.lock, whyNot: c.why_not ?? c.lock }])) as PermissionGrid['rows'][number]['cells'],
        })),
      }
    },
    async savePermissions(changes, reason) {
      const r = await permissionsCall('permissions_save', { changes, reason })
      if (!r) throw new Error(STEP_014)
      return Number(r.changed ?? 0)
    },
    async resetPermissions(reason) {
      const r = await permissionsCall('permissions_reset', { reason })
      if (!r) throw new Error(STEP_014)
      return Number(r.changed ?? 0)
    },
    async listFeatures() {
      const r = await permissionsCall('features_list')
      if (!r) return null
      type Row = Omit<FeatureSwitch, 'changedAt' | 'changedBy'> & { changed_at: string | null; changed_by: string | null }
      return (r.features as Row[]).map((f) => ({ key: f.key, label: f.label, about: f.about, on: f.on, changedAt: f.changed_at, changedBy: f.changed_by, reason: f.reason }))
    },
    async setFeature(key, on, reason) {
      if (!await permissionsCall('feature_set', { feature_key: key, turn_on: on, reason })) throw new Error(STEP_017)
    },
  }
}

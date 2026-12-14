import { createClient } from '@supabase/supabase-js'
import { config } from '../config'
import type { Tier } from '../domain/tiers'
import type { Backend, Profile, Promo, Redemption, SiteSettings } from './types'

// Row shapes as stored in Postgres (snake_case) -> app shapes (camelCase).
type ProfileRow = { id: string; email: string; name: string; phone: string; tier: Tier; is_admin: boolean; consent_at: string; registered_at: string }
type PromoRow = { id: string; code: string; description: string; discount_type: Promo['discountType']; discount_value: number | string; min_tier: Tier; is_active: boolean }
type RedemptionRow = { id: string; user_id: string; promo_id: string; redeemed_at: string }

const toProfile = (r: ProfileRow): Profile => ({ id: r.id, email: r.email, name: r.name, phone: r.phone, tier: r.tier, isAdmin: r.is_admin, consentAt: r.consent_at, registeredAt: r.registered_at })
const toPromo = (r: PromoRow): Promo => ({ id: r.id, code: r.code, description: r.description, discountType: r.discount_type, discountValue: Number(r.discount_value), minTier: r.min_tier, isActive: r.is_active })
const toRedemption = (r: RedemptionRow): Redemption => ({ id: r.id, userId: r.user_id, promoId: r.promo_id, redeemedAt: r.redeemed_at })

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

export function makeSupabaseBackend(): Backend {
  const sb = createClient(config.supabaseUrl!, config.supabaseAnonKey!)

  async function profileFor(userId: string) {
    return toProfile(check(await sb.from('profiles').select('*').eq('id', userId).single()) as ProfileRow)
  }

  return {
    mode: 'supabase',
    async currentProfile() {
      const { data } = await sb.auth.getUser()
      return data.user ? profileFor(data.user.id) : null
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
        options: { data: { name: i.name.trim(), phone: i.phone.trim(), consent: i.consent } },
      })
      if (error) throw new Error(error.message)
      // With "Confirm email" enabled in Supabase Auth, there is no session until the link is clicked.
      if (!data.session || !data.user) return { profile: null, needsEmailConfirm: true }
      return { profile: await profileFor(data.user.id), needsEmailConfirm: false }
    },
    async login(email, password) {
      const { data, error } = await sb.auth.signInWithPassword({ email: email.trim(), password })
      if (error) throw new Error(error.message)
      return profileFor(data.user.id)
    },
    async logout() {
      await sb.auth.signOut()
    },
    async myPromos() {
      // RLS returns only active promos at or below the caller's tier (or all, for admins).
      return (check(await sb.from('promo_codes').select('*').order('min_tier')) as PromoRow[]).map(toPromo)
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
    async setTier(userId, tier) {
      check(await sb.rpc('set_member_tier', { target: userId, new_tier: tier }))
    },
    async setAdmin(userId, makeAdmin) {
      check(await sb.rpc('set_member_admin', { target: userId, make_admin: makeAdmin }))
    },
    async listAllPromos() {
      return (check(await sb.from('promo_codes').select('*').order('created_at')) as PromoRow[]).map(toPromo)
    },
    async savePromo(p) {
      const row = { code: p.code.trim().toUpperCase(), description: p.description, discount_type: p.discountType, discount_value: p.discountValue, min_tier: p.minTier, is_active: p.isActive }
      check(p.id ? await sb.from('promo_codes').update(row).eq('id', p.id) : await sb.from('promo_codes').insert(row))
    },
    async allRedemptions() {
      return (check(await sb.from('promo_redemptions').select('*')) as RedemptionRow[]).map(toRedemption)
    },
  }
}

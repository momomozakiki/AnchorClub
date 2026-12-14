// DEMO MODE: everything lives in this browser's localStorage. Not secure, not shared
// between devices — it exists so you can click through the whole site with zero setup.
// It mirrors the database rules in supabase/schema.sql using the same domain functions.
import { isEligible, type Tier } from '../domain/tiers'
import { config } from '../config'
import { EMAIL_NOT_CONFIRMED, type Backend, type Profile, type Promo, type Redemption, type SiteSettings } from './types'

interface Db {
  users: (Profile & { passwordHash: string })[]
  promos: Promo[]
  redemptions: Redemption[]
  sessionUserId: string | null
  settings?: SiteSettings // optional: older demo data in a browser may not have it
}

const KEY = 'anchorclub-demo-v1'
const id = () => crypto.randomUUID()
const now = () => new Date().toISOString()

async function hash(pw: string) {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('demo-salt:' + pw))
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

async function seed(): Promise<Db> {
  const mk = async (email: string, name: string, phone: string, tier: Tier, isAdmin: boolean, pw: string, emailConfirmed = true) => ({
    id: id(), email, name, phone, tier, isAdmin, consentAt: now(), registeredAt: now(), emailConfirmed, passwordHash: await hash(pw),
  })
  return {
    users: [
      await mk('admin@demo.test', 'Demo Admin', '+10000000000', 'gold', true, 'admin1234'),
      await mk('silver@demo.test', 'Sam Silver', '+10000000001', 'silver', false, 'member1234'),
      await mk('gold@demo.test', 'Gia Gold', '+10000000002', 'gold', false, 'member1234'),
      await mk('new@demo.test', 'Nia New', '+10000000003', 'basic', false, 'member1234', false),
    ],
    promos: [
      { id: id(), code: 'WELCOME10', description: 'Welcome gift for every member', discountType: 'percentage', discountValue: 10, minTier: 'basic', isActive: true },
      { id: id(), code: 'SILVER5', description: '$5 off any order over $30', discountType: 'fixed', discountValue: 5, minTier: 'silver', isActive: true },
      { id: id(), code: 'GOLD25', description: 'Gold-only: 25% off everything', discountType: 'percentage', discountValue: 25, minTier: 'gold', isActive: true },
    ],
    redemptions: [],
    sessionUserId: null,
  }
}

// Falls back to memory if the browser blocks localStorage (e.g. strict privacy mode).
let memory: string | null = null
const store = {
  get: () => { try { return localStorage.getItem(KEY) } catch { return memory } },
  set: (v: string) => { try { localStorage.setItem(KEY, v) } catch { memory = v } },
  clear: () => { try { localStorage.removeItem(KEY) } catch { memory = null } },
}

async function load(): Promise<Db> {
  const raw = store.get()
  if (raw) return JSON.parse(raw)
  const db = await seed()
  save(db)
  return db
}
const save = (db: Db) => store.set(JSON.stringify(db))
const strip = ({ passwordHash: _ph, ...p }: Db['users'][number]): Profile => p

async function me(db: Db) {
  const u = db.users.find((x) => x.id === db.sessionUserId)
  if (!u) throw new Error('Please log in.')
  return u
}
async function admin(db: Db) {
  const u = await me(db)
  if (!u.isAdmin) throw new Error('Admins only.')
  return u
}

export const demoBackend: Backend = {
  mode: 'demo',
  async currentProfile() {
    const db = await load()
    const u = db.users.find((x) => x.id === db.sessionUserId)
    return u ? strip(u) : null
  },
  async getSettings() {
    const db = await load()
    return db.settings ?? { whatsappNumber: config.whatsappNumber }
  },
  async saveSettings(s) {
    const db = await load()
    await admin(db)
    if (!/^[1-9][0-9]{7,14}$/.test(s.whatsappNumber)) throw new Error('That value is not valid.')
    db.settings = { ...s }
    save(db)
  },
  async register(i) {
    const db = await load()
    const email = i.email.trim().toLowerCase()
    if (!i.consent) throw new Error('Consent to the privacy notice is required')
    if (db.users.some((u) => u.email === email)) throw new Error('This email is already registered.')
    const u = { id: id(), email, name: i.name.trim(), phone: i.phone.trim(), tier: 'basic' as Tier, isAdmin: false, consentAt: now(), registeredAt: now(), emailConfirmed: true, passwordHash: await hash(i.password) }
    db.users.push(u)
    db.sessionUserId = u.id
    save(db)
    return { profile: strip(u), needsEmailConfirm: false }
  },
  async login(email, password) {
    const db = await load()
    const u = db.users.find((x) => x.email === email.trim().toLowerCase())
    if (!u || u.passwordHash !== (await hash(password))) throw new Error('Invalid email or password.')
    if (u.emailConfirmed === false) throw new Error(EMAIL_NOT_CONFIRMED)
    db.sessionUserId = u.id
    save(db)
    return strip(u)
  },
  async logout() {
    const db = await load()
    db.sessionUserId = null
    save(db)
  },
  async myPromos() {
    const db = await load()
    const u = await me(db)
    return db.promos.filter((p) => u.isAdmin || (p.isActive && isEligible(u.tier, p.minTier)))
  },
  async myRedemptions() {
    const db = await load()
    const u = await me(db)
    return db.redemptions.filter((r) => r.userId === u.id)
  },
  async redeem(promoId) {
    const db = await load()
    const u = await me(db)
    const p = db.promos.find((x) => x.id === promoId)
    if (!p || !p.isActive || !isEligible(u.tier, p.minTier)) throw new Error('This promo is not available for your tier.')
    if (db.redemptions.some((r) => r.userId === u.id && r.promoId === promoId)) throw new Error('You have already redeemed this promo.')
    db.redemptions.push({ id: id(), userId: u.id, promoId, redeemedAt: now() })
    save(db)
  },
  async listClients() {
    const db = await load()
    await admin(db)
    return db.users.map(strip)
  },
  async setTier(userId, tier) {
    const db = await load()
    await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (u) u.tier = tier
    save(db)
  },
  async setAdmin(userId, makeAdmin) {
    const db = await load()
    const me = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (!makeAdmin) {
      if (u.id === me.id) throw new Error('You cannot remove your own admin access')
      if (!db.users.some((x) => x.isAdmin && x.id !== u.id)) throw new Error('At least one admin is required')
    }
    u.isAdmin = makeAdmin
    save(db)
  },
  async confirmEmail(userId) {
    const db = await load()
    await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    u.emailConfirmed = true
    save(db)
  },
  async listAllPromos() {
    const db = await load()
    await admin(db)
    return db.promos
  },
  async savePromo(p) {
    const db = await load()
    await admin(db)
    const code = p.code.trim().toUpperCase()
    if (!/^[A-Z0-9_-]{3,30}$/.test(code)) throw new Error('Code: 3–30 letters, digits, - or _.')
    if (!(p.discountValue > 0) || (p.discountType === 'percentage' && p.discountValue > 100)) throw new Error('Invalid discount value.')
    if (db.promos.some((x) => x.code === code && x.id !== p.id)) throw new Error('That code already exists.')
    if (p.id) db.promos = db.promos.map((x) => (x.id === p.id ? { ...x, ...p, code, id: x.id } : x))
    else db.promos.push({ ...p, code, id: id() })
    save(db)
  },
  async allRedemptions() {
    const db = await load()
    await admin(db)
    return db.redemptions
  },
}

export function resetDemoData() {
  store.clear()
}

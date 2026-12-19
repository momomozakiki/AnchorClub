// DEMO MODE: everything lives in this browser's localStorage. Not secure, not shared
// between devices — it exists so you can click through the whole site with zero setup.
// It mirrors the database rules in supabase/schema.sql using the same domain functions.
import { DEFAULT_POINTS, MEMBERSHIP_TYPES, parsePoints, STARTING_TYPE, type MembershipType } from '../domain/membership'
import { isEligible, type Tier } from '../domain/tiers'
import { config } from '../config'
import { makeTempPassword } from '../domain/tempPassword'
import { sortNews, validateNews } from '../domain/news'
import { stockError, topUpError } from '../domain/topups'
import { loginRefusal, MSG, type Backend, type MemberChange, type MembershipPoints, type MemberStatus, type NewsPost, type PointAccount, type Profile, type Promo, type Redemption, type SiteSettings } from './types'

// Mirrors _pt_credit_type in 013: a member's type adds its points to their balance, once. The Super Admin creates
// them; an admin gives them from their top-up stock and is refused when it is too small.
function creditType(db: Db, by: Db['users'][number], u: Db['users'][number]) {
  if (statusOf(u) !== 'approved') return
  const worth = ({ ...DEFAULT_POINTS, ...db.points })[u.membershipType ?? STARTING_TYPE]
  const credited = db.typeCredited ??= {}
  const due = Math.max(0, worth - (credited[u.id] ?? 0))
  if (!due) return
  const stock = db.pointStock ??= {}
  if (!by.isSuperAdmin) {
    if ((stock[by.id] ?? 0) < due) throw new Error(`${membershipName(u)} membership adds ${due} points to this member's balance, from your top-up stock. You hold ${stock[by.id] ?? 0} points. Ask the Super Admin for more, or ask the Super Admin to make this change.`)
    stock[by.id] -= due
  }
  const bal = db.pointBalances ??= {}
  bal[u.id] = (bal[u.id] ?? 0) + due
  credited[u.id] = (credited[u.id] ?? 0) + due
}
const membershipName = (u: Db['users'][number]) => { const t = u.membershipType ?? STARTING_TYPE; return t[0].toUpperCase() + t.slice(1) }

interface Db {
  users: (Profile & { passwordHash: string })[]
  promos: Promo[]
  redemptions: Redemption[]
  sessionUserId: string | null
  settings?: SiteSettings // optional: older demo data in a browser may not have it
  changes?: MemberChange[] // optional for the same reason
  /** The last Earth Card ID No. given out. Only goes up, so a number is never given twice. */
  lastMemberNo?: number
  points?: MembershipPoints
  /** Transferable points by member id (the QR transfers balance). Optional: older demo data may not have it. */
  pointBalances?: Record<string, number>
  /** Admins' top-up stock by member id (database step 013). */
  pointStock?: Record<string, number>
  /** The most membership-type points ever added to each member's balance (database step 013, section 8). */
  typeCredited?: Record<string, number>
  /** Points each admin topped up to each member and hasn't taken back: given[adminId][memberId]. */
  topupGiven?: Record<string, Record<string, number>>
  news?: NewsPost[] // optional: older demo data in a browser may not have it
}

const KEY = 'anchorclub-demo-v1'
const id = () => crypto.randomUUID()
const now = () => new Date().toISOString()

async function hash(pw: string) {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('demo-salt:' + pw))
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

async function seed(): Promise<Db> {
  let no = 0
  const mk = async (email: string, name: string, phone: string, tier: Tier, isAdmin: boolean, pw: string, status: MemberStatus = 'approved', membershipType: MembershipType = STARTING_TYPE, nationality: string | null = null) => ({
    id: id(), email, name, phone, tier, isAdmin, isSuperAdmin: false, consentAt: now(), registeredAt: now(), status, mustChangePassword: false, memberNo: ++no, membershipType, nationality, passwordHash: await hash(pw),
  })
  const users = [
    await mk('admin@demo.test', 'Demo Admin', '+65 0000 0000', 'gold', true, 'admin1234', 'approved', STARTING_TYPE, 'SG'),
    await mk('silver@demo.test', 'Sam Silver', '+60 10 000 0001', 'silver', false, 'member1234', 'approved', 'wind', 'MY'),
    await mk('gold@demo.test', 'Gia Gold', '+62 800 0000 0002', 'gold', false, 'member1234', 'approved', 'water', 'ID'),
    await mk('new@demo.test', 'Nia New', '+84 90 000 0003', 'basic', false, 'member1234', 'pending', STARTING_TYPE, 'VN'),
    await mk('helper@demo.test', 'Hana Helper', '+60 12 000 0004', 'basic', true, 'admin1234', 'approved', STARTING_TYPE, 'MY'),
  ]
  // The demo admin is the Super Admin; Hana is an admin with some top-up stock.
  users[0].isSuperAdmin = true
  return {
    users,
    // Demo points balances, so the Clients table has some numbers to show.
    pointBalances: { [users[1].id]: 2_500, [users[2].id]: 12_000 },
    pointStock: { [users[4].id]: 20_000 },
    promos: [
      { id: id(), code: 'WELCOME10', description: 'Welcome gift for every member', discountType: 'percentage', discountValue: 10, minTier: 'basic', isActive: true },
      { id: id(), code: 'SILVER5', description: '$5 off any order over $30', discountType: 'fixed', discountValue: 5, minTier: 'silver', isActive: true },
      { id: id(), code: 'GOLD25', description: 'Gold-only: 25% off everything', discountType: 'percentage', discountValue: 25, minTier: 'gold', isActive: true },
    ],
    redemptions: [],
    sessionUserId: null,
    lastMemberNo: no,
    points: { ...DEFAULT_POINTS },
    news: demoNews(),
  }
}

function demoNews(): NewsPost[] {
  const day = (n: number) => new Date(Date.now() - n * 86400000).toISOString()
  return [
    { id: id(), title: 'Year-end gathering', body: 'All members are welcome. Bring your Earth Card for the lucky draw.\nMore details: https://example.com/gathering', pinned: true, createdAt: day(1), createdByName: 'Demo Admin', updatedAt: null, updatedByName: null },
    { id: id(), title: 'Office closed on 1 January', body: 'We open again on 2 January. Happy new year!', pinned: false, createdAt: day(3), createdByName: 'Demo Admin', updatedAt: null, updatedByName: null },
  ]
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
  if (raw) {
    const db = JSON.parse(raw) as Db
    // Older demo data has no Earth Card ID numbers: number those members in the order they joined,
    // like database step 008 does.
    if (db.users.some((u) => !u.memberNo)) {
      let last = Math.max(db.lastMemberNo ?? 0, ...db.users.map((u) => u.memberNo ?? 0))
      for (const u of [...db.users].sort((a, b) => a.registeredAt.localeCompare(b.registeredAt))) if (!u.memberNo) u.memberNo = ++last
      db.lastMemberNo = last
      save(db)
    }
    return db
  }
  const db = await seed()
  save(db)
  return db
}
const save = (db: Db) => store.set(JSON.stringify(db))
// Older demo data has no status: those members count as approved, like existing members in the database.
const statusOf = (u: Db['users'][number]): MemberStatus => u.status ?? 'approved'
const strip = ({ passwordHash: _ph, ...p }: Db['users'][number]): Profile => ({ ...p, isSuperAdmin: p.isSuperAdmin ?? false, status: statusOf(p as Db['users'][number]), mustChangePassword: p.mustChangePassword ?? false, memberNo: p.memberNo ?? null, membershipType: p.membershipType ?? STARTING_TYPE, nationality: p.nationality ?? null })

async function me(db: Db) {
  const u = db.users.find((x) => x.id === db.sessionUserId)
  if (!u || statusOf(u) !== 'approved') throw new Error('Please log in.')
  return u
}
async function admin(db: Db) {
  const u = await me(db)
  if (!u.isAdmin) throw new Error('Admins only.')
  return u
}

// Mirrors the database trigger that fills public.member_changes.
function log(db: Db, by: Db['users'][number] | null, member: Db['users'][number], field: MemberChange['field'], oldValue: string | null, newValue: string) {
  const entry: MemberChange = { id: (db.changes?.[0]?.id ?? 0) + 1, changedAt: now(), changedBy: by?.id ?? null, changedByEmail: by?.email ?? null, memberId: member.id, memberEmail: member.email, field, oldValue, newValue }
  db.changes = [entry, ...(db.changes ?? [])].slice(0, 50)
}

export const demoBackend: Backend = {
  mode: 'demo',
  async currentProfile() {
    const db = await load()
    const u = db.users.find((x) => x.id === db.sessionUserId)
    if (u && statusOf(u) !== 'approved') { db.sessionUserId = null; save(db); return null }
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
    if (db.users.some((u) => u.email === email)) throw new Error(MSG.alreadyRegistered)
    // The next Earth Card ID No.: never one that was given before, even to a deleted member.
    const memberNo = Math.max(db.lastMemberNo ?? 0, ...db.users.map((x) => x.memberNo ?? 0)) + 1
    db.lastMemberNo = memberNo
    const u = { id: id(), email, name: i.name.trim(), phone: i.phone.trim(), tier: 'basic' as Tier, isAdmin: false, isSuperAdmin: false, consentAt: now(), registeredAt: now(), status: 'pending' as MemberStatus, mustChangePassword: false, memberNo, membershipType: STARTING_TYPE, nationality: /^[A-Z]{2}$/.test(i.nationality) ? i.nationality : null, passwordHash: await hash(i.password) }
    db.users.push(u)
    log(db, null, u, 'joined', null, 'pending')
    save(db)
    return { profile: null } // waits for an admin, like the real site
  },
  async login(email, password) {
    const db = await load()
    const u = db.users.find((x) => x.email === email.trim().toLowerCase())
    if (!u || u.passwordHash !== (await hash(password))) throw new Error(MSG.wrongLogin)
    if (statusOf(u) !== 'approved') throw new Error(loginRefusal(statusOf(u)))
    db.sessionUserId = u.id
    save(db)
    return strip(u)
  },
  async logout() {
    const db = await load()
    db.sessionUserId = null
    save(db)
  },
  async changePassword(currentPassword, newPassword) {
    const db = await load()
    const u = await me(db)
    if (u.passwordHash !== (await hash(currentPassword))) throw new Error(MSG.wrongCurrentPassword)
    if (currentPassword === newPassword) throw new Error(MSG.samePassword)
    u.passwordHash = await hash(newPassword)
    // Mirrors finish_password_change() in supabase/migrations/006_password_reset.sql.
    if (u.mustChangePassword) { u.mustChangePassword = false; log(db, u, u, 'password', null, 'changed') }
    save(db)
  },
  async getMembershipPoints() {
    const db = await load()
    await me(db)
    return { ...DEFAULT_POINTS, ...db.points }
  },
  async saveMembershipPoints(points) {
    const db = await load()
    const by = await admin(db)
    if (!by.isSuperAdmin) throw new Error('Only the Super Admin can change membership points')
    // Mirrors the check on public.membership_types.points.
    for (const t of MEMBERSHIP_TYPES) if (parsePoints(String(points[t])) !== points[t]) throw new Error('That value is not valid.')
    db.points = { ...points }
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
    const by = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (u && u.tier !== tier) { log(db, by, u, 'tier', u.tier, tier); u.tier = tier }
    save(db)
  },
  async setMembershipType(userId, type) {
    const db = await load()
    const by = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (u.id === by.id) throw new Error('Another admin must change your own membership type')
    const old = u.membershipType ?? STARTING_TYPE
    if (old !== type) { log(db, by, u, 'type', old, type); u.membershipType = type }
    creditType(db, by, u) // throws before saving when the admin's stock is too small
    save(db)
  },
  async setNationality(userId, nationality) {
    const db = await load()
    const by = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    const next = nationality ? nationality.trim().toUpperCase() : null
    if (next !== null && !/^[A-Z]{2}$/.test(next)) throw new Error('Nationality must be a two-letter country code')
    const old = u.nationality ?? null
    if (old !== next) { log(db, by, u, 'nationality', old, next ?? ''); u.nationality = next }
    save(db)
  },
  async setAdmin(userId, makeAdmin) {
    const db = await load()
    const me = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (makeAdmin && statusOf(u) !== 'approved') throw new Error('Approve this member before making them an admin')
    if (!makeAdmin) {
      if (u.id === me.id) throw new Error('You cannot remove your own admin access')
      if (u.isSuperAdmin) throw new Error("The Super Admin's admin access can only be changed in Supabase")
      if ((db.pointStock?.[u.id] ?? 0) > 0) throw new Error('This admin still holds top-up stock. The Super Admin must take it back first.')
      if (!db.users.some((x) => x.isAdmin && statusOf(x) === 'approved' && x.id !== u.id)) throw new Error('At least one admin is required')
    }
    if (u.isAdmin !== makeAdmin) log(db, me, u, 'admin', String(u.isAdmin), String(makeAdmin))
    u.isAdmin = makeAdmin
    save(db)
  },
  async setStatus(userId, status) {
    const db = await load()
    const by = await admin(db)
    if (userId === by.id) throw new Error('You cannot change your own status')
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (u.isSuperAdmin) throw new Error("The Super Admin's status can only be changed in Supabase")
    if (statusOf(u) !== status) log(db, by, u, 'status', statusOf(u), status)
    u.status = status
    if (status === 'approved') creditType(db, by, u) // throws before saving when the admin's stock is too small
    save(db)
  },
  async resetPassword(userId) {
    // Mirrors supabase/functions/admin-reset-password/index.ts.
    const db = await load()
    const by = await admin(db)
    if (userId === by.id) throw new Error('To change your own password, use Change password on your Profile page.')
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found.')
    if (u.isAdmin) throw new Error("Admins' passwords can't be reset here. The main admin can reset one in Supabase.")
    if (statusOf(u) !== 'approved') throw new Error('Approve this member before resetting their password.')
    const password = makeTempPassword()
    u.passwordHash = await hash(password)
    u.mustChangePassword = true
    log(db, by, u, 'password', null, 'reset')
    save(db)
    return { password, loggedOut: true } // the demo keeps no other logins
  },
  async myPointsBalance() {
    const db = await load()
    const u = await me(db)
    return db.pointBalances?.[u.id] ?? 0
  },
  async listPointAccounts() {
    const db = await load()
    await admin(db)
    const out: Record<string, PointAccount> = {}
    for (const u of db.users) out[u.id] = { balance: db.pointBalances?.[u.id] ?? 0, frozen: false, stock: db.pointStock?.[u.id] ?? 0 }
    return out
  },
  // Mirrors points_admin_adjust in 013. The demo has no points PINs: any 6 digits are accepted.
  async topUpPoints(userId, amount, reason, pin) {
    const db = await load()
    const by = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found.')
    const bal = db.pointBalances ??= {}
    const stock = db.pointStock ??= {}
    const given = (db.topupGiven ??= {})[by.id] ??= {}
    const err = topUpError({ superAdmin: !!by.isSuperAdmin, myStock: stock[by.id] ?? 0, given: given[u.id] ?? 0, balance: bal[u.id] ?? 0, self: u.id === by.id, amount, reason, pin })
    if (err) throw new Error(err)
    bal[u.id] = (bal[u.id] ?? 0) + amount
    if (!by.isSuperAdmin) {
      stock[by.id] = (stock[by.id] ?? 0) - amount
      given[u.id] = (given[u.id] ?? 0) + amount
    }
    save(db)
    return { balance: bal[u.id], stock: by.isSuperAdmin ? null : stock[by.id] }
  },
  async setAdminStock(userId, amount, reason, pin) {
    const db = await load()
    const by = await admin(db)
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found.')
    const stock = db.pointStock ??= {}
    const err = stockError({ superAdmin: !!by.isSuperAdmin, self: u.id === by.id, targetIsAdmin: u.isAdmin && !u.isSuperAdmin && statusOf(u) === 'approved', targetStock: stock[u.id] ?? 0, amount, reason, pin })
    if (err) throw new Error(err)
    stock[u.id] = (stock[u.id] ?? 0) + amount
    save(db)
    return { stock: stock[u.id] }
  },
  async listChanges() {
    const db = await load()
    await admin(db)
    return db.changes ?? []
  },
  // Mirrors supabase/migrations/010_news.sql: approved members read, admins post, edit and delete.
  async listNews() {
    const db = await load()
    await me(db)
    if (!db.news) { db.news = demoNews(); save(db) }
    return sortNews(db.news)
  },
  async latestNewsAt() {
    const db = await load()
    const u = db.users.find((x) => x.id === db.sessionUserId)
    if (!u || statusOf(u) !== 'approved') return null
    if (!db.news) { db.news = demoNews(); save(db) }
    return db.news.map((n) => n.createdAt).sort().at(-1) ?? null
  },
  async saveNews(p) {
    const db = await load()
    const by = await admin(db)
    const errs = validateNews(p)
    const first = Object.values(errs)[0]
    if (first) throw new Error(first)
    const title = p.title.trim(), body = p.body.trim()
    const news = db.news ?? demoNews()
    if (p.id) {
      const old = news.find((n) => n.id === p.id)
      if (!old) throw new Error('Not allowed.')
      const edited = old.title !== title || old.body !== body
      db.news = news.map((n) => n.id === p.id ? { ...n, title, body, pinned: p.pinned, ...(edited ? { updatedAt: now(), updatedByName: by.name } : {}) } : n)
    } else {
      db.news = [...news, { id: id(), title, body, pinned: p.pinned, createdAt: now(), createdByName: by.name, updatedAt: null, updatedByName: null }]
    }
    save(db)
  },
  async deleteNews(newsId) {
    const db = await load()
    await admin(db)
    const news = db.news ?? demoNews()
    if (!news.some((n) => n.id === newsId)) throw new Error('Not allowed.')
    db.news = news.filter((n) => n.id !== newsId)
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

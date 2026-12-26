// DEMO MODE: everything lives in this browser's localStorage. Not secure, not shared
// between devices — it exists so you can click through the whole site with zero setup.
// It mirrors the database rules in supabase/schema.sql using the same domain functions.
import { MEMBERSHIP_TYPES, STARTING_TYPE, type MembershipType } from '../domain/membership'
import { FEATURES, featureOf } from '../domain/features'
import { cannotEdit, columnsFor, defaultGrant, lockOf, PERMISSIONS, PERMISSION_KEYS, ROLES, roleOf, type PermissionChange, type PermissionGrid, type PermissionKey, type Role } from '../domain/permissions'
import { isForMember, sortElements } from '../domain/tiers'
import { config } from '../config'
import { makeTempPassword } from '../domain/tempPassword'
import { sortNews, validateNews } from '../domain/news'
import { stockError, topUpError } from '../domain/topups'
import { demoCompanies, demoCompanyList, type DemoCompany } from './demoCompanies'
import { demoIntroductions, type DemoBusiness } from './demoIntroductions'
import { demoChat } from './demoChat'
import { CLOSE_DAYS, inTheWay, type Closed } from '../domain/closeAccount'
import { draftProblem, type AppVersion } from '../domain/phoneApp'
import { demoRewards, demoRewardsData, type DemoRewards } from './demoRewards'
import { loginRefusal, MSG, type Backend, type MemberChange, type MemberStatus, type NewsPost, type PointAccount, type Profile, type Promo, type Redemption, type SiteSettings } from './types'

interface Db {
  users: (Profile & { passwordHash: string })[]
  promos: Promo[]
  redemptions: Redemption[]
  sessionUserId: string | null
  settings?: SiteSettings // optional: older demo data in a browser may not have it
  changes?: MemberChange[] // optional for the same reason
  /** The last Earth Card ID No. given out. Only goes up, so a number is never given twice. */
  lastMemberNo?: number
  /** Transferable points by member id (the QR transfers balance). Optional: older demo data may not have it. */
  pointBalances?: Record<string, number>
  /** Admins' top-up stock by member id (database step 013). */
  pointStock?: Record<string, number>
  /** Points each admin topped up to each member and hasn't taken back: given[adminId][memberId]. */
  topupGiven?: Record<string, Record<string, number>>
  news?: NewsPost[] // optional: older demo data in a browser may not have it
  /** The Permissions page grid: `${role}|${key}` -> on/off (database step 014). Missing cells use the defaults. */
  rolePerms?: Record<string, boolean>
  /** Feature switches that somebody changed (database step 017). A missing one is on. */
  features?: Record<string, { on: boolean; at: string; by: string; reason: string }>
  /** Member companies (database step 018). Optional: older demo data may not have it. */
  companies?: DemoCompany[]
  /** Rewards, partner offers and the reasons for giving points (database step 019). Optional for the same reason. */
  rewardsDesk?: DemoRewards
  /** Introductions and deal records (database step 020). Optional for the same reason. */
  business?: DemoBusiness
  /** The phone app's newest version (database step 026). Optional for the same reason. */
  phoneApps?: { site: string | null; versions: AppVersion[] }
  /** Who asked for their account to be deleted (database step 032). Optional for the same reason. */
  closings?: { asked: { id: string; at: string; note: string | null }[]; closed: Closed[] }
}

// v3: the element is the membership tier and promo codes list their elements (database step 015).
// Older demo data starts afresh.
const KEY = 'anchorclub-demo-v3'
const id = () => crypto.randomUUID()
const now = () => new Date().toISOString()

async function hash(pw: string) {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('demo-salt:' + pw))
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

async function seed(): Promise<Db> {
  let no = -1 // the Developer is Earth Card ID No. 00000000
  const mk = async (email: string, name: string, phone: string, isAdmin: boolean, pw: string, status: MemberStatus = 'approved', membershipType: MembershipType = STARTING_TYPE, nationality: string | null = null) => ({
    id: id(), email, name, phone, isAdmin, isSuperAdmin: false, isDeveloper: false, permissions: [] as PermissionKey[], consentAt: now(), registeredAt: now(), status, mustChangePassword: false, memberNo: ++no, membershipType, nationality, passwordHash: await hash(pw),
  })
  const users = [
    await mk('admin@demo.test', 'Demo Admin', '+65 0000 0000', true, 'admin1234', 'approved', STARTING_TYPE, 'SG'),
    await mk('super@demo.test', 'Gail Super', '+65 0000 0001', true, 'admin1234', 'approved', STARTING_TYPE, 'SG'),
    await mk('wood@demo.test', 'Sam Wood', '+60 10 000 0001', false, 'member1234', 'approved', 'wood', 'MY'),
    await mk('water@demo.test', 'Gia Water', '+62 800 0000 0002', false, 'member1234', 'approved', 'water', 'ID'),
    await mk('new@demo.test', 'Nia New', '+84 90 000 0003', false, 'member1234', 'pending', STARTING_TYPE, 'VN'),
    await mk('helper@demo.test', 'Hana Helper', '+60 12 000 0004', true, 'admin1234', 'approved', STARTING_TYPE, 'MY'),
  ]
  const companies = demoCompanyList({ wood: users[2].id, water: users[3].id })
  // The demo admin is the Developer (and a Super Admin), Gail is a second Super Admin,
  // and Hana is an admin with some top-up stock.
  users[0].isSuperAdmin = true
  users[0].isDeveloper = true
  users[1].isSuperAdmin = true
  return {
    users,
    // Demo points balances, so the Clients table has some numbers to show.
    pointBalances: { [users[2].id]: 2_500, [users[3].id]: 12_000 },
    pointStock: { [users[5].id]: 20_000 },
    promos: [
      { id: id(), code: 'WELCOME10', description: 'Welcome gift for every member', discountType: 'percentage', discountValue: 10, elements: [...MEMBERSHIP_TYPES], isActive: true },
      { id: id(), code: 'WOOD5', description: '$5 off any order over $30', discountType: 'fixed', discountValue: 5, elements: ['wood'], isActive: true },
      { id: id(), code: 'WATERFIRE25', description: '25% off everything', discountType: 'percentage', discountValue: 25, elements: ['water', 'fire'], isActive: true },
    ],
    redemptions: [],
    sessionUserId: null,
    lastMemberNo: no,
    news: demoNews(),
    companies,
    rewardsDesk: demoRewardsData(companies[0]),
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
const strip = ({ passwordHash: _ph, ...p }: Db['users'][number]): Profile => ({ ...p, isSuperAdmin: p.isSuperAdmin ?? false, isDeveloper: p.isDeveloper ?? false, permissions: [], status: statusOf(p as Db['users'][number]), mustChangePassword: p.mustChangePassword ?? false, memberNo: p.memberNo ?? null, membershipType: p.membershipType ?? STARTING_TYPE, nationality: p.nationality ?? null })

async function me(db: Db) {
  const u = db.users.find((x) => x.id === db.sessionUserId)
  if (!u || statusOf(u) !== 'approved') throw new Error('Please log in.')
  return u
}
const roleOfUser = (u: Db['users'][number]): Role | null => roleOf({ status: statusOf(u), isAdmin: u.isAdmin, isSuperAdmin: !!u.isSuperAdmin, isDeveloper: !!u.isDeveloper })
// Mirrors has_perm() in 017: the feature's switch first, then locked cells, then the grid, then the defaults.
function holds(db: Db, u: Db['users'][number], key: PermissionKey): boolean {
  const role = roleOfUser(u)
  if (!role || u.mustChangePassword) return false // a temporary password opens nothing (021)
  const feature = featureOf(key)
  if (feature && db.features?.[feature]?.on === false) return false
  const lock = lockOf(role, key)
  if (lock !== null) return lock
  return db.rolePerms?.[`${role}|${key}`] ?? defaultGrant(role, key)
}
const withPerms = (db: Db, u: Db['users'][number]): Profile => ({ ...strip(u), permissions: PERMISSION_KEYS.filter((k) => holds(db, u, k)) })
const readsNews = (db: Db, u: Db['users'][number]) => (['news.read', 'news.post', 'news.edit'] as const).some((k) => holds(db, u, k))
async function need(db: Db, key: PermissionKey) {
  const u = await me(db)
  if (!holds(db, u, key)) throw new Error("You don't have permission to do this.")
  return u
}

// Mirrors the database trigger that fills public.member_changes.
function log(db: Db, by: Db['users'][number] | null, member: Db['users'][number], field: MemberChange['field'], oldValue: string | null, newValue: string) {
  const entry: MemberChange = { id: (db.changes?.[0]?.id ?? 0) + 1, changedAt: now(), changedBy: by?.id ?? null, changedByEmail: by?.email ?? null, memberId: member.id, memberEmail: member.email, field, oldValue, newValue }
  db.changes = [entry, ...(db.changes ?? [])].slice(0, 50)
}

/** What the parts of the demo in their own files need. */
const desk = {
  load, save, need, me,
  holds: (db: Db, u: { id: string }, key: PermissionKey) => holds(db, db.users.find((x) => x.id === u.id)!, key),
  owner: (db: Db, id: string) => { const u = db.users.find((x) => x.id === id); return u ? { ...strip(u), approved: statusOf(u) === 'approved' } : null },
}

const closeFrom = (at: string) => new Date(Date.parse(at) + CLOSE_DAYS * 86_400_000).toISOString()
const closingRows = (db: Db) => (db.closings?.asked ?? []).flatMap((c) => {
  const u = db.users.find((x) => x.id === c.id), from = closeFrom(c.at)
  return u ? [{ id: u.id, name: u.name, card: u.memberNo ?? 0, phone: u.phone, note: c.note, asked: c.at, from, ready: from <= now(), points: db.pointBalances?.[u.id] ?? 0, staff: u.isAdmin, code: false }] : []
})

const noTwoStep = async (): Promise<never> => { throw new Error('There is no two-step login in demo mode.') }

// PURE: a call in the middle of this list would otherwise keep the whole demo in the live build (check.yml looks for it).
export const demoBackend: Backend = /* @__PURE__ */ ((): Backend => ({
  ...demoCompanies<Db>(desk),
  ...demoChat(),
  // Mirrors app_newest and the rest of step 026.
  async phoneApp(platform) { return (await load()).phoneApps?.versions.find((v) => v.platform === platform) ?? null },
  async phoneApps() { const db = await load(); await need(db, 'features.manage'); return db.phoneApps ?? { site: null, versions: [] } },
  async savePhoneApp(platform, v) {
    const db = await load(), by = await need(db, 'features.manage'), all = (db.phoneApps ??= { site: null, versions: [] })
    const wrong = v && draftProblem(v, all.versions.find((x) => x.platform === platform))
    if (wrong) throw new Error(wrong)
    all.versions = all.versions.filter((x) => x.platform !== platform)
    if (v) all.versions.push({ platform, version: v.version.trim(), build: Number(v.build), link: v.link.trim(), notes: v.notes.trim() || null, print: v.print.trim().toLowerCase() || null, oldest: Number(v.oldest), at: now(), by_email: by.email })
    save(db)
  },
  async saveSiteAddress(site) { const db = await load(); await need(db, 'features.manage'); (db.phoneApps ??= { site: null, versions: [] }).site = site.trim() || null; save(db) },
  // Mirrors step 032.
  async myClosing() {
    const db = await load(), u = await me(db), c = db.closings?.asked.find((x) => x.id === u.id)
    return { on: db.features?.close_account?.on !== false, asked: c?.at ?? null, from: c ? closeFrom(c.at) : null, points: db.pointBalances?.[u.id] ?? 0, staff: u.isAdmin }
  },
  async askClosing(note) {
    const db = await load(), u = await me(db), c = (db.closings ??= { asked: [], closed: [] })
    if (u.isAdmin) throw new Error("You are on the club's staff. Ask a Super Admin to take your role away first.")
    if (!c.asked.some((x) => x.id === u.id)) c.asked.push({ id: u.id, at: now(), note: note.trim() || null })
    save(db)
  },
  async stopClosing() { const db = await load(), u = await me(db); if (db.closings) db.closings.asked = db.closings.asked.filter((x) => x.id !== u.id); save(db) },
  async closings() { const db = await load(); await need(db, 'members.delete'); return { asked: closingRows(db), closed: db.closings?.closed ?? [] } },
  async closeAccount(target, card) {
    const db = await load(), by = await need(db, 'members.delete'), c = closingRows(db).find((x) => x.id === target)
    if (!c) throw new Error("This member didn't ask, or took it back.")
    if (card !== c.card) throw new Error("This isn't the Earth Card ID No. of this member.")
    const why = inTheWay(c, (d) => d.slice(0, 10))
    if (why) throw new Error(why)
    db.users = db.users.filter((u) => u.id !== target)
    db.closings = { asked: db.closings!.asked.filter((x) => x.id !== target), closed: [{ card: c.card, at: now(), by: by.email }, ...db.closings!.closed] }
    save(db)
  },
  ...demoRewards<Db>({ ...desk, async passwordFits(db, id, password) { return db.users.find((x) => x.id === id)?.passwordHash === await hash(password) } }),
  ...demoIntroductions<Db>({ ...desk, byCard(db, no) { const u = db.users.find((x) => x.memberNo === no); return u ? desk.owner(db, u.id) : null } }),
  // Demo logins have no second step: the site finds none and shows nothing of it.
  startTwoStep: noTwoStep, verifyTwoStep: noTwoStep, newRecoveryCodes: noTwoStep, recoverTwoStep: noTwoStep, removePhone: noTwoStep, helpTwoStep: noTwoStep, requireTwoStep: noTwoStep,
  async twoStepStaff() { return null },
  mode: 'demo',
  async currentProfile() {
    const db = await load()
    const u = db.users.find((x) => x.id === db.sessionUserId)
    if (u && statusOf(u) !== 'approved') { db.sessionUserId = null; save(db); return null }
    return u ? withPerms(db, u) : null
  },
  async getSettings() {
    const db = await load()
    return db.settings ?? { whatsappNumber: config.whatsappNumber }
  },
  async saveSettings(s) {
    const db = await load()
    await need(db, 'settings.whatsapp')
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
    const u = { id: id(), email, name: i.name.trim(), phone: i.phone.trim(), isAdmin: false, isSuperAdmin: false, isDeveloper: false, permissions: [] as PermissionKey[], consentAt: now(), registeredAt: now(), status: 'pending' as MemberStatus, mustChangePassword: false, memberNo, membershipType: STARTING_TYPE, nationality: /^[A-Z]{2}$/.test(i.nationality) ? i.nationality : null, passwordHash: await hash(i.password) }
    db.users.push(u)
    log(db, null, u, 'joined', null, 'pending')
    save(db)
    return { profile: null } // waits for an admin, like the real site
  },
  async resendConfirmation() { /* the demo sends no emails */ },
  async login(email, password) {
    const db = await load()
    const u = db.users.find((x) => x.email === email.trim().toLowerCase())
    if (!u || u.passwordHash !== (await hash(password))) throw new Error(MSG.wrongLogin)
    if (statusOf(u) !== 'approved') throw new Error(loginRefusal(statusOf(u)))
    db.sessionUserId = u.id
    save(db)
    return withPerms(db, u)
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
  async myPromos() {
    const db = await load()
    const u = await me(db)
    return db.promos.filter((p) => holds(db, u, 'promos.manage') || (holds(db, u, 'offers.use') && isForMember(p, u)))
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
    // Mirrors the "redeem eligible promo" rule in 015: Use promo codes, and the code is for the member's element.
    if (!p || !holds(db, u, 'offers.use') || !isForMember(p, u)) throw new Error('This promo is not available for your element.')
    if (db.redemptions.some((r) => r.userId === u.id && r.promoId === promoId)) throw new Error('You have already redeemed this promo.')
    db.redemptions.push({ id: id(), userId: u.id, promoId, redeemedAt: now() })
    save(db)
  },
  async listClients() {
    const db = await load()
    await need(db, 'clients.view')
    return db.users.map(strip)
  },
  async setMembershipType(userId, type) {
    const db = await load()
    const by = await need(db, 'members.set_type')
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (u.isSuperAdmin) throw new Error("A Super Admin has all elements, so their membership type isn't set")
    if (u.id === by.id) throw new Error('Another admin must change your own membership type')
    const old = u.membershipType ?? STARTING_TYPE
    if (old !== type) { log(db, by, u, 'type', old, type); u.membershipType = type } // adds no points (015)
    save(db)
  },
  async setNationality(userId, nationality) {
    const db = await load()
    const by = await need(db, 'members.edit_details')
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
    const me = await need(db, 'members.admin')
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (makeAdmin && statusOf(u) !== 'approved') throw new Error('Approve this member before making them an admin')
    if (!makeAdmin) {
      if (u.id === me.id) throw new Error('You cannot remove your own admin access')
      if (u.isSuperAdmin) throw new Error("A Super Admin's admin access can only be changed in Supabase")
      if ((db.pointStock?.[u.id] ?? 0) > 0) throw new Error('This admin still holds top-up stock. The Super Admin must take it back first.')
      if (!db.users.some((x) => x.isAdmin && statusOf(x) === 'approved' && x.id !== u.id)) throw new Error('At least one admin is required')
    }
    if (u.isAdmin !== makeAdmin) log(db, me, u, 'admin', String(u.isAdmin), String(makeAdmin))
    u.isAdmin = makeAdmin
    save(db)
  },
  async setStatus(userId, status) {
    const db = await load()
    const by = await need(db, 'members.approve')
    if (userId === by.id) throw new Error('You cannot change your own status')
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found')
    if (u.isSuperAdmin) throw new Error("A Super Admin's status can only be changed in Supabase")
    if (statusOf(u) !== status) log(db, by, u, 'status', statusOf(u), status)
    u.status = status
    save(db)
  },
  async resetPassword(userId) {
    // Mirrors supabase/functions/admin-reset-password/index.ts.
    const db = await load()
    const by = await need(db, 'members.reset_password')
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
    await need(db, 'points.view_all')
    const out: Record<string, PointAccount> = {}
    for (const u of db.users) out[u.id] = { balance: db.pointBalances?.[u.id] ?? 0, frozen: false, stock: db.pointStock?.[u.id] ?? 0 }
    return out
  },
  // Mirrors points_admin_adjust in 013. The demo has no points PINs: any 6 digits are accepted.
  async topUpPoints(userId, amount, reason, pin) {
    const db = await load()
    const by = await me(db)
    if (!by.isSuperAdmin && !holds(db, by, amount < 0 ? 'points.take_back' : 'points.topup')) throw new Error("You don't have permission to do this.")
    const u = db.users.find((x) => x.id === userId)
    if (!u) throw new Error('Member not found.')
    const bal = db.pointBalances ??= {}
    const stock = db.pointStock ??= {}
    const given = (db.topupGiven ??= {})[by.id] ??= {}
    // Mirrors 019: points are given for a reason on the list; taking back needs typed words.
    if (amount > 0 && !(await this.pointReasons())!.some((r) => r.on && r.label.toLowerCase() === reason.trim().toLowerCase())) throw new Error('Choose a reason from the list.')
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
    const by = await need(db, 'points.create')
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
    await need(db, 'changelog.view')
    return db.changes ?? []
  },
  // Mirrors the news rules in 010, 014 and 017: members read while News is on, staff who write it always.
  async listNews() {
    const db = await load()
    if (!readsNews(db, await me(db))) return []
    if (!db.news) { db.news = demoNews(); save(db) }
    return sortNews(db.news)
  },
  async latestNewsAt() {
    const db = await load()
    const u = db.users.find((x) => x.id === db.sessionUserId)
    if (!u || statusOf(u) !== 'approved' || !readsNews(db, u)) return null
    if (!db.news) { db.news = demoNews(); save(db) }
    return db.news.map((n) => n.createdAt).sort().at(-1) ?? null
  },
  async saveNews(p) {
    const db = await load()
    const by = await need(db, p.id ? 'news.edit' : 'news.post')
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
    await need(db, 'news.edit')
    const news = db.news ?? demoNews()
    if (!news.some((n) => n.id === newsId)) throw new Error('Not allowed.')
    db.news = news.filter((n) => n.id !== newsId)
    save(db)
  },
  async listAllPromos() {
    const db = await load()
    await need(db, 'promos.manage')
    return db.promos
  },
  async savePromo(p) {
    const db = await load()
    await need(db, 'promos.manage')
    const code = p.code.trim().toUpperCase()
    if (!/^[A-Z0-9_-]{3,30}$/.test(code)) throw new Error('Code: 3–30 letters, digits, - or _.')
    if (!(p.discountValue > 0) || (p.discountType === 'percentage' && p.discountValue > 100)) throw new Error('Invalid discount value.')
    if (db.promos.some((x) => x.code === code && x.id !== p.id)) throw new Error('That code already exists.')
    // Mirrors promo_codes_elements_check in 015: one to five elements.
    const elements = sortElements(p.elements)
    if (!elements.length) throw new Error('Choose at least one element for this code.')
    if (p.id) db.promos = db.promos.map((x) => (x.id === p.id ? { ...x, ...p, code, elements, id: x.id } : x))
    else db.promos.push({ ...p, code, elements, id: id() })
    save(db)
  },
  async allRedemptions() {
    const db = await load()
    await need(db, 'promos.manage')
    return db.redemptions
  },
  // Mirrors permissions_grid / permissions_save / permissions_reset in 014.
  async permissionsGrid() {
    const db = await load()
    const by = await need(db, 'permissions.manage')
    return gridFor(db, by)
  },
  async savePermissions(changes, reason) {
    const db = await load()
    const by = await need(db, 'permissions.manage')
    return applyPermissions(db, by, changes, reason)
  },
  async resetPermissions(reason) {
    const db = await load()
    const by = await need(db, 'permissions.manage')
    const editor = roleOfUser(by)!
    const changes: PermissionChange[] = []
    for (const r of columnsFor(editor)) for (const k of PERMISSION_KEYS) {
      if (lockOf(r, k) !== null) continue
      const now = db.rolePerms?.[`${r}|${k}`] ?? defaultGrant(r, k)
      if (now !== defaultGrant(r, k) && !cannotEdit(editor, r, k, holds(db, by, k))) changes.push({ role: r, key: k, on: defaultGrant(r, k) })
    }
    return changes.length ? applyPermissions(db, by, changes, reason) : 0
  },
  // Mirrors features_list / feature_set in 017.
  async listFeatures() {
    const db = await load()
    await need(db, 'features.manage')
    return FEATURES.map(({ key, label, about }) => {
      const f = db.features?.[key]
      return { key, label, about, on: f?.on ?? true, changedAt: f?.at ?? null, changedBy: f?.by ?? null, reason: f?.reason ?? null }
    })
  },
  async setFeature(key, on, reason) {
    const db = await load()
    const by = await need(db, 'features.manage')
    if (reason.trim().length < 3 || reason.length > 200) throw new Error('Give a reason (3 to 200 characters).')
    if (!FEATURES.some((f) => f.key === key)) throw new Error('Unknown feature.')
    if ((db.features?.[key]?.on ?? true) === on) return
    ;(db.features ??= {})[key] = { on, at: now(), by: by.email, reason: reason.trim() }
    save(db)
  },
}))()

function gridFor(db: Db, by: Db['users'][number]): PermissionGrid {
  const editor = roleOfUser(by)!
  return {
    me: editor,
    rows: PERMISSIONS.map((p) => ({
      key: p.key, group: p.group, label: p.label,
      cells: Object.fromEntries(ROLES.map((r) => {
        const lock = lockOf(r, p.key)
        const on = lock ?? db.rolePerms?.[`${r}|${p.key}`] ?? defaultGrant(r, p.key)
        const why = r === 'developer' ? 'The Developer always has every permission.' : cannotEdit(editor, r, p.key, holds(db, by, p.key))
        return [r, { on, default: defaultGrant(r, p.key), lock: r === 'developer' ? why : (lock === null ? null : why), whyNot: why }]
      })) as PermissionGrid['rows'][number]['cells'],
    })),
  }
}

function applyPermissions(db: Db, by: Db['users'][number], changes: PermissionChange[], reason: string): number {
  if (reason.trim().length < 3 || reason.length > 200) throw new Error('Give a reason (3 to 200 characters).')
  if (!changes.length) throw new Error('No changes given.')
  const editor = roleOfUser(by)!
  for (const c of changes) {
    const why = cannotEdit(editor, c.role, c.key, holds(db, by, c.key))
    if (why) throw new Error(why) // all or nothing
  }
  const grid = db.rolePerms ??= {}
  let n = 0
  for (const c of changes) {
    const id = `${c.role}|${c.key}`
    if ((grid[id] ?? defaultGrant(c.role, c.key)) !== c.on) { grid[id] = c.on; n++ }
  }
  save(db)
  return n
}

export function resetDemoData() {
  store.clear()
}

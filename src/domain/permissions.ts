// Pure business rules: no React, no Supabase, no fetch.
// Roles and permissions. The database is the real guard (supabase/migrations/014_roles_permissions.sql and later steps):
// every function and row rule there checks has_perm(key). This file mirrors its list, defaults and locks,
// so the site can hide what a person can't do, explain locked cells, and run the same rules in demo mode.
// tests/permissions.test.ts checks this list against the database step.

export const ROLES = ['developer', 'super_admin', 'admin', 'member'] as const
export type Role = (typeof ROLES)[number]

export const roleLabel: Record<Role, string> = { developer: 'Developer', super_admin: 'Super Admin', admin: 'Admin', member: 'Member' }
export const roleShort: Record<Role, string> = { developer: 'Dev', super_admin: 'SA', admin: 'Admin', member: 'Member' }

export type PermGroup = 'members' | 'points' | 'news' | 'companies' | 'promos' | 'chat' | 'settings'
export const groupLabel: Record<PermGroup, string> = {
  members: 'Members (Clients page)',
  points: 'Points',
  news: 'News',
  companies: 'Companies, introductions and deals',
  promos: 'Offers and rewards',
  chat: 'Chat',
  settings: 'Settings',
}

type Defaults = { super_admin: boolean; admin: boolean; member: boolean }
const d = (super_admin: boolean, admin: boolean, member: boolean): Defaults => ({ super_admin, admin, member })

/** The 46 permissions, in the order the Permissions page shows them. A key is never renamed. */
export const PERMISSIONS = [
  { key: 'clients.view', group: 'members', label: 'See the Clients list and member details', defaults: d(true, true, false) },
  { key: 'clients.export', group: 'members', label: 'Export the Clients list as a CSV file', defaults: d(true, true, false) },
  { key: 'members.approve', group: 'members', label: 'Approve or reject sign-ups', defaults: d(true, true, false) },
  { key: 'members.edit_details', group: 'members', label: "Change a member's nationality", defaults: d(true, true, false) },
  { key: 'members.set_type', group: 'members', label: "Change a member's element", defaults: d(true, true, false) },
  { key: 'members.reset_password', group: 'members', label: "Reset a member's password and confirm their email", defaults: d(true, true, false) },
  { key: 'members.delete', group: 'members', label: 'Delete the account of a member who asked for it', defaults: d(true, false, false) },
  { key: 'members.admin', group: 'members', label: 'Give or remove admin access', defaults: d(true, false, false) },
  { key: 'changelog.view', group: 'members', label: 'See the member change log', defaults: d(true, true, false) },
  { key: 'points.create', group: 'points', label: 'Create points and give admins top-up stock', defaults: d(true, false, false) },
  { key: 'points.topup', group: 'points', label: 'Top up members from your top-up stock (QR or without meeting)', defaults: d(true, true, false) },
  { key: 'points.take_back', group: 'points', label: 'Take back points you topped up', defaults: d(true, true, false) },
  { key: 'points.request_stock', group: 'points', label: 'Ask a Super Admin for top-up stock', defaults: d(false, true, false) },
  { key: 'points.view_all', group: 'points', label: "See every member's points and history", defaults: d(true, true, false) },
  { key: 'points.audit', group: 'points', label: 'Points audit (totals check)', defaults: d(true, true, false) },
  { key: 'points.freeze', group: 'points', label: "Freeze or unfreeze a member's points", defaults: d(true, true, false) },
  { key: 'points.clear_pin', group: 'points', label: "Clear a member's points PIN", defaults: d(true, true, false) },
  { key: 'points.cancel_code', group: 'points', label: "Cancel a member's open QR code", defaults: d(true, true, false) },
  { key: 'points.sweep', group: 'points', label: 'Clear expired QR codes for everyone', defaults: d(true, true, false) },
  { key: 'points.limits', group: 'points', label: 'Change points limits (per transfer, per day, code minutes, PIN tries)', defaults: d(true, false, false) },
  { key: 'points.pause', group: 'points', label: 'Pause all transfers (emergency stop)', defaults: d(true, true, false) },
  { key: 'points.reasons', group: 'points', label: 'Change the list of reasons for giving points', defaults: d(true, true, false) },
  { key: 'points.send', group: 'points', label: 'Send and gift points by QR', defaults: d(true, true, true) },
  { key: 'news.read', group: 'news', label: 'Read News', defaults: d(true, true, true) },
  { key: 'news.post', group: 'news', label: 'Post news', defaults: d(true, true, false) },
  { key: 'news.edit', group: 'news', label: 'Edit, pin or delete news', defaults: d(true, true, false) },
  { key: 'companies.use', group: 'companies', label: 'See member companies and list their own', defaults: d(true, true, true) },
  { key: 'companies.check', group: 'companies', label: 'Check member companies: approve, send back or take down', defaults: d(true, true, false) },
  { key: 'introductions.use', group: 'companies', label: 'Introduce two members, or ask to be introduced', defaults: d(true, true, true) },
  { key: 'introductions.manage', group: 'companies', label: 'See every introduction, introduce members for the club, or stop one', defaults: d(true, true, false) },
  { key: 'deals.use', group: 'companies', label: 'Record a deal with a member they were introduced to', defaults: d(true, true, true) },
  { key: 'deals.manage', group: 'companies', label: 'See every deal and its amount, and note commission and invoices', defaults: d(true, false, false) },
  { key: 'promos.manage', group: 'promos', label: 'See, add and turn promo codes on or off, and choose their elements', defaults: d(true, true, false) },
  { key: 'offers.use', group: 'promos', label: 'Use promo codes for their element on My offers', defaults: d(true, true, true) },
  { key: 'rewards.use', group: 'promos', label: 'Swap points for club rewards', defaults: d(true, true, true) },
  { key: 'partner_offers.use', group: 'promos', label: 'Swap points for partner offers', defaults: d(true, true, true) },
  { key: 'rewards.manage', group: 'promos', label: 'Add and change rewards, partners and their offers', defaults: d(true, true, false) },
  { key: 'rewards.confirm', group: 'promos', label: 'Confirm rewards at the counter, or cancel one and give its points back', defaults: d(true, true, false) },
  { key: 'chat.use', group: 'chat', label: 'Use chat in the phone app', defaults: d(true, true, true) },
  { key: 'chat.open_groups', group: 'chat', label: 'Open chat groups and choose who is in them', defaults: d(true, true, false) },
  { key: 'chat.direct', group: 'chat', label: 'Read and answer the club chat, and write to one person', defaults: d(true, true, false) },
  { key: 'chat.members', group: 'chat', label: 'See the members in chat, and write to one of them', defaults: d(true, true, true) },
  { key: 'chat.moderate', group: 'chat', label: 'Handle chat reports, remove messages and stop somebody from writing', defaults: d(true, true, false) },
  { key: 'chat.settings', group: 'chat', label: 'Change the chat rules and the contact, and pause all chat', defaults: d(true, false, false) },
  { key: 'settings.whatsapp', group: 'settings', label: 'Business WhatsApp number', defaults: d(true, true, false) },
  { key: 'features.manage', group: 'settings', label: 'Turn features on or off', defaults: d(true, false, false) },
  { key: 'permissions.manage', group: 'settings', label: 'Permissions page', defaults: d(true, false, false) },
] as const satisfies readonly { key: string; group: PermGroup; label: string; defaults: Defaults }[]

export type PermissionKey = (typeof PERMISSIONS)[number]['key']
export const PERMISSION_KEYS: PermissionKey[] = PERMISSIONS.map((p) => p.key)

/** What a member may hold: the permissions they have at first. The rest is for staff. */
const forMembers = (key: PermissionKey) => PERMISSIONS.some((p) => p.key === key && p.defaults.member)

/** A locked cell's value, or null when the cell is free (same as public._perm_lock). */
export function lockOf(role: Role, key: PermissionKey): boolean | null {
  if (role === 'developer') return true
  if (key === 'news.read' || key === 'offers.use') return true
  if (key === 'points.create' || key === 'permissions.manage') return role === 'super_admin'
  if (key === 'points.request_stock' && (role === 'super_admin' || role === 'member')) return false
  if (role === 'member' && !forMembers(key)) return false
  return null
}

/** Why a cell is locked, or null (same words as public._perm_lock_reason). */
export function lockReason(role: Role, key: PermissionKey): string | null {
  if (role === 'developer') return 'The Developer always has every permission.'
  if (key === 'news.read' || key === 'offers.use') return 'Everyone can read News and use My offers.'
  if (key === 'points.create') return 'Only the Developer and Super Admins create points.'
  if (key === 'permissions.manage') return 'Only the Developer and Super Admins open the Permissions page.'
  if (key === 'points.request_stock' && role === 'super_admin') return 'Super Admins create points instead.'
  if (role === 'member' && key === 'points.request_stock') return 'Only admins hold top-up stock.'
  if (role === 'member' && !forMembers(key)) return 'Members never get admin features.'
  return null
}

export function defaultGrant(role: Role, key: PermissionKey): boolean {
  const lock = lockOf(role, key)
  if (lock !== null) return lock
  if (role === 'developer') return true
  return PERMISSIONS.find((p) => p.key === key)!.defaults[role]
}

/** The role columns an editor may change on the Permissions page. */
export function columnsFor(editor: Role | null): Role[] {
  if (editor === 'developer') return ['super_admin', 'admin', 'member']
  if (editor === 'super_admin') return ['admin', 'member']
  return []
}

/** The role of an account, or null for anyone not approved. */
export function roleOf(p: { status: string; isAdmin: boolean; isSuperAdmin: boolean; isDeveloper?: boolean }): Role | null {
  if (p.status !== 'approved') return null
  if (p.isDeveloper && p.isSuperAdmin && p.isAdmin) return 'developer'
  if (p.isSuperAdmin && p.isAdmin) return 'super_admin'
  if (p.isAdmin) return 'admin'
  return 'member'
}

/** Everything a role has with the default grid (used before database step 014 is run). */
export function defaultPermissions(role: Role | null): PermissionKey[] {
  if (!role) return []
  return PERMISSION_KEYS.filter((k) => defaultGrant(role, k))
}

/** Does the signed-in person hold this permission? The database checks again on every action. */
export const can = (me: { permissions?: readonly string[] } | null | undefined, key: PermissionKey) =>
  !!me?.permissions?.includes(key)

/** Does the person hold any permission that belongs on the admin side (Clients, Promos, Settings)? */
export const isStaff = (me: { permissions?: readonly string[] } | null | undefined) =>
  can(me, 'clients.view') || can(me, 'promos.manage') || settingsKeys.some((k) => can(me, k))

export const settingsKeys: PermissionKey[] = ['settings.whatsapp', 'points.reasons', 'features.manage', 'permissions.manage']

export interface PermissionCell {
  on: boolean
  default: boolean
  /** Why the cell is locked, or null. */
  lock: string | null
  /** Why the person looking can't change it, or null when they can. */
  whyNot: string | null
}

export interface PermissionGrid {
  me: Role
  rows: { key: PermissionKey; group: PermGroup; label: string; cells: Record<Role, PermissionCell> }[]
}

export type PermissionChange = { role: Role; key: PermissionKey; on: boolean }

/** Why the editor can't change this cell, or null (same as public._perm_cannot_edit).
 *  `holds` says whether the editor has the permission themselves. */
export function cannotEdit(editor: Role, role: Role, key: PermissionKey, holds: boolean): string | null {
  const lock = lockReason(role, key)
  if (lock) return lock
  if (!columnsFor(editor).includes(role)) return role === 'super_admin' ? 'Only the Developer changes what Super Admins can do.' : "You can't change this column."
  if (editor !== 'developer' && !holds) return "You don't have this permission, so you can't give it."
  return null
}

/** The cells that differ between two grids' states, for the Save count. */
export function countChanges(pending: Record<string, boolean>, grid: PermissionGrid): number {
  let n = 0
  for (const row of grid.rows) for (const r of ROLES) {
    const id = `${r}|${row.key}`
    if (id in pending && pending[id] !== row.cells[r].on) n++
  }
  return n
}

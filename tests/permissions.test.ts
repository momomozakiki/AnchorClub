import { describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { cannotEdit, columnsFor, defaultGrant, defaultPermissions, lockOf, PERMISSIONS, roleOf } from '../src/domain/permissions'

// The site's copy of the permission list must match the database step exactly.
const sql = readFileSync(new URL('../supabase/migrations/014_roles_permissions.sql', import.meta.url), 'utf8')
const sql015 = readFileSync(new URL('../supabase/migrations/015_elements_as_tier.sql', import.meta.url), 'utf8')
const sql017 = readFileSync(new URL('../supabase/migrations/017_feature_switches.sql', import.meta.url), 'utf8')
const sql018 = readFileSync(new URL('../supabase/migrations/018_member_companies.sql', import.meta.url), 'utf8')
const sql019 = readFileSync(new URL('../supabase/migrations/019_club_rewards.sql', import.meta.url), 'utf8')
const sql020 = readFileSync(new URL('../supabase/migrations/020_introductions_deals.sql', import.meta.url), 'utf8')
const sql023 = readFileSync(new URL('../supabase/migrations/023_chat.sql', import.meta.url), 'utf8')
const sql030 = readFileSync(new URL('../supabase/migrations/030_chat_direct.sql', import.meta.url), 'utf8')
const sql032 = readFileSync(new URL('../supabase/migrations/032_close_account.sql', import.meta.url), 'utf8')
const sql033 = readFileSync(new URL('../supabase/migrations/033_chat_members.sql', import.meta.url), 'utf8')
const sql024 = readFileSync(new URL('../supabase/migrations/024_chat_care.sql', import.meta.url), 'utf8')
const removed015 = [...(sql015.match(/delete from public\.permission_keys where key in \(([^)]*)\)/)?.[1] ?? '').matchAll(/'([a-z_.]+)'/g)].map((m) => m[1])
const relabel015 = new Map([...sql015.matchAll(/update public\.permission_keys set label = '((?:[^']|'')*)'\s+where key = '([a-z_.]+)'/g)]
  .map((m) => [m[2], m[1].replace(/''/g, "'")] as const))
const rows = [...(sql + sql017 + sql018 + sql019 + sql020 + sql023 + sql024 + sql030 + sql032 + sql033).matchAll(/\('([a-z_]+\.[a-z_]+)',\s*'([a-z]+)',\s*'((?:[^']|'')*)',\s*(\d+),\s*(true|false),\s*(true|false),\s*(true|false)\)/g)]
  .map((m) => ({ key: m[1], group: m[2], label: m[3].replace(/''/g, "'"), sort: Number(m[4]), sa: m[5] === 'true', admin: m[6] === 'true', member: m[7] === 'true' }))
  .sort((a, b) => a.sort - b.sort)
  // Database step 015 removes two permissions and rewords three; apply its statements to the list.
  .filter((r) => !removed015.includes(r.key))
  .map((r) => ({ ...r, label: relabel015.get(r.key) ?? r.label }))

describe('permission list', () => {
  test('has 47 permissions, the same as database steps 014, 015, 017 to 020, 023, 024, 030, 032 and 033, in the same order', () => {
    expect(removed015).toEqual(['members.set_tier', 'settings.membership_points'])
    expect(relabel015.size).toBe(3)
    expect(rows.length).toBe(47)
    expect(PERMISSIONS.map((p) => p.key)).toEqual(rows.map((r) => r.key))
  })
  test('same groups, labels and defaults as the database', () => {
    for (const r of rows) {
      const p = PERMISSIONS.find((x) => x.key === r.key)!
      expect([p.group, p.label, p.defaults.super_admin, p.defaults.admin, p.defaults.member]).toEqual([r.group, r.label, r.sa, r.admin, r.member])
    }
  })
})

describe('locks and roles', () => {
  test('the Developer has everything', () => {
    expect(defaultPermissions('developer').length).toBe(47)
    expect(lockOf('developer', 'points.create')).toBe(true)
  })
  test('only the Developer and Super Admins create points or open Permissions', () => {
    for (const k of ['points.create', 'permissions.manage'] as const) {
      expect(lockOf('super_admin', k)).toBe(true)
      expect(lockOf('admin', k)).toBe(false)
      expect(lockOf('member', k)).toBe(false)
    }
  })
  test('members get only send, News, member companies, introductions, deals, My offers, swapping points and chat', () => {
    expect(defaultPermissions('member')).toEqual(['points.send', 'news.read', 'companies.use', 'introductions.use', 'deals.use', 'offers.use', 'rewards.use', 'partner_offers.use', 'chat.use', 'chat.members'])
    expect(lockOf('member', 'clients.view')).toBe(false)
    expect(lockOf('member', 'companies.check')).toBe(false)
    expect([lockOf('member', 'points.send'), lockOf('member', 'companies.use')]).toEqual([null, null])
  })
  test('admins lose admin access and limits by default, keep the rest', () => {
    expect(defaultGrant('admin', 'members.admin')).toBe(false)
    expect(defaultGrant('admin', 'points.limits')).toBe(false)
    expect(defaultGrant('admin', 'points.topup')).toBe(true)
    expect([defaultGrant('admin', 'introductions.manage'), defaultGrant('admin', 'deals.manage'), defaultGrant('super_admin', 'deals.manage')]).toEqual([true, false, true]) // amounts are private
  })
  test('who changes which column', () => {
    expect(columnsFor('developer')).toEqual(['super_admin', 'admin', 'member'])
    expect(columnsFor('super_admin')).toEqual(['admin', 'member'])
    expect(columnsFor('admin')).toEqual([])
    expect(cannotEdit('super_admin', 'super_admin', 'clients.export', true)).toBe('Only the Developer changes what Super Admins can do.')
    expect(cannotEdit('super_admin', 'admin', 'clients.export', false)).toContain("don't have")
    expect(cannotEdit('super_admin', 'admin', 'clients.export', true)).toBeNull()
    expect(cannotEdit('developer', 'admin', 'points.create', true)).toContain('create points')
  })
  test('roles from the account flags', () => {
    const base = { status: 'approved', isAdmin: true, isSuperAdmin: true, isDeveloper: true }
    expect(roleOf(base)).toBe('developer')
    expect(roleOf({ ...base, isDeveloper: false })).toBe('super_admin')
    expect(roleOf({ ...base, isDeveloper: false, isSuperAdmin: false })).toBe('admin')
    expect(roleOf({ ...base, isAdmin: false, isSuperAdmin: false, isDeveloper: false })).toBe('member')
    expect(roleOf({ ...base, status: 'pending' })).toBeNull()
  })
})

describe('Super Admins have no element', () => {
  test('shown as All elements', async () => {
    const { membershipText } = await import('../src/domain/membership')
    expect(membershipText({ membershipType: 'fire', isSuperAdmin: true })).toBe('All elements (Super Admin)')
    expect(membershipText({ membershipType: 'gold', isSuperAdmin: false })).toBe('金 Gold')
  })
})

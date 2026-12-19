import { describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { cannotEdit, columnsFor, defaultGrant, defaultPermissions, lockOf, PERMISSIONS, roleOf } from '../src/domain/permissions'

// The site's copy of the permission list must match the database step exactly.
const sql = readFileSync(new URL('../supabase/migrations/014_roles_permissions.sql', import.meta.url), 'utf8')
const rows = [...sql.matchAll(/\('([a-z_]+\.[a-z_]+)',\s*'([a-z]+)',\s*'((?:[^']|'')*)',\s*(\d+),\s*(true|false),\s*(true|false),\s*(true|false)\)/g)]
  .map((m) => ({ key: m[1], group: m[2], label: m[3].replace(/''/g, "'"), sort: Number(m[4]), sa: m[5] === 'true', admin: m[6] === 'true', member: m[7] === 'true' }))
  .sort((a, b) => a.sort - b.sort)

describe('permission list', () => {
  test('has 30 permissions, the same as database step 014, in the same order', () => {
    expect(rows.length).toBe(30)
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
    expect(defaultPermissions('developer').length).toBe(30)
    expect(lockOf('developer', 'points.create')).toBe(true)
  })
  test('only the Developer and Super Admins create points or open Permissions', () => {
    for (const k of ['points.create', 'permissions.manage'] as const) {
      expect(lockOf('super_admin', k)).toBe(true)
      expect(lockOf('admin', k)).toBe(false)
      expect(lockOf('member', k)).toBe(false)
    }
  })
  test('members get only send, News and My offers', () => {
    expect(defaultPermissions('member')).toEqual(['points.send', 'news.read', 'offers.use'])
    expect(lockOf('member', 'clients.view')).toBe(false)
    expect(lockOf('member', 'points.send')).toBeNull()
  })
  test('admins lose admin access and limits by default, keep the rest', () => {
    expect(defaultGrant('admin', 'members.admin')).toBe(false)
    expect(defaultGrant('admin', 'points.limits')).toBe(false)
    expect(defaultGrant('admin', 'points.topup')).toBe(true)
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

// Run: bun test tests/   (pure rules for the admin Clients table; no packages needed)
import { describe, expect, test } from 'bun:test'
import { DEFAULT_COLUMNS, nextSort, readColumns, readView, sortRows, toggleColumn, type SortRow } from '../src/domain/memberTable'

describe('columns kept on this device', () => {
  test('nothing saved gives the default', () => expect(readColumns(null)).toEqual(DEFAULT_COLUMNS))
  test('default includes the points balance and nationality', () => { expect(DEFAULT_COLUMNS).toContain('balance'); expect(DEFAULT_COLUMNS).toContain('nationality') })
  test('broken or odd text gives the default', () => {
    for (const bad of ['{', '"x"', '{"a":1}', '42', 'null']) expect(readColumns(bad)).toEqual(DEFAULT_COLUMNS)
  })
  test('unknown names dropped, table order kept, duplicates once', () => {
    expect(readColumns(JSON.stringify(['email', 'hack', 'balance', 'email', 3]))).toEqual(['balance', 'email'])
  })
  test('an empty choice (name only) is kept', () => expect(readColumns('[]')).toEqual([]))
  test('a saved Tier column from before 015 is dropped', () => expect(readColumns(JSON.stringify(['idNo', 'type', 'tier']))).toEqual(['idNo', 'type']))
  test('toggle adds in table order and removes', () => {
    expect(toggleColumn(['status', 'type'], 'idNo')).toEqual(['idNo', 'status', 'type'])
    expect(toggleColumn(['balance', 'status'], 'nationality')).toEqual(['balance', 'nationality', 'status'])
    expect(toggleColumn(['idNo', 'status'], 'idNo')).toEqual(['status'])
  })
  test('view defaults to table', () => {
    expect(readView(null)).toBe('table'); expect(readView('cards')).toBe('cards'); expect(readView('zzz')).toBe('table')
  })
})

describe('sorting', () => {
  const r = (name: string, memberNo: number | null, balance: number | null, registeredAt: string, pending = false, nationality: string | null = null): SortRow =>
    ({ name, memberNo, balance, nationality, registeredAt, pending })
  const rows = [
    r('bob', 2, 500, '2026-12-02', false, 'Singapore'),
    r('Amy', 1, null, '2026-12-01', false, 'Malaysia'),
    r('cat', null, 9000, '2026-12-03', true),
    r('dan', 4, 500, '2026-12-04', false, 'Indonesia'),
  ]
  const names = (s: Parameters<typeof sortRows>[1]) => sortRows(rows, s).map((x) => x.name)
  test('no sort: waiting first, then newest', () => expect(names(null)).toEqual(['cat', 'dan', 'bob', 'Amy']))
  test('balance biggest first, missing last, ties oldest first', () => expect(names({ key: 'balance', dir: 'desc' })).toEqual(['cat', 'bob', 'dan', 'Amy']))
  test('balance smallest first, missing still last', () => expect(names({ key: 'balance', dir: 'asc' })).toEqual(['bob', 'dan', 'cat', 'Amy']))
  test('name A to Z ignores case', () => expect(names({ key: 'name', dir: 'asc' })).toEqual(['Amy', 'bob', 'cat', 'dan']))
  test('nationality A to Z, not set last both ways', () => {
    expect(names({ key: 'nationality', dir: 'asc' })).toEqual(['dan', 'Amy', 'bob', 'cat'])
    expect(names({ key: 'nationality', dir: 'desc' })).toEqual(['bob', 'Amy', 'dan', 'cat'])
  })
  test('ID No., missing last', () => expect(names({ key: 'idNo', dir: 'asc' })).toEqual(['Amy', 'bob', 'dan', 'cat']))
  test('does not change the list it was given', () => { sortRows(rows, { key: 'name', dir: 'desc' }); expect(rows[0].name).toBe('bob') })
  test('tap cycle: points start biggest first, then flip, then back to usual', () => {
    const a = nextSort(null, 'balance'); expect(a).toEqual({ key: 'balance', dir: 'desc' })
    const b = nextSort(a, 'balance'); expect(b).toEqual({ key: 'balance', dir: 'asc' })
    expect(nextSort(b, 'balance')).toBeNull()
    expect(nextSort(b, 'name')).toEqual({ key: 'name', dir: 'asc' })
  })
})

// Run: bun test tests/   (top-up rules; the database test supabase/tests/test_topups.py checks the same on Postgres)
import { describe, expect, test } from 'bun:test'
import { stockError, topUpError, type StockCheck, type TopUpCheck } from '../src/domain/topups'

const admin: TopUpCheck = { superAdmin: false, myStock: 1000, given: 0, balance: 500, self: false, amount: 100, reason: 'Welcome', pin: '135790' }
const sa: StockCheck = { superAdmin: true, self: false, targetIsAdmin: true, targetStock: 300, amount: 1000, reason: 'December', pin: '135790' }

describe('admin top-ups', () => {
  test('within stock: allowed', () => expect(topUpError(admin)).toBeNull())
  test('more than stock: refused', () => expect(topUpError({ ...admin, amount: 1001 })).toContain('stock is 1000'))
  test('no stock, no points made', () => expect(topUpError({ ...admin, myStock: 0, amount: 1 })).toContain('Ask the Super Admin'))
  test('needs a 6-digit PIN', () => {
    expect(topUpError({ ...admin, pin: '' })).toContain('PIN')
    expect(topUpError({ ...admin, pin: '12345' })).toContain('PIN')
  })
  test('needs a reason', () => expect(topUpError({ ...admin, reason: ' a ' })).toContain('reason'))
  test('not yourself', () => expect(topUpError({ ...admin, self: true })).toContain('your own'))
  test('amount 0 or not whole: refused', () => {
    expect(topUpError({ ...admin, amount: 0 })).toContain('amount')
    expect(topUpError({ ...admin, amount: 1.5 })).toContain('amount')
  })
  test('take back only what you topped up', () => {
    expect(topUpError({ ...admin, amount: -50, given: 40 })).toContain('at most the 40')
    expect(topUpError({ ...admin, amount: -40, given: 40 })).toBeNull()
  })
  test('take back no more than the member has', () => expect(topUpError({ ...admin, amount: -600, given: 900 })).toContain('only has 500'))
})

describe('Super Admin', () => {
  test('creates points with no stock', () => expect(topUpError({ ...admin, superAdmin: true, myStock: 0, amount: 999_999 })).toBeNull())
  test('removes any points the member has', () => expect(topUpError({ ...admin, superAdmin: true, amount: -500 })).toBeNull())
  test('gives stock to an admin', () => expect(stockError(sa)).toBeNull())
  test('only the Super Admin gives stock', () => expect(stockError({ ...sa, superAdmin: false })).toContain('Only the Super Admin'))
  test('stock only for admins', () => expect(stockError({ ...sa, targetIsAdmin: false })).toContain('approved admin'))
  test('takes back no more than the stock', () => {
    expect(stockError({ ...sa, amount: -301 })).toContain('only holds 300')
    expect(stockError({ ...sa, amount: -300 })).toBeNull()
  })
  test('no stock for the Super Admin', () => expect(stockError({ ...sa, self: true })).toContain("doesn't need"))
})

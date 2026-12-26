import { describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import type { Profile } from '../src/data/types'
import { cleanCode, cleanRecoveryCode, codesWarning, recoveryFile, spaced, twoStepChange, twoStepScreen, type TwoStep } from '../src/domain/twoStep'
import { TwoStepCard, TwoStepGate } from '../src/ui/twoStep'

const sql = readFileSync(new URL('../supabase/migrations/022_two_step_login.sql', import.meta.url), 'utf8')
const T: TwoStep = { on: true, required: false, setUp: true, done: true, due: null, codesLeft: 10, phones: [{ id: '1', name: 'Phone', since: '2026-12-26T00:00:00Z' }] }
const who = (t: Partial<TwoStep> | null, mustChangePassword = false) => ({ id: 'u', name: 'Ann Lee', email: 'ann@demo.test', mustChangePassword, twoStep: t && { ...T, ...t } }) as Profile

describe('what was typed', () => {
  test('the 6 digits', () => {
    expect(['123456', ' 123 456 ', '123-456'].map(cleanCode)).toEqual(['123456', '123456', '123456'])
    expect(['', '12345', '1234567', '12345a6', 'ABCD-2345'].map(cleanCode)).toEqual([null, null, null, null, null])
  })
  test('a recovery code', () => {
    expect(['ABCD-2345', 'abcd2345', ' abcd 2345 '].map(cleanRecoveryCode)).toEqual(['ABCD-2345', 'ABCD-2345', 'ABCD-2345'])
    expect(['', '123456', 'ABCD-234', 'ABCO-2345', 'ABCD-23451'].map(cleanRecoveryCode)).toEqual([null, null, null, null, null])
  })
  test('only letters the database makes', () => {
    const alphabet = readFileSync(new URL('../supabase/migrations/019_club_rewards.sql', import.meta.url), 'utf8').match(/'([2-9A-Z]{28,32})'/)![1]
    for (const c of alphabet) expect(cleanRecoveryCode(c.repeat(8))).not.toBeNull()
  })
  test('the secret is easy to read', () => expect(spaced('ABCDEFGHIJ')).toBe('ABCD EFGH IJ'))
})

describe('which screen comes first', () => {
  const screen = (t: Partial<TwoStep> | null, must = false, asked: 'later' | 'now' | null = null) => twoStepScreen(who(t, must), asked)
  test('nothing for members, and nothing while it is not set up and not required', () => {
    expect(twoStepScreen(null)).toBeNull()
    expect(screen(null)).toBeNull()
    expect(screen({ setUp: false, done: false, phones: [] })).toBeNull()
  })
  test('the code, setting it up, then the recovery codes', () => {
    expect(screen({ done: false, due: 'code' })).toBe('code')
    expect(screen({ setUp: false, done: false, due: 'set_up' })).toBe('set_up')
    expect(screen({ codesLeft: 0 })).toBe('codes')
    expect(screen({})).toBeNull()
  })
  test('"Not now" goes on as a member, and the button on the Profile page asks again', () => {
    expect(screen({ done: false, due: 'code' }, false, 'later')).toBeNull()
    expect(screen({ setUp: false, done: false, due: 'set_up' }, false, 'later')).toBeNull()
    expect(screen({ setUp: false, done: false, due: 'set_up' }, false, 'now')).toBe('set_up')
    expect(screen({ on: false, done: false, due: null }, false, 'now')).toBe('code')
  })
  test('turned off: nobody is asked', () => expect(screen({ on: false, done: false, due: null })).toBeNull())
  test('a temporary password: the code first, also while it is off; setting it up only after the new password', () => {
    expect(screen({ done: false, due: 'code' }, true)).toBe('code')
    expect(screen({ on: false, done: false, due: null }, true, 'later')).toBe('code')
    expect(screen({ setUp: false, done: false, due: 'set_up' }, true)).toBeNull()
    expect(screen({ codesLeft: 0 }, true)).toBeNull()
  })
})

describe('the screens', () => {
  const nothing = async () => {}
  const gate = (me: Profile, screen: 'code' | 'set_up' | 'codes') => renderToStaticMarkup(createElement(TwoStepGate, { me, screen, onChanged: nothing, onSkip: () => {} }))
  const card = (t: Partial<TwoStep>) => renderToStaticMarkup(createElement(TwoStepCard, { me: who(t), t: { ...T, ...t }, onChanged: nothing, onAsk: () => {} }))
  test('the code screen has a way on without the phone, and as a member', () => {
    const html = gate(who({ due: 'code', done: false }), 'code')
    for (const x of ['6 digits', 'I don&#x27;t have my phone', 'continue as a member', 'one-time-code']) expect(html).toContain(x)
  })
  test('with a temporary password there is no "Not now"', () => expect(gate(who({ due: 'code', done: false }, true), 'code')).not.toContain('Not now'))
  test('recovery codes have no "Not now"', () => expect(gate(who({ codesLeft: 0 }), 'codes')).not.toContain('Not now'))
  test('the card on the Profile page', () => {
    expect(card({ on: false, setUp: false, done: false, phones: [] })).toBe('')
    expect(card({ setUp: false, done: false, phones: [] })).toContain('Set it up')
    expect(card({ due: 'code', done: false })).toContain('Type my code')
    expect(card({ on: false, done: false })).toContain('Only to change your password')
    expect(card({})).toContain('Stop using it')
    expect(card({ required: true })).not.toContain('Stop using it')
    expect(card({ codesLeft: 2 })).toContain('Only 2 recovery codes')
  })
})

test('every line the database writes into the change log has its own words', () => {
  const written = [...sql.matchAll(/_two_step_log\(\w+, (?:'(\w+)'|case when [^']*'(\w+)' else '(\w+)' end)/g)].flatMap((m) => m.slice(1).filter(Boolean))
  expect(written.sort()).toEqual(['codes', 'helped', 'off', 'phone_removed', 'recovered', 'set_up', 'wrong_codes'])
  for (const w of written) expect(twoStepChange('Ann', w, 'Lost it')).not.toContain('login changed')
  expect(twoStepChange('Ann', 'helped', 'Lost it')).toContain('Lost it')
})

test('codes kept in a file say what they are for, and a low number is said', () => {
  expect(recoveryFile(['ABCD-2345'], 'AnchorClub', 'ann@demo.test', '26/12/2026')).toContain('ABCD-2345')
  expect([0, 1, 3, 4].map((n) => !!codesWarning(n))).toEqual([true, true, true, false])
})

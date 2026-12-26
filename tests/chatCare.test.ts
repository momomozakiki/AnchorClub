import { describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { alertsLine, chatTabs, fileText, healthLine, longEnough, matchText, opensChatCare, REPORT_REASONS, STOP_DAYS } from '../src/domain/chatCare'
import { defaultPermissions, type Role } from '../src/domain/permissions'

const sql = readFileSync(new URL('../supabase/migrations/024_chat_care.sql', import.meta.url), 'utf8')
const app = readFileSync(new URL('../mobile/lib/src/chat/chat_words.dart', import.meta.url), 'utf8')
const who = (role: Role | null) => ({ permissions: defaultPermissions(role), isSuperAdmin: role === 'super_admin' || role === 'developer' })

describe('the staff pages of chat (database step 024)', () => {
  test('who sees which part', () => {
    expect(chatTabs(who('developer'))).toEqual(['reports', 'people', 'groups', 'settings', 'log'])
    expect(chatTabs(who('super_admin'))).toEqual(['reports', 'people', 'groups', 'settings', 'log'])
    expect(chatTabs(who('admin'))).toEqual(['reports', 'people', 'groups'])
    expect(chatTabs(who('member'))).toEqual([])
    expect([opensChatCare(who('admin')), opensChatCare(who('member')), opensChatCare(null)]).toEqual([true, false, false])
  })
  test('alerts in one plain line (database step 025)', () => {
    const a = { on: true, ready: true, checked: 1, sent: 5, trouble: null, trouble_at: null, phones: 2 }
    expect(alertsLine(a)).toBe('Working. 2 phones have them turned on.')
    expect(alertsLine({ ...a, trouble: 'Google was busy (503).', trouble_at: 9 })).toBe('The last alert didn\'t go out. Google was busy (503).')
    expect(alertsLine({ ...a, trouble: 'Google was busy (503).', trouble_at: 3, phones: 1 })).toBe('Working. 1 phone has them turned on.')
    expect(alertsLine({ ...a, on: false })).toContain('turned off')
    expect(alertsLine({ ...a, ready: false, trouble: 'The Firebase key isn\'t set yet.' })).toStartWith('Not set up yet. The Firebase key isn\'t set yet.')
  })
  test('a box unticked in Permissions takes its part away', () => {
    const me = (...permissions: string[]) => ({ permissions, isSuperAdmin: false })
    expect(chatTabs(me('chat.open_groups'))).toEqual(['groups'])
    expect(chatTabs(me('chat.settings'))).toEqual(['settings'])
    expect(opensChatCare(me('chat.use'))).toBe(false)
  })
  test('the reasons are the same in the database, on the website and in the app', () => {
    const list = Object.keys(REPORT_REASONS)
    expect(sql).toContain(`reason in (${list.map((r) => `'${r}'`).join(', ')})`)
    for (const [k, words] of Object.entries(REPORT_REASONS)) expect(app).toContain(`'${k}': '${words}'`)
  })
  test('words that were changed are said to be, and unknown is not the same as false', () => {
    expect(new Set([matchText(true), matchText(false), matchText(null)]).size).toBe(3)
    expect(matchText(false)).toStartWith('NOT')
    expect([fileText({}), fileText({ kind: 'file', type: 'image/png' }), fileText({ kind: 'file', type: 'application/pdf', name: 'Rules.pdf' }), fileText({ kind: 'voice' })]).toEqual([null, 'Photo', 'Document: Rules.pdf', 'Voice message'])
  })
  test('a reason needs 3 characters, as in the database', () => {
    expect([longEnough('  a '), longEnough('abc')]).toEqual([false, true])
    expect(STOP_DAYS.map((d) => d.days)).toEqual([1, 7, 30, null])
  })
})

test('do messages get through, in one line', () => {
  const h = { phones: 3, away: 0, sent: 9, waiting: 0, late: 0, soon: 0, missed: 0, oldest: null }
  expect(healthLine(h)).toEqual({ good: true, text: 'Nothing is lost, and nothing waits.' })
  expect(healthLine({ ...h, waiting: 1 }).text).toBe('Nothing is lost. 1 message waits for a phone to open the app.')
  expect(healthLine({ ...h, waiting: 4, late: 2 })).toEqual({ good: true, text: 'Nothing is lost. 4 messages wait for a phone to open the app, 2 of them for more than a day.' })
  expect(healthLine({ ...h, waiting: 4, late: 2, soon: 1 }).good).toBe(false)
  expect(healthLine({ ...h, missed: 2 })).toMatchObject({ good: false })
})

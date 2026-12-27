import { beforeEach, describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import type { Profile } from '../src/data/types'
import { FEATURES, featureOf, memberStart, opensNews } from '../src/domain/features'
import { BottomNav } from '../src/ui/nav'

const step = (file: string) => readFileSync(new URL(`../supabase/migrations/${file}`, import.meta.url), 'utf8')
// The first switches came in one step; each later one comes with its feature.
const sql = step('017_feature_switches.sql')
const later = [step('018_member_companies.sql'), step('019_club_rewards.sql'), step('020_introductions_deals.sql'), step('023_chat.sql'), step('030_chat_direct.sql'), step('033_chat_members.sql')]
const unquote = (s: string) => s.replace(/''/g, "'")

describe('the list matches the database step', () => {
  test('same switches, words and order', () => {
    const rows = [...[sql, ...later].map((x) => x.slice(x.indexOf('insert into public.features'))).map((x) => x.slice(0, x.indexOf('on conflict'))).join().matchAll(/\('([a-z_]+)',\s*'((?:[^']|'')*)',\s*'((?:[^']|'')*)',\s*\d+\)/g)].map((m) => [m[1], unquote(m[2]), unquote(m[3])])
    expect(rows).toEqual(FEATURES.map((f) => [f.key, f.label, f.about]))
  })
  test('same permission for each switch', () => {
    const pairs = [...[sql, ...later].map((x) => x.match(/from \(values (.*)\) v\(key, feature\)/)?.[1] ?? '').join().matchAll(/\('([a-z_.]+)', '([a-z_]+)'\)/g)].map((m) => [m[1], m[2]])
    pairs.push(...[...later.join('\n').matchAll(/set feature = '([a-z_]+)' where key = '([a-z_.]+)'/g)].map((m) => [m[2], m[1]]))
    expect(pairs.sort()).toEqual(FEATURES.map((f) => [f.permission, f.key]).sort())
  })
  test('every switch starts on', () => expect(sql).toMatch(/is_on\s+boolean not null default true/))
  test('nobody can switch off the way to the switches', () => {
    expect(featureOf('features.manage')).toBeNull()
    expect(featureOf('permissions.manage')).toBeNull()
  })
})

const menu = (me: Profile) => [...renderToStaticMarkup(createElement(BottomNav, { me, path: '/' })).matchAll(/href="([^"]*)"/g)].map((m) => m[1])
const as = async (who: 'admin' | 'helper' | 'wood') => demo.login(`${who}@demo.test`, who === 'wood' ? 'member1234' : 'admin1234')

describe('each switch in both positions (demo data)', () => {
  beforeEach(() => resetDemoData())

  test('all on: a member has every feature', async () => {
    const me = await as('wood')
    expect(menu(me)).toEqual(['#', '#news', '#companies', '#rewards'])
    expect(memberStart(me)).toBe('/account')
    expect((await demo.listNews())!.length).toBe(2)
    expect((await demo.myPromos()).length).toBe(2)
  })

  test('News off: gone for a member, kept for staff who write it, and back when on', async () => {
    await as('admin')
    await demo.setFeature('news', false, 'Not ready')
    let me = await as('wood')
    expect(menu(me)).toEqual(['#', '#companies', '#rewards'])
    expect(opensNews(me)).toBe(false)
    expect(await demo.listNews()).toEqual([])
    expect(await demo.latestNewsAt()).toBeNull()
    me = await as('helper')
    expect(menu(me)).toContain('#news')
    expect((await demo.listNews())!.length).toBe(2)
    await as('admin')
    await demo.setFeature('news', true, 'Ready')
    expect(menu(await as('wood'))).toContain('#news')
  })

  test('My offers off: hidden, refused, and login goes to Home', async () => {
    await as('wood')
    const code = (await demo.myPromos())[0].id
    await as('admin')
    await demo.setFeature('offers', false, 'Not ready')
    const me = await as('wood')
    expect(menu(me)).toEqual(['#', '#news', '#companies', '#rewards'])
    expect(memberStart(me)).toBe('/')
    expect(await demo.myPromos()).toEqual([])
    expect(demo.redeem(code)).rejects.toThrow()
    await as('helper')
    expect((await demo.listAllPromos()).length).toBe(3) // staff can still prepare
  })

  test('Points between members off: only that permission goes, for everybody', async () => {
    const before = (await as('admin')).permissions
    await demo.setFeature('points_between_members', false, 'Not ready')
    const after = (await as('admin')).permissions
    expect(before.filter((k) => !after.includes(k))).toEqual(['points.send'])
  })

  test('only those with the permission turn switches, with a reason, and the list shows it', async () => {
    await as('helper')
    expect(demo.listFeatures()).rejects.toThrow()
    expect(demo.setFeature('news', false, 'Because')).rejects.toThrow()
    await as('admin')
    expect(demo.setFeature('news', false, ' ')).rejects.toThrow('reason')
    expect(demo.setFeature('nothing', false, 'Because')).rejects.toThrow('Unknown')
    await demo.setFeature('news', false, 'Because')
    const news = (await demo.listFeatures())!.find((f) => f.key === 'news')!
    expect([news.on, news.changedBy, news.reason]).toEqual([false, 'admin@demo.test', 'Because'])
  })
})

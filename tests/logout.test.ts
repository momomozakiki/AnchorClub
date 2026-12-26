import { afterAll, expect, test } from 'bun:test'
import { config } from '../src/config'
import { makeSupabaseBackend } from '../src/data/supabaseBackend'

// The real Supabase client, with a stand-in for the network: what does each Log out ask the server to end?
// Supabase ends every login of the person unless it is told otherwise, the phone app's included.
const realFetch = globalThis.fetch
const calls: string[] = []
let status = 'approved'
const enc = (o: object) => btoa(JSON.stringify(o)).replaceAll('=', '')
const token = () => `${enc({ alg: 'HS256', typ: 'JWT' })}.${enc({ sub: 'u1', exp: Math.floor(Date.now() / 1000) + 3600 })}.x`
globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
  const url = new URL(input instanceof Request ? input.url : String(input))
  calls.push(`${init?.method ?? 'GET'} ${url.pathname}${url.search}`)
  const user = { id: 'u1', email: 'a@demo.test' }
  const body = url.pathname.endsWith('/token') ? { access_token: token(), refresh_token: 'r', token_type: 'bearer', expires_in: 3600, user }
    : url.pathname.endsWith('/profiles') ? { id: 'u1', email: 'a@demo.test', name: 'A', phone: '', is_admin: false, consent_at: '', registered_at: '', status }
      : url.pathname.endsWith('/my_permissions') ? [] : {}
  return new Response(JSON.stringify(body), { status: 200, headers: { 'Content-Type': 'application/json' } })
}) as typeof fetch

const { supabaseUrl, supabaseAnonKey } = config
Object.assign(config, { supabaseUrl: 'http://supabase.test', supabaseAnonKey: 'public' })
afterAll(() => { globalThis.fetch = realFetch; Object.assign(config, { supabaseUrl, supabaseAnonKey }) })
const ended = () => calls.filter((c) => c.includes('/logout')).map((c) => new URLSearchParams(c.split('?')[1]).get('scope'))

test('Log out ends only this browser, Log out everywhere ends the phone too', async () => {
  const b = makeSupabaseBackend()
  await b.login('a@demo.test', 'x')
  await b.logout()
  expect(ended()).toEqual(['local'])
  await b.login('a@demo.test', 'x')
  await b.logout(true)
  expect(ended()).toEqual(['local', 'global'])
})

test('a member who is not approved yet is only turned away here', async () => {
  calls.length = 0
  status = 'pending'
  expect(makeSupabaseBackend().login('a@demo.test', 'x')).rejects.toThrow('waiting')
  await Bun.sleep(20)
  expect(ended()).toEqual(['local'])
})

// AnchorClub: alerts for chat (Supabase Edge Function "chat-alert").
//
// When a message comes in, the database (step 025) knocks here. This function asks the database which phones should hear of it and
// tells Google's Firebase, which shows "New message" on them while the app is closed. It never sees what was written, by whom, or the
// group's name: it gets a phone's address at Google and the group's random id, which the app needs to open the right chat after a tap.
//
// It needs one secret, FCM_SERVICE_ACCOUNT: the key file of the club's Firebase project, set in Supabase under Edge Functions > Secrets,
// never in this repository. Without it nothing is sent, and chat goes on. Setup: docs/chat-alerts.md
//
// "Verify JWT" is off for it, because the database knocks without a login. A stranger who knocks gets nothing and changes nothing: only
// alerts that are due anyway are sent, once each. No library: it starts fast, and nothing can change under it.
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })

const BASE = Deno.env.get('SUPABASE_URL')!
const FCM = Deno.env.get('FCM_URL') ?? 'https://fcm.googleapis.com' // another one only in the tests
const AT_ONCE = 50
const WAITS = [2, 8, 20] // seconds, when Google is busy

// The project's secret key: Supabase gives it to every function, the new kind as a JSON list, or the older one.
function secretKey(): string {
  try {
    const named = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '') as Record<string, string>
    const key = named.default ?? Object.values(named)[0]
    if (typeof key === 'string' && key) return key
  } catch { /* the older one */ }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
}
async function db<T>(fn: string, args: unknown): Promise<T> {
  const key = secretKey()
  const headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json' }
  if (!key.startsWith('sb_')) headers.Authorization = `Bearer ${key}` // the older kind is a login by itself
  const r = await fetch(`${BASE}/rest/v1/rpc/${fn}`, { method: 'POST', headers, body: JSON.stringify(args), signal: AbortSignal.timeout(15_000) })
  if (!r.ok) throw new Error(`${fn}: ${r.status} ${(await r.text()).slice(0, 200)}`)
  const text = await r.text()
  return (text ? JSON.parse(text) : null) as T
}

// ---------- Google's key

type Account = { project_id: string; client_email: string; private_key: string; token_uri: string }
/** The key is missing or wrong: only a person can put that right. */
class BadKey extends Error {}

function account(): Account {
  const text = Deno.env.get('FCM_SERVICE_ACCOUNT')
  if (!text) throw new BadKey('The Firebase key isn\'t set yet.')
  try {
    const a = JSON.parse(text) as Account
    if (a.project_id && a.client_email && a.private_key && a.token_uri) return a
  } catch { /* below */ }
  throw new BadKey('The Firebase key isn\'t a whole key file.')
}

const b64 = (x: Uint8Array | string) => btoa(typeof x === 'string' ? x : String.fromCharCode(...x)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
let pass: { token: string; until: number; of: string } | null = null

/** A pass for an hour, from the key. Kept while this copy of the function lives. */
async function accessToken(a: Account, fresh = false): Promise<string> {
  if (!fresh && pass && pass.of === a.private_key && pass.until > Date.now()) return pass.token
  let key: CryptoKey
  try {
    const der = Uint8Array.from(atob(a.private_key.replace(/-----[^-]+-----|\s/g, '')), (c) => c.charCodeAt(0))
    key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  } catch {
    throw new BadKey('The Firebase key isn\'t a whole key file.')
  }
  const now = Math.floor(Date.now() / 1000)
  const head = `${b64('{"alg":"RS256","typ":"JWT"}')}.${b64(JSON.stringify({ iss: a.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: a.token_uri, iat: now, exp: now + 3600 }))}`
  const sign = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(head)))
  const r = await fetch(a.token_uri, {
    method: 'POST', signal: AbortSignal.timeout(10_000),
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${b64(sign)}` }),
  })
  const body = await r.json().catch(() => ({})) as { access_token?: string; expires_in?: number }
  if (r.status === 400 || r.status === 401) throw new BadKey('Google doesn\'t accept the Firebase key.')
  if (!r.ok || !body.access_token) throw new Error(`Google's login answered ${r.status}`)
  pass = { token: body.access_token, until: Date.now() + ((body.expires_in ?? 3600) - 300) * 1000, of: a.private_key }
  return pass.token
}

// ---------- sending

type Alert = { phone: string; chat: string; no: number; address: string }
type How = 'sent' | 'gone' | 'later' | 'no'

async function tell(a: Account, token: string, x: Alert): Promise<{ how: How; trouble?: string }> {
  try {
    const r = await fetch(`${FCM}/v1/projects/${encodeURIComponent(a.project_id)}/messages:send`, {
      method: 'POST', signal: AbortSignal.timeout(10_000), headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message: {
        fid: x.address,
        notification: { title: 'AnchorClub', body: 'New message' },
        data: { chat: x.chat },
        // tag: a second alert of the same group takes the place of the first. After a day it isn't worth showing any more.
        android: { priority: 'HIGH', ttl: '86400s', notification: { channel_id: 'messages', tag: x.chat } },
        // The same for iPhones, through Apple.
        apns: {
          headers: { 'apns-priority': '10', 'apns-expiration': String(Math.floor(Date.now() / 1000) + 86_400), 'apns-collapse-id': x.chat },
          payload: { aps: { sound: 'default', 'thread-id': x.chat } },
        },
      } }),
    })
    if (r.ok) { await r.body?.cancel(); return { how: 'sent' } }
    const text = await r.text()
    if (r.status === 404 && text.includes('UNREGISTERED')) return { how: 'gone' }
    if (r.status === 401) { pass = null; return { how: 'later' } }
    if (r.status === 429 || r.status >= 500) return { how: 'later', trouble: `Google was busy (${r.status}).` }
    return { how: 'no', trouble: `Google refused an alert (${r.status}). Is Cloud Messaging turned on, and is it the key of the right project?` }
  } catch {
    return { how: 'later', trouble: 'Google couldn\'t be reached.' }
  }
}

async function run() {
  const a = account()
  for (let busy = 0; ;) {
    const list = await db<Alert[]>('alerts_take', { how_many: 500 })
    if (!list.length) return
    const results: (Alert & { how: How })[] = []
    let trouble: string | null = null, next = 0
    try {
      const token = await accessToken(a)
      await Promise.all(Array.from({ length: Math.min(AT_ONCE, list.length) }, async () => {
        while (next < list.length) {
          const x = list[next++]
          const r = await tell(a, token, x)
          results.push({ ...x, how: r.how })
          trouble = r.trouble ?? trouble
        }
      }))
    } catch (e) {
      trouble = e instanceof BadKey ? e.message : 'Google\'s login couldn\'t be reached.'
      for (const x of list.slice(results.length)) results.push({ ...x, how: 'later' })
    }
    await db('alerts_done', { results, trouble })
    if (!results.some((r) => r.how === 'later')) continue
    if (busy === WAITS.length) return // the next message tries again
    await new Promise((ok) => setTimeout(ok, WAITS[busy++] * 1000))
  }
}

/** Looks at the key and tells the database, which notes alerts only while there is one that works. */
async function check() {
  let ready = false, trouble: string | null = null
  try {
    await accessToken(account(), true)
    ready = true
  } catch (e) {
    trouble = e instanceof BadKey ? e.message : 'Google couldn\'t be reached. Please try again.'
    if (!(e instanceof BadKey)) return { ready, trouble } // nothing is known about the key, so nothing changes
  }
  await db('alerts_ready', { url: `${BASE}/functions/v1/chat-alert`, ready, trouble })
  return { ready, trouble }
}

// Supabase lets the work go on after the answer, so the database never waits.
declare const EdgeRuntime: { waitUntil?: (p: Promise<unknown>) => void } | undefined
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return reply(405, { error: 'Not allowed.' })
  const body = await req.json().catch(() => null) as { check?: unknown } | null
  try {
    if (body?.check === true) return reply(200, await check())
    const work = run().catch((e) => console.error(String(e)))
    if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil?.(work)
    return reply(202, { ok: true })
  } catch (e) {
    console.error(String(e))
    return reply(500, { error: 'Something went wrong. Please try again.' })
  }
})

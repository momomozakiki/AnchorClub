// AnchorClub: admin password reset (Supabase Edge Function "admin-reset-password").
//
// The Reset password button on the admin Clients page calls this function. It:
//   1. checks that the caller is logged in and is an approved admin,
//   2. refuses to reset your own password or another admin's,
//   3. turns on must_change_password, so the member must choose a new password at next login,
//   4. gives the member a random temporary password,
//   5. logs the member out on every phone and computer,
//   6. writes "password reset by <admin>" to the change log,
//   7. sends the temporary password back once, for the admin to send on WhatsApp.
// The temporary password is never stored or logged anywhere.
//
// It runs on Supabase, not in the browser, because only the project's secret key may set
// another member's password. Supabase gives this function that key itself: it is never in
// this repository or the website. Setup: README, "Admin password reset".
import { createClient } from 'jsr:@supabase/supabase-js@2'

// The site sends the member's login token, so any web address may call it: without an admin's token it does nothing.
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const reply = (status: number, body: Record<string, string>) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const DB_UPDATE_NEEDED = 'Database update needed: run supabase/migrations/006_password_reset.sql in the Supabase SQL Editor.'
const TRY_AGAIN = 'Could not reset the password. Please try again.'

// Same as src/domain/tempPassword.ts (kept in one file here so it can be pasted into the Supabase editor).
// No 0 O o 1 l I, so the password is easy to read and type from a phone screen.
const ALPHABET = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'
function makeTempPassword(): string {
  const limit = 256 - (256 % ALPHABET.length) // skip bytes above this, so every character is equally likely
  const byte = new Uint8Array(1)
  for (;;) {
    const chars: string[] = []
    while (chars.length < 12) {
      crypto.getRandomValues(byte)
      if (byte[0] < limit) chars.push(ALPHABET[byte[0] % ALPHABET.length])
    }
    const pw = [chars.slice(0, 4), chars.slice(4, 8), chars.slice(8)].map((g) => g.join('')).join('-')
    if (/[a-z]/.test(pw) && /[A-Z]/.test(pw) && /[0-9]/.test(pw)) return pw
  }
}

// Supabase provides its keys to every Edge Function: the new SUPABASE_SECRET_KEYS and SUPABASE_PUBLISHABLE_KEYS (JSON lists
// of named keys), or the older SUPABASE_SERVICE_ROLE_KEY and SUPABASE_ANON_KEY.
const secretKey = () => keyFrom('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY')
const publicKey = () => keyFrom('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_ANON_KEY')
function keyFrom(list: string, older: string): string {
  const keys = Deno.env.get(list)
  if (keys) {
    try {
      const named = JSON.parse(keys) as Record<string, string>
      const key = named.default ?? Object.values(named)[0]
      if (typeof key === 'string' && key) return key
    } catch { /* fall through to the older key */ }
  }
  const legacy = Deno.env.get(older)
  if (legacy) return legacy
  throw new Error(`${older} is not available to the function`)
}

type Member = { id: string; email: string; is_admin: boolean; status: string }

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return reply(405, { error: 'Not allowed.' })

  try {
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '')
    if (!token) return reply(401, { error: 'Please log in again.' })

    const db = createClient(Deno.env.get('SUPABASE_URL')!, secretKey(), {
      auth: { persistSession: false, autoRefreshToken: false },
    })

    // 1. Who is calling? Supabase Auth checks the token itself.
    const { data: who, error: whoError } = await db.auth.getUser(token)
    if (whoError || !who.user) return reply(401, { error: 'Please log in again.' })

    const body = await req.json().catch(() => ({})) as { memberId?: unknown }
    const memberId = typeof body.memberId === 'string' ? body.memberId : ''
    if (!UUID.test(memberId)) return reply(400, { error: 'Member not found.' })

    const pick = 'id, email, is_admin, status'
    const caller = (await db.from('profiles').select(pick).eq('id', who.user.id).maybeSingle()).data as Member | null
    if (!caller?.is_admin || caller.status !== 'approved') return reply(403, { error: 'Only admins can reset passwords.' })
    // Roles and permissions (014) and two-step login (022): the admin also needs "Reset a member's password", and their second
    // step when they have one. Asked with the caller's OWN login, because only that says whether the code was typed.
    const asCaller = createClient(Deno.env.get('SUPABASE_URL')!, publicKey(), {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: `Bearer ${token}` } },
    })
    const allowed = await asCaller.rpc('has_perm', { k: 'members.reset_password' })
    if (allowed.error) {
      console.error('has_perm failed', allowed.error.code, allowed.error.message)
      return reply(500, { error: TRY_AGAIN })
    }
    if (allowed.data !== true) return reply(403, { error: "You don't have permission to reset passwords. If you use two-step login, log in with your code first." })

    // 2. Never your own password (use Change password on the Profile page) or another admin's.
    if (memberId === caller.id) return reply(400, { error: 'To change your own password, use Change password on your Profile page.' })
    const member = (await db.from('profiles').select(pick).eq('id', memberId).maybeSingle()).data as Member | null
    if (!member) return reply(404, { error: 'Member not found.' })
    if (member.is_admin) return reply(400, { error: "Admins' passwords can't be reset here. The main admin can reset one in Supabase." })
    if (member.status !== 'approved') return reply(400, { error: 'Approve this member before resetting their password.' })

    // 3. Flag first: if the next step fails, the member still logs in with their old password
    //    and is simply asked to choose a new one.
    const flag = await db.from('profiles').update({ must_change_password: true }).eq('id', member.id)
    if (flag.error) {
      const missing = flag.error.code === 'PGRST204' || flag.error.code === '42703'
      return reply(500, { error: missing ? DB_UPDATE_NEEDED : TRY_AGAIN })
    }

    // 4. The new temporary password.
    const password = makeTempPassword()
    const set = await db.auth.admin.updateUserById(member.id, { password })
    if (set.error) {
      console.error('updateUserById failed', set.error.message)
      return reply(500, { error: TRY_AGAIN })
    }

    // 4b. Remember the temporary password's hash (never the password), so "must change password" only
    //     turns off once the member has really chosen a new one (supabase/migrations/011_security_hardening.sql).
    const recorded = await db.rpc('record_password_reset', { target: member.id })
    if (recorded.error) console.error('record_password_reset failed', recorded.error.code, recorded.error.message)

    // 5. Log the member out everywhere, so nobody stays logged in with the old password
    //    (needs supabase/migrations/007_reset_logs_out.sql). If this step fails the reset
    //    itself still worked, and the admin is told.
    const ended = await db.rpc('end_member_sessions', { target: member.id })
    if (ended.error) console.error('end_member_sessions failed', ended.error.code, ended.error.message)

    // 6. Change log. The password itself is never written anywhere.
    const logged = await db.from('member_changes').insert({
      changed_by: caller.id, changed_by_email: caller.email,
      member_id: member.id, member_email: member.email, field: 'password', new_value: 'reset',
    })
    if (logged.error) console.error('change log failed', logged.error.message) // the reset itself still worked

    // 7. Shown once to the admin.
    return reply(200, { password, loggedOut: ended.error ? 'no' : 'yes' })
  } catch (e) {
    console.error(e)
    return reply(500, { error: TRY_AGAIN })
  }
})

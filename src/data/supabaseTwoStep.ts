import type { SupabaseClient } from '@supabase/supabase-js'
import type { TwoStep, TwoStepBackend, TwoStepPerson } from '../domain/twoStep'

const STEP_022 = 'Database update needed: run supabase/migrations/022_two_step_login.sql in the Supabase SQL Editor.'
const WORDS: Record<string, string> = {
  mfa_verification_failed: 'Wrong code. Type the newest 6 digits, and check that your phone sets its time by itself.',
  mfa_verification_rejected: 'Wrong code. Type the newest 6 digits.',
  mfa_challenge_expired: 'That took too long. Please type the newest code.',
  mfa_totp_enroll_not_enabled: 'Two-step login is turned off in Supabase (Authentication, Multi-Factor). Turn on "Authenticator app" there first.',
  mfa_totp_verify_not_enabled: 'Two-step login is turned off in Supabase (Authentication, Multi-Factor). Turn on "Authenticator app" there first.',
  insufficient_aal: 'Log in with the code from your authenticator app first.',
  over_request_rate_limit: 'Too many tries. Please wait a minute.',
}
const say = (e: { code?: string; message: string }) => new Error(WORDS[e.code ?? ''] ?? e.message)

/** Two-step login over Supabase's own login service (the codes) and the functions of database step 022 (what they are worth). */
export function supabaseTwoStep(sb: SupabaseClient): TwoStepBackend & { twoStepMe(): Promise<TwoStep | null> } {
  type Answer = { ok?: boolean; message?: string; [k: string]: unknown }
  async function ask(fn: string, args?: Record<string, unknown>): Promise<Answer | null> {
    const { data, error } = await sb.rpc(fn, args)
    if (error?.code === 'PGRST202') return null
    if (error) throw new Error(error.message)
    const r = data as Answer | null
    if (!r?.ok) throw new Error(r?.message ?? 'Something went wrong. Please try again.')
    return r
  }
  async function must(fn: string, args?: Record<string, unknown>): Promise<Answer> {
    const r = await ask(fn, args)
    if (!r) throw new Error(STEP_022)
    return r
  }
  const phones = async (status: 'verified' | 'unverified') => {
    const { data, error } = await sb.auth.mfa.listFactors()
    if (error) throw say(error)
    return data.all.filter((f) => f.factor_type === 'totp' && f.status === status)
  }

  return {
    async twoStepMe() {
      const r = await ask('two_step_me')
      if (!r?.staff) return null
      return { on: !!r.on, required: !!r.required, setUp: !!r.set_up, done: !!r.done, due: r.due as TwoStep['due'], codesLeft: Number(r.codes_left), phones: r.phones as TwoStep['phones'] }
    },
    async startTwoStep(phoneName) {
      // One that was started and never finished would only be in the way.
      for (const f of await phones('unverified')) await sb.auth.mfa.unenroll({ factorId: f.id })
      const taken = new Set((await phones('verified')).map((f) => f.friendly_name))
      let name = phoneName.trim() || 'Phone'
      for (let n = 2; taken.has(name); n++) name = `${phoneName.trim() || 'Phone'} ${n}`
      const { data, error } = await sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: name, issuer: 'AnchorClub' })
      if (error) throw say(error)
      const qr = data.totp.qr_code
      const svg = qr.slice(qr.indexOf('<')) // written out again, so no character in it can end the address early
      return { id: data.id, qr: qr.includes('<') ? `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}` : qr, secret: data.totp.secret }
    },
    async verifyTwoStep(code, id) {
      const ids = id ? [id] : (await phones('verified')).map((f) => f.id)
      if (!ids.length) throw new Error('No phone is set up for this account.')
      let last: Error | null = null
      for (const factorId of ids) { // with two phones, either one's code will do
        const { error } = await sb.auth.mfa.challengeAndVerify({ factorId, code })
        if (!error) return
        last = say(error)
        if (error.code !== 'mfa_verification_failed' && error.code !== 'mfa_verification_rejected') break
      }
      throw last
    },
    async newRecoveryCodes() { return (await must('two_step_codes_new')).codes as string[] },
    async recoverTwoStep(code) { return Number((await must('two_step_recover', { code })).codes_left) },
    async removePhone(id) { await must('two_step_remove', { factor_id: id }) },
    async twoStepStaff() {
      const r = await ask('two_step_staff')
      if (!r) return null
      type Row = Omit<TwoStepPerson, 'setUp' | 'codesLeft' | 'canHelp'> & { set_up: boolean; codes_left: number; can_help: boolean }
      return {
        on: !!r.on, required: !!r.required, changedAt: r.changed_at as string | null, changedBy: r.changed_by as string | null, canRequire: !!r.can_require,
        staff: (r.staff as Row[]).map(({ set_up, codes_left, can_help, ...p }) => ({ ...p, setUp: set_up, codesLeft: codes_left, canHelp: can_help })),
      }
    },
    async helpTwoStep(id, reason) { await must('two_step_help', { target: id, reason }) },
    async requireTwoStep(on, reason) { await must('two_step_require', { turn_on: on, reason }) },
  }
}

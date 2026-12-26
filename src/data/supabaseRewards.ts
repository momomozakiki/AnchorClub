import type { SupabaseClient } from '@supabase/supabase-js'
import { Refusal } from '../domain/requestKey'
import type { Claim, CounterClaim, PartnerUse, PointReason, RewardsBackend, RewardsDesk, RewardsHome } from '../domain/rewards'

const STEP_019 = 'Database update needed: run supabase/migrations/019_club_rewards.sql in the Supabase SQL Editor.'

type Answer = { ok?: boolean; error?: string; message?: string; [k: string]: unknown }

/** Calls a points function, which answers { ok, error, message, ... } and never raises. Null: the function isn't there.
 *  Without args it only reads. */
export async function askPoints(sb: SupabaseClient, fn: string, args?: Record<string, unknown>): Promise<Answer | null> {
  const { data, error } = await sb.rpc(fn, args)
  if (error?.code === 'PGRST202') return null
  // No code, or a bare web status, is from something between us and the database. The points may have moved.
  if (error && (!error.code || /^[25]\d\d$/.test(error.code))) throw new Refusal('network', !args ? 'Couldn’t reach AnchorClub. Check your connection and try again.' : 'Couldn’t reach AnchorClub, so this may have been saved. Check your connection. Trying the same again is safe: it can’t be done twice.')
  if (error) throw new Refusal('server', error.message)
  const r = data as Answer | null
  if (!r?.ok) throw new Refusal(r?.error ?? 'server', r?.message ?? 'Something went wrong. Please try again.')
  return r
}

/** Club rewards and partner offers over the functions of database step 019. */
export function supabaseRewards(sb: SupabaseClient): RewardsBackend {
  async function must(fn: string, args: Record<string, unknown>): Promise<Answer> {
    const r = await askPoints(sb, fn, args)
    if (!r) throw new Refusal('server', STEP_019)
    return r
  }
  return {
    async rewardsHome() { return (await askPoints(sb, 'rewards_list')) as RewardsHome | null },
    async rewardsMe() {
      const { data, error } = await sb.rpc('rewards_me')
      return error || !data?.ok ? { open: 0, counter: null } : { open: Number(data.open), counter: data.counter } // only for the menu: never a reason for an error
    },
    async swapReward(id, rev, pin, key) { return (await must('reward_swap', { target: id, seen_rev: rev, pin, idem_key: key })) as unknown as { balance: number; claim: Claim } },
    async useRewardNow(id) { return (await must('reward_use_now', { target: id })).claim as Claim },
    async cancelReward(id, reason) { await must('reward_cancel', { target: id, reason }) },
    async lookAtCode(code) { return (await must('reward_code_look', { code })).claim as CounterClaim },
    async confirmCode(code) { return (await must('reward_code_use', { code })).claim as Claim },
    async recentClaims(find) { return (await must('reward_claims_recent', { find: find.trim() || null })).claims as (CounterClaim | PartnerUse)[] },
    async rewardsDesk() { return (await askPoints(sb, 'rewards_manage')) as RewardsDesk | null },
    async saveReward(id, rev, content) { await must('reward_save', { target: id, seen_rev: rev, content }) },
    async savePartner(id, content) { await must('partner_save', { target: id, content }) },
    async pointReasons() {
      const r = await askPoints(sb, 'point_reasons_list')
      return r && (r.reasons as PointReason[])
    },
    async savePointReason(id, label, usualPoints, on) { await must('point_reason_save', { target: id, reason_label: label, usual_points: usualPoints, turn_on: on }) },
    async setPointsPin(password, pin) {
      if (!await askPoints(sb, 'points_set_pin', { password, new_pin: pin })) throw new Refusal('server', 'Points aren’t set up yet.')
    },
  }
}

import type { SupabaseClient } from '@supabase/supabase-js'
import type { Business, DealsHome, IntroductionsBackend, IntroductionsHome, StaffDeals, StaffIntroductions } from '../domain/introductions'
import { codeOf, Refusal } from '../domain/requestKey'
import { askPoints } from './supabaseRewards'

const STEP_020 = 'Database update needed: run supabase/migrations/020_introductions_deals.sql in the Supabase SQL Editor.'

/** Introductions and deal records over the functions of database step 020. */
export function supabaseIntroductions(sb: SupabaseClient): IntroductionsBackend {
  async function must(fn: string, args: Record<string, unknown>) {
    const r = await askPoints(sb, fn, args)
    if (!r) throw new Refusal('server', STEP_020)
    return r
  }
  /** These only read, so a lost answer needs no warning that something may have been saved. */
  const list = async <T>(fn: string, args?: Record<string, unknown>) => (await askPoints(sb, fn, args).catch((e: unknown) => {
    throw codeOf(e) === 'network' ? new Refusal('network', 'Couldn’t reach AnchorClub. Check your connection and try again.') : e
  })) as T | null

  return {
    async introductionsMe() {
      // Only for the menu: never a reason for an error.
      const { data, error } = await sb.rpc('introductions_me')
      return error || !data?.ok ? { introductions: 0, deals: 0, any: false } : (data as Business)
    },
    myIntroductions: () => list<IntroductionsHome>('introductions_mine'),
    async startIntroduction(one, two, why, contact, key) { await must('introduction_start', { one, two, why, contact, request_key: key }) },
    async acceptIntroduction(id, contact) { return (await must('introduction_accept', { target: id, contact })).state as 'open' | 'met' },
    async closeIntroduction(id, reason) { await must('introduction_close', { target: id, reason: reason || null }) },
    async thankFor(id, words) { await must('introduction_thank', { target: id, words: words || null }) },
    allIntroductions: (find) => list<StaffIntroductions>('introductions_all', { find: find.trim() || null }),
    myDeals: () => list<DealsHome>('deals_mine'),
    async saveDeal(deal, introductionId, c, key) {
      await must('deal_save', { target: deal?.id ?? null, introduction: introductionId, seen_rev: deal?.rev ?? null, content: c, request_key: key })
    },
    async answerDeal(id, rev, decision, reason) { await must('deal_answer', { target: id, seen_rev: rev, decision, reason: reason || null }) },
    allDeals: (from, to) => list<StaffDeals>('deals_all', { from_day: from || null, to_day: to || null }),
    async manageDeal(id, rev, { action, ...content }) { await must('deal_manage', { target: id, seen_rev: rev, action, content }) },
  }
}

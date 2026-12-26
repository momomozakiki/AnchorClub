import type { SupabaseClient } from '@supabase/supabase-js'
import type { CloseAccountBackend, Closed, Closing, MyClosing } from '../domain/closeAccount'
import { Refusal } from '../domain/requestKey'
import { askPoints } from './supabaseRewards'

const STEP_032 = 'Database update needed: run supabase/migrations/032_close_account.sql in the Supabase SQL Editor.'

/** Asking for an account to be deleted, over the functions of database step 032. */
export function supabaseClose(sb: SupabaseClient): CloseAccountBackend {
  async function must(fn: string, args?: Record<string, unknown>) { if (!(await askPoints(sb, fn, args))) throw new Refusal('server', STEP_032) }
  return {
    async myClosing() { return (await askPoints(sb, 'account_close_me')) as unknown as MyClosing | null },
    async askClosing(note) { await must('account_close_ask', { note }) },
    async stopClosing() { await must('account_close_stop') },
    async closings() {
      const r = await askPoints(sb, 'account_closings_list')
      return r && { asked: r.asked as Closing[], closed: r.closed as Closed[] }
    },
    async closeAccount(id, card) { await must('account_close_do', { member: id, card }) },
  }
}

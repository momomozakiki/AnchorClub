import type { SupabaseClient } from '@supabase/supabase-js'
import type { CompaniesBackend, CompanyField, CompanyState, CompanyToCheck, ListedCompany, OpenedCompany, OwnCompany } from '../domain/companies'

const STEP_018 = 'Database update needed: run supabase/migrations/018_member_companies.sql in the Supabase SQL Editor.'

/** Member companies over the functions of database step 018. They answer { ok, message, ... } and never raise. */
export function supabaseCompanies(sb: SupabaseClient): CompaniesBackend {
  type Answer = { ok?: boolean; message?: string; [k: string]: unknown }
  /** Null: the function isn't there, so step 018 hasn't been run. */
  async function ask(fn: string, args?: Record<string, unknown>): Promise<Answer | null> {
    const { data, error } = await sb.rpc(fn, args)
    if (error?.code === 'PGRST202') return null
    if (error) throw new Error(error.message)
    const r = data as Answer | null
    if (!r?.ok) throw new Error(r?.message ?? 'Something went wrong. Please try again.')
    return r
  }
  async function must(fn: string, args: Record<string, unknown>): Promise<Answer> {
    const r = await ask(fn, args)
    if (!r) throw new Error(STEP_018)
    return r
  }

  return {
    async listCompanies() {
      return (await ask('companies_list')) as { fields: CompanyField[]; companies: ListedCompany[] } | null
    },
    async openCompany(id) {
      return (await must('company_open', { target: id })) as unknown as { fields: CompanyField[]; company: OpenedCompany }
    },
    async myCompanies() {
      return (await ask('my_companies')) as { fields: CompanyField[]; limit: number; companies: OwnCompany[] } | null
    },
    async saveCompany(id, content) {
      return (await must('company_save', { target: id, content })).state as CompanyState
    },
    async showCompany(id, show) { await must('company_show', { target: id, show }) },
    async deleteCompany(id) { await must('company_delete', { target: id }) },
    async companiesWaiting() {
      const { data, error } = await sb.rpc('companies_waiting')
      return error ? 0 : Number(data ?? 0) // only a dot in the menu: never a reason for an error
    },
    async companiesToCheck() {
      const r = await ask('companies_to_check')
      if (!r) return null
      type Row = OwnCompany & Pick<CompanyToCheck, 'rev' | 'history'> & { sent_at: string; checked_at: string | null; checked_by: string | null
        owner: { name: string; member_no: number | null; status: string; me: boolean; email: string | null; phone: string | null } }
      return {
        fields: r.fields as CompanyField[],
        companies: (r.companies as Row[]).map(({ sent_at, checked_at, checked_by, owner: { member_no, status, ...owner }, ...c }) =>
          ({ ...c, sentAt: sent_at, checkedAt: checked_at, checkedBy: checked_by, owner: { ...owner, memberNo: member_no, approved: status === 'approved' } })),
      }
    },
    async checkCompany(id, rev, decision, reason) { await must('company_check', { target: id, seen_rev: rev, decision, reason: reason || null }) },
  }
}

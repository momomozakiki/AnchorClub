import type { SupabaseClient } from '@supabase/supabase-js'
import type { AppVersion, NewestApp, PhoneAppBackend } from '../domain/phoneApp'
import { Refusal } from '../domain/requestKey'
import { askPoints } from './supabaseRewards'

const STEP_026 = 'Database update needed: run supabase/migrations/026_phone_app.sql in the Supabase SQL Editor.'

/** The phone app's newest version over the functions of database step 026. */
export function supabasePhoneApp(sb: SupabaseClient): PhoneAppBackend {
  async function must(fn: string, args: Record<string, unknown>) { if (!(await askPoints(sb, fn, args))) throw new Refusal('server', STEP_026) }
  return {
    async phoneApp(platform) {
      const r = (await askPoints(sb, 'app_newest', { platform })) as unknown as NewestApp | null
      return r?.version ? r : null
    },
    async phoneApps() {
      const r = await askPoints(sb, 'app_versions_list')
      return r && { site: r.site as string | null, versions: r.versions as AppVersion[] }
    },
    async savePhoneApp(platform, v) {
      await must('app_version_set', v
        ? { platform, version: v.version.trim(), build: Number(v.build), link: v.link.trim(), notes: v.notes, print: v.print, oldest: Number(v.oldest) }
        : { platform, version: null, build: null, link: null, notes: null, print: null, oldest: null })
    },
    async saveSiteAddress(site) { await must('app_site_set', { site }) },
  }
}

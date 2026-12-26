import type { SupabaseClient } from '@supabase/supabase-js'
import type { ChatAlerts, ChatCareBackend, ChatHealth, ChatLogLine, ChatSettings, Report, ReportLine, StaffGroup, Stop, ChatTrial } from '../domain/chatCare'
import { Refusal } from '../domain/requestKey'
import { askPoints } from './supabaseRewards'

const STEP_024 = 'Database update needed: run supabase/migrations/024_chat_care.sql in the Supabase SQL Editor.'

/** The staff pages of chat over the functions of database step 024. Doing any of these twice changes nothing more. */
export function supabaseChat(sb: SupabaseClient): ChatCareBackend {
  async function must(fn: string, args: Record<string, unknown>) {
    const r = await askPoints(sb, fn, args)
    if (!r) throw new Refusal('server', STEP_024)
    return r
  }
  return {
    async chatReportsOpen() {
      const { data, error } = await sb.rpc('chat_care_me')
      return error || !data?.ok ? 0 : (data.reports as number)
    },
    async chatReports(closed, before) { return ((await askPoints(sb, 'chat_reports_list', { closed, before: before ?? null }))?.reports ?? null) as ReportLine[] | null },
    async chatReport(id) { return (await askPoints(sb, 'chat_report_open', { id })) as unknown as Report | null },
    async chatReporter(id) { const r = await must('chat_report_name', { id }); return { name: r.name as string, card: r.card as number | null } },
    async closeChatReport(id, outcome) { await must('chat_report_close', { id, outcome }) },
    async removeChatMessage(id) { await must('chat_message_remove', { id }) },
    async removeChatFile(message, reason) { await must('chat_file_remove', { message, reason, never: true }) },
    async chatStops() { return ((await askPoints(sb, 'chat_stops_list'))?.stops ?? null) as Stop[] | null },
    async stopInChat(person, days, reason) { await must('chat_stop', { person, days, reason }) },
    async letWriteAgain(person) { await must('chat_unstop', { person }) },
    async removeAllInChat(person, reason) { return (await must('chat_wipe', { person, reason })).removed as number },
    async chatGroups() {
      const r = await askPoints(sb, 'chat_groups_list')
      return r && { groups: r.groups as StaffGroup[], mayClose: r.may_close === true }
    },
    async closeChatGroup(chat, shut) { await must('chat_shut', { chat, shut }) },
    async chatSettings() { return (await askPoints(sb, 'chat_settings_get')) as unknown as ChatSettings | null },
    async saveChatSettings(s) { await must('chat_settings_set', { rules_on: s.rulesOn, rules: s.rules, contact: s.contact, again: s.again }) },
    async pauseChat(shut) { await must('chat_pause', { shut }) },
    async chatAlerts() { return (await askPoints(sb, 'chat_alerts_state')) as unknown as ChatAlerts | null },
    async checkChatAlerts() {
      const { data, error } = await sb.functions.invoke('chat-alert', { body: { check: true } })
      if (error || typeof data?.ready !== 'boolean') throw new Error('The sender isn\'t there yet, or can\'t be reached. How to set it up: docs/chat-alerts.md')
      return data as { ready: boolean; trouble: string | null }
    },
    async chatTrial() { return (await askPoints(sb, 'chat_trial_get')) as unknown as ChatTrial | null },
    async chatStaffKeep(keep) {
      if (keep === undefined) return ((await askPoints(sb, 'chat_staff_keep', {}))?.keep ?? null) as boolean | null
      return (await must('chat_staff_keep', { keep })).keep as boolean
    },
    async setChatTrial(on) { await must('chat_trial_set', { turn_on: on }) },
    async addToChatTrial(card) { return (await must('chat_trial_add', { card })).name as string },
    async takeOffChatTrial(person) { await must('chat_trial_remove', { person }) },
    async chatHealth() { return (await askPoints(sb, 'chat_health')) as unknown as ChatHealth | null },
    async chatLog(before) { return ((await askPoints(sb, 'chat_log_list', { before: before ?? null }))?.log ?? null) as ChatLogLine[] | null },
  }
}

// Pure business rules: no React, no Supabase, no fetch.
// Care and control for chat (database step 024): the staff pages. The website has no chat itself: messages live on the members' phones.
// The database is the real guard: every function there checks the permission, and whom a report is about, on every call.
import { can, type PermissionKey } from './permissions'

export const REPORT_REASONS = { rude: 'Rude or hurtful', spam: 'Spam or a scam', unsuitable: 'Not suitable for the club', other: 'Something else' } as const
export const CHAT_LIMITS = { reason: 200, rules: 4000, contact: 200 }
export const STOP_DAYS: { days: number | null; label: string }[] = [
  { days: 1, label: '1 day' }, { days: 7, label: '7 days' }, { days: 30, label: '30 days' }, { days: null, label: 'Until staff lift it' },
]

/** All times are milliseconds since 1970, as the phones get them. */
export interface ReportLine {
  id: string; at: number; chat: string; reason: keyof typeof REPORT_REASONS; shown: string; registered: string | null; card: number | null
  /** Open for more than 14 days. */
  late: boolean
  closed: number | null; closed_by: string | null; outcome: string | null
  /** How many others reported the same message. */
  same: number
  /** For "Show more". */
  cursor: string
}
export interface ReportItem { id: string; by: string | null; body: string; match: boolean | null; at: number; shown: string; registered: string | null; kind?: string; type?: string; name?: string | null; first?: string }
export interface Report extends Omit<ReportLine, 'late' | 'same' | 'cursor'> {
  note: string | null; message: string
  /** Null when the account is gone. */
  person: string | null
  /** The message is deleted or removed already. */
  gone: boolean
  stopped: { until: number | null; reason: string } | null
  may_name: boolean
  /** Null 90 days after closing. */
  items: ReportItem[] | null
}
export interface Stop { id: string; name: string; shown: string; card: number | null; until: number | null; reason: string; by: string | null; at: number; mine: boolean }
export interface StaffGroup { id: string; name: string; who: 'all' | 'staff'; opened: number; closed: number | null; last: number | null; owner: string | null; people: string[] }
export interface ChatSettings { paused: number | null; paused_by: string | null; rules_on: boolean; rules: string; rev: number; contact: string | null }
/** "New message" on closed phones (database step 025 and the function chat-alert). */
export interface ChatAlerts { on: boolean; ready: boolean; checked: number | null; sent: number | null; trouble: string | null; trouble_at: number | null; phones: number }
/** In one plain line: do alerts go out? */
export function alertsLine(a: ChatAlerts): string {
  if (!a.ready) return `Not set up yet. ${a.trouble ?? 'Press Check once the Firebase key is in Supabase.'} Chat works without them.`
  if (!a.on) return 'Set up, but turned off under Settings > Features.'
  const phones = a.phones === 1 ? '1 phone has' : `${a.phones} phones have`
  return a.trouble && (a.trouble_at ?? 0) > (a.sent ?? 0) ? `The last alert didn't go out. ${a.trouble}` : `Working. ${phones} them turned on.`
}
/** Who has chat while it is only for a trial group (database step 027). app: the app with chat is on their phone. */
export interface ChatTrial { on: boolean; people: { id: string; name: string; card: number | null; since: number; by: string | null; app: boolean }[] }
/** Counts only: does chat lose anything? */
export interface ChatHealth { phones: number; away: number; sent: number; waiting: number; late: number; soon: number; missed: number; oldest: number | null }
export function healthLine(h: ChatHealth): { good: boolean; text: string } {
  const n = (x: number, one: string, many: string) => `${x} ${x === 1 ? one : many}`
  if (h.soon) return { good: false, text: `${n(h.soon, 'message was', 'messages were')} not fetched for more than 23 days and will be dropped after 30. Ask everybody to open the app.` }
  if (h.missed) return { good: false, text: `${n(h.missed, 'phone was', 'phones were')} away for so long that some messages were dropped first. They will see "Some messages are missing".` }
  return { good: true, text: h.waiting ? `Nothing is lost. ${n(h.waiting, 'message waits', 'messages wait')} for a phone to open the app${h.late ? `, ${h.late} of them for more than a day` : ''}.` : 'Nothing is lost, and nothing waits.' }
}
export interface ChatLogLine { id: number; at: number; by: string | null; chat: string | null; what: string; person: string | null; note: string | null }

/** Null everywhere: database step 024 hasn't been run, or demo mode. */
export interface ChatCareBackend {
  /** Open reports this person may handle, for the red dot. Never an error. */
  chatReportsOpen(): Promise<number>
  chatReports(closed: boolean, before?: string): Promise<ReportLine[] | null>
  chatReport(id: string): Promise<Report | null>
  /** Super Admins and the Developer only, and it is written down. */
  chatReporter(id: string): Promise<{ name: string; card: number | null }>
  closeChatReport(id: string, outcome: string): Promise<void>
  removeChatMessage(id: string): Promise<void>
  /** The file of a message goes from every phone, and nobody can send it again (step 028). */
  removeChatFile(message: string, reason: string): Promise<void>
  chatStops(): Promise<Stop[] | null>
  stopInChat(person: string, days: number | null, reason: string): Promise<void>
  letWriteAgain(person: string): Promise<void>
  /** Everything this person wrote in the last 12 months, on every phone. Returns how many messages. */
  removeAllInChat(person: string, reason: string): Promise<number>
  chatGroups(): Promise<{ groups: StaffGroup[]; mayClose: boolean } | null>
  closeChatGroup(id: string, shut: boolean): Promise<void>
  chatSettings(): Promise<ChatSettings | null>
  /** again: everybody is asked to say yes once more. */
  saveChatSettings(s: { rulesOn: boolean; rules: string; contact: string; again: boolean }): Promise<void>
  pauseChat(shut: boolean): Promise<void>
  chatAlerts(): Promise<ChatAlerts | null>
  /** Asks the sender to try its key with Google. */
  checkChatAlerts(): Promise<{ ready: boolean; trouble: string | null }>
  chatLog(before?: number): Promise<ChatLogLine[] | null>
  // Database step 027. Null when it isn't there yet.
  chatTrial(): Promise<ChatTrial | null>
  setChatTrial(on: boolean): Promise<void>
  /** Do club chats stay on the phone of somebody who leaves the staff (step 030)? Null before that step. Pass a value to change it. */
  chatStaffKeep(keep?: boolean): Promise<boolean | null>
  /** By Earth Card ID No. Returns the member's name. */
  addToChatTrial(card: number): Promise<string>
  takeOffChatTrial(person: string): Promise<void>
  chatHealth(): Promise<ChatHealth | null>
}

type Holder = { permissions?: readonly string[]; isSuperAdmin?: boolean } | null | undefined
export type ChatTab = 'reports' | 'people' | 'groups' | 'settings' | 'log'
const KEYS: PermissionKey[] = ['chat.moderate', 'chat.settings', 'chat.open_groups']
/** Who sees Chat in the menu. */
export const opensChatCare = (me: Holder) => KEYS.some((k) => can(me, k))
/** The parts of the Chat page this person may open, in order. */
export function chatTabs(me: Holder): ChatTab[] {
  const care = can(me, 'chat.moderate')
  return [
    ...(care ? ['reports', 'people'] as const : []),
    ...(care || can(me, 'chat.open_groups') ? ['groups'] as const : []),
    ...(can(me, 'chat.settings') ? ['settings'] as const : []),
    ...(me?.isSuperAdmin ? ['log'] as const : []),
  ]
}
export const matchText = (m: boolean | null) =>
  m === true ? 'These are the words that were sent.' : m === false ? 'NOT the words that were sent.' : 'It can’t be checked whether these words were sent.'
/** What came with a message besides words. The files are on the phones, so the website only names them. */
export const fileText = (i: Pick<ReportItem, 'kind' | 'type' | 'name'>) =>
  !i.kind ? null : i.kind === 'voice' ? 'Voice message' : i.type?.startsWith('image/') ? 'Photo' : `Document: ${i.name || 'without a name'}`
export const longEnough = (words: string) => words.trim().length >= 3

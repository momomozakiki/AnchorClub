import type { ChatCareBackend } from '../domain/chatCare'
import { Refusal } from '../domain/requestKey'

/** Demo mode has no phones and so no chat: the staff pages say that, and nothing can be done there. */
export function demoChat(): ChatCareBackend {
  const none = async () => null
  const no = async (): Promise<never> => { throw new Refusal('not_ready', 'There is no chat in the demo.') }
  return {
    chatReportsOpen: async () => 0, chatReports: none, chatReport: none, chatStops: none, chatGroups: none, chatSettings: none, chatLog: none, chatAlerts: none, chatTrial: none, chatHealth: none, chatStaffKeep: none,
    chatReporter: no, closeChatReport: no, removeChatMessage: no, removeChatFile: no, stopInChat: no, letWriteAgain: no, removeAllInChat: no, closeChatGroup: no, saveChatSettings: no, pauseChat: no, checkChatAlerts: no, setChatTrial: no, addToChatTrial: no, takeOffChatTrial: no,
  }
}

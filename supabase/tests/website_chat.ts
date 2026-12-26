// The website's own code for the staff pages of chat, against the project where the phone app's test has just written a group and a report.
// Run by run_chat_app_tests.sh with GATE_PORT and PW from there.
import { config } from '../../src/config'
import { makeSupabaseBackend } from '../../src/data/supabaseBackend'
import { chatTabs } from '../../src/domain/chatCare'

Object.assign(config, { supabaseUrl: `http://127.0.0.1:${process.env.GATE_PORT}`, supabaseAnonKey: 'public' })
let bad = 0
const check = (name: string, ok: boolean, detail?: unknown) => { if (!ok) bad++; console.log(ok ? 'PASS' : 'FAIL', name, ok ? '' : JSON.stringify(detail ?? '')) }
const refused = async (p: Promise<unknown>) => { try { await p; return '' } catch (e) { return (e as Error).message } }
const site = makeSupabaseBackend(), pw = process.env.PW!

let me = await site.login('gallen@demo.test', pw)
check('an admin has reports, people and groups', chatTabs(me).join() === 'reports,people,groups', me.permissions)
check('the red dot', (await site.chatReportsOpen()) === 1)
const list = (await site.chatReports(false))!
check('the report from the app', list.length === 1 && list[0].registered === 'Bob Five' && list[0].chat === 'Live club' && !list[0].late, list)
const r = (await site.chatReport(list[0].id))!
check('every word the app sent along is the one that was sent', r.items!.length > 1 && r.items!.every((i) => i.match === true) && r.items!.find((i) => i.id === r.message)!.body === 'Something rude', r)
check('an admin may not see who reported', !r.may_name && (await refused(site.chatReporter(r.id))).includes('Super Admin'))
await site.removeChatMessage(r.message)
await site.stopInChat(r.person!, 7, 'Rude')
const after = (await site.chatReport(r.id))!
check('removed and stopped', after.gone && after.stopped!.reason === 'Rude', after)
check('a reason is needed', (await refused(site.stopInChat(r.person!, 7, ''))).includes('reason'))
check('the list of stopped people', (await site.chatStops())![0].name === 'Bob Five')
await site.letWriteAgain(r.person!)
check('lifted', (await site.chatStops())!.length === 0)
await site.closeChatReport(r.id, 'Talked to him')
check('closed', (await site.chatReportsOpen()) === 0 && (await site.chatReports(true))![0].outcome === 'Talked to him')
const g = (await site.chatGroups())!
check('groups, without the button to close', g.groups[0].name === 'Live club' && g.groups[0].people.includes('Bob Five') && !g.mayClose, g)
check('an admin has no settings and no log', (await refused(site.chatSettings())) !== '' && (await refused(site.chatLog())) !== '')

me = await site.login('boss@demo.test', pw)
check('a Super Admin has everything', chatTabs(me).length === 5)
check('who reported, and it is in the log', (await site.chatReporter(r.id)).name === 'Amy Four' && (await site.chatLog())![0].what === 'who reported was opened')
const s = (await site.chatSettings())!
await site.saveChatSettings({ rulesOn: true, rules: s.rules, contact: 'Ask Gallen', again: true })
const t = (await site.chatSettings())!
check('rules and contact are saved, everybody is asked again', t.contact === 'Ask Gallen' && t.rev === s.rev + 1 && t.rules === s.rules, t)
const alerts = (await site.chatAlerts())!
check('alerts: not set up, and Check says so', alerts.on && !alerts.ready && alerts.phones === 1 && (await refused(site.checkChatAlerts())).includes('isn\'t there yet'), alerts)
await site.pauseChat(true)
check('paused, with who did it', (await site.chatSettings())!.paused_by === 'Boss Two')
await site.pauseChat(false)
await site.closeChatGroup(g.groups[0].id, true)
check('a group closed from outside', (await site.chatGroups())!.groups[0].closed !== null)
check('everything one person wrote', (await site.removeAllInChat(r.person!, 'Asked for it')) > 0)
await site.login('amy@demo.test', pw)
check('a member gets nothing', (await site.chatReportsOpen()) === 0 && (await refused(site.chatReports(false))) !== '' && (await refused(site.pauseChat(true))) !== '')
console.log(bad ? `${bad} failed` : 'All website chat checks passed')
process.exit(bad ? 1 : 0)

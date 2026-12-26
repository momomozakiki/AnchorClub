import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { backend } from '../data/backend'
import type { Profile } from '../data/types'
import { alertsLine, fileText, healthLine, CHAT_LIMITS, chatTabs, longEnough, matchText, REPORT_REASONS, STOP_DAYS, type ChatAlerts, type ChatHealth, type ChatTrial, type ChatLogLine, type ChatSettings, type ChatTab, type Report, type ReportLine, type StaffGroup, type Stop } from '../domain/chatCare'
import { newsDate } from '../domain/news'
import { inputClass, linkClass, type Msg } from './businessTabs'
import { Alert, Button, Card } from './kit'

// The staff pages of chat (database step 024). The website has no chat: messages are only on the members' phones, and staff see
// the ones that were reported. The database checks every call again.

const tabText: Record<ChatTab, string> = { reports: 'Reports', people: 'Stopped people', groups: 'Groups', settings: 'Settings', log: 'Log' }
const day = (at: number) => newsDate(new Date(at).toISOString())
const moment = (at: number) => new Date(at).toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
const card = (no: number | null) => (no === null ? '' : `, Earth Card ID No. ${String(no).padStart(8, '0')}`)
const NOT_READY = backend.mode === 'demo' ? 'There is no chat in the demo.' : 'Chat’s staff pages show after database step 024 is run (supabase/migrations/024_chat_care.sql).'
const redButton = '!border-red-300 !text-red-700 hover:!bg-red-50'

/** Loads one list, and again after each change. null: not there yet. */
function useLoad<T>(load: () => Promise<T | null>, setMsg: (m: Msg | null) => void) {
  const [data, setData] = useState<T | null>(null)
  const again = useCallback(() => load().then((d) => (d ? setData(d) : setMsg({ kind: 'info', text: NOT_READY }))).catch((e) => setMsg({ kind: 'error', text: (e as Error).message })), [load, setMsg])
  useEffect(() => { again() }, [again])
  return [data, again, setData] as const
}

type Do = (act: () => Promise<unknown>, done: string) => Promise<boolean>
type PartProps = { me: Profile; run: Do; busy: boolean; setMsg: (m: Msg | null) => void }

export function ChatStaffPage({ me, path, onChanged }: { me: Profile; path: string; onChanged: () => void }) {
  const [msg, setMsg] = useState<Msg | null>(null)
  const [busy, setBusy] = useState(false)
  const tabs = chatTabs(me)
  const [, , , part, id] = path.split('/')                     // /admin/chat/<part>/<id>
  const on: ChatTab = part === 'report' ? 'reports' : tabs.includes(part as ChatTab) ? (part as ChatTab) : tabs[0]
  useEffect(() => { setMsg(null) }, [path])

  const run: Do = async (act, done) => {
    setBusy(true); setMsg(null)
    try { await act(); setMsg({ kind: 'success', text: done }); onChanged(); return true }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }); return false }
    finally { setBusy(false); window.scrollTo(0, 0) }
  }
  const p = { me, run, busy, setMsg }
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Chat</h1>
        <p className="mt-1 text-sm text-slate-600">Members chat in the phone app, and messages stay on their phones. Here staff see what was reported, and look after the groups.</p>
      </div>
      <nav aria-label="Chat" className="flex flex-wrap gap-1 rounded-xl bg-slate-200/70 p-1">
        {tabs.map((t) => (
          <a key={t} href={t === tabs[0] ? '#admin/chat' : `#admin/chat/${t}`} aria-current={t === on ? 'page' : undefined}
            className={`rounded-lg px-3 py-2 text-sm font-semibold ${t === on ? 'bg-white text-brand-900 shadow-sm' : 'text-slate-600 hover:text-slate-900'}`}>{tabText[t]}</a>
        ))}
      </nav>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {part === 'report' && id ? <OneReport key={id} id={id} {...p} />
        : on === 'reports' ? <Reports {...p} /> : on === 'people' ? <People {...p} /> : on === 'groups' ? <Groups {...p} /> : on === 'settings' ? <Settings {...p} /> : <Log {...p} />}
    </div>
  )
}

const Empty = ({ children }: { children: ReactNode }) => <p className="text-sm text-slate-600">{children}</p>
const Loading = () => <p className="text-slate-500">Loading…</p>

function Reports({ setMsg }: PartProps) {
  const [closed, setClosed] = useState(false)
  const load = useCallback(() => backend.chatReports(closed), [closed])
  const [list, , setList] = useLoad<ReportLine[]>(load, setMsg)
  const [more, setMore] = useState(true)
  async function next() {
    try {
      const l = await backend.chatReports(closed, list!.at(-1)!.cursor)
      setList([...list!, ...(l ?? [])]); setMore((l?.length ?? 0) === 50)
    } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
  }
  return (
    <section className="space-y-4">
      <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={closed} onChange={(e) => { setList(null); setMore(true); setClosed(e.target.checked) }} /> Show closed reports</label>
      {!list && <Loading />}
      {list?.length === 0 && <Empty>{closed ? 'No closed reports.' : 'No open reports.'}</Empty>}
      <ul className="space-y-3">
        {list?.map((r) => (
          <li key={r.id}>
            <a href={`#admin/chat/report/${r.id}`} className="block rounded-2xl border border-slate-200 bg-white p-4 shadow-sm hover:border-brand-600">
              <p className="font-semibold">{REPORT_REASONS[r.reason]}{r.late && <span className="ml-2 rounded-full bg-love-50 px-2 py-0.5 text-xs text-love-700">Open for more than 14 days</span>}</p>
              <p className="text-sm break-words text-slate-600">{r.shown}{r.registered && r.registered !== r.shown && ` (registered as ${r.registered})`} in {r.chat}, {day(r.at)}{r.same > 0 && `. Reported ${r.same + 1} times`}</p>
              {r.closed && <p className="text-sm break-words text-slate-600">Closed {day(r.closed)} by {r.closed_by}: {r.outcome}</p>}
            </a>
          </li>
        ))}
      </ul>
      {list && list.length > 0 && list.length % 50 === 0 && more && <Button variant="ghost" onClick={next}>Show more</Button>}
    </section>
  )
}

function OneReport({ id, me, run, busy, setMsg }: PartProps & { id: string }) {
  const load = useCallback(() => backend.chatReport(id), [id])
  const [r, again] = useLoad<Report>(load, setMsg)
  const [name, setName] = useState<string | null>(null)
  const [asking, setAsking] = useState<'stop' | 'close' | 'wipe' | 'file' | null>(null)
  const act = async (f: () => Promise<unknown>, done: string) => { if (await run(f, done)) { setAsking(null); await again() } }
  if (!r) return <><a href="#admin/chat" className={linkClass}>‹ All reports</a><Loading /></>
  const reported = r.items?.find((i) => i.id === r.message)
  return (
    <section className="space-y-4">
      <a href="#admin/chat" className={linkClass}>‹ All reports</a>
      <Card className="space-y-1 !p-5 text-sm">
        <h2 className="text-lg font-semibold">{REPORT_REASONS[r.reason]}</h2>
        <p className="text-slate-600">{r.chat}, {moment(r.at)}</p>
        {r.note && <p className="break-words">“{r.note}”</p>}
        <p className="break-words">About: <b>{r.shown}</b>{r.registered && r.registered !== r.shown && `, registered as ${r.registered}`}{card(r.card)}</p>
        {r.stopped && <p>Stopped from writing {r.stopped.until ? `until ${day(r.stopped.until)}` : 'until staff lift it'}: {r.stopped.reason}</p>}
        <p>{name ? `Reported by ${name}. It is noted that you looked.` : 'Reported by a member.'}</p>
        {r.may_name && !name && <button type="button" className={linkClass} disabled={busy} onClick={() => run(async () => { const x = await backend.chatReporter(id); setName(x.name + card(x.card)) }, 'The name shows below. It is noted that you looked.')}>Show who reported (this is noted)</button>}
        {r.closed && <p className="break-words">Closed {day(r.closed)} by {r.closed_by}: {r.outcome}</p>}
      </Card>
      <h2 className="font-semibold">The message and what was around it</h2>
      {!r.items && <Empty>The words are gone. They are kept for 90 days after a report is closed.</Empty>}
      <ul className="space-y-2">
        {r.items?.map((i) => (
          <li key={i.id} className={`rounded-2xl border bg-white p-4 text-sm ${i.id === r.message ? 'border-2 border-love-500' : 'border-slate-200'}`}>
            {i.id === r.message && <p className="mb-1 text-xs font-semibold text-love-700">Reported message{r.gone && ', removed from the chat'}</p>}
            <p className="text-xs text-slate-500"><b className="text-slate-800">{i.shown}</b>, {moment(i.at)}</p>
            {fileText(i) && <p className="break-words font-medium">{fileText(i)}</p>}
            {i.body && <p className="break-words whitespace-pre-line">{i.body}</p>}
            {i.first && <p className="mt-1 break-words whitespace-pre-line italic">Before it was edited: {i.first}</p>}
            <p className={`mt-1 text-xs ${i.match ? 'text-slate-500' : 'font-semibold text-red-700'}`}>{matchText(i.match)}</p>
          </li>
        ))}
      </ul>
      {reported && fileText(reported) && <Empty>Files are only on the phones. To see or hear this one, open the report in the phone app.</Empty>}
      <div className="flex flex-wrap gap-2">
        {!r.gone && <Button disabled={busy} onClick={() => confirm('Remove this message from the chat on every phone?') && act(() => backend.removeChatMessage(r.message), 'Message removed. Each phone drops it the next time it connects.')}>Remove message</Button>}
        {reported && fileText(reported) && <Button variant="ghost" className={redButton} disabled={busy} onClick={() => setAsking('file')}>Remove the file everywhere</Button>}
        {r.person && !r.stopped && <Button variant="ghost" className={redButton} disabled={busy} onClick={() => setAsking('stop')}>Stop this person</Button>}
        {r.person && me.isSuperAdmin && <Button variant="ghost" className={redButton} disabled={busy} onClick={() => setAsking('wipe')}>Remove everything they wrote</Button>}
        {!r.closed && <Button variant="ghost" disabled={busy} onClick={() => setAsking('close')}>Close report</Button>}
      </div>
      {asking === 'stop' && <StopForm name={r.shown} busy={busy} onCancel={() => setAsking(null)} onStop={(days, why) => act(() => backend.stopInChat(r.person!, days, why), `${r.shown} can’t write in chat now.`)} />}
      {asking === 'close' && <Words label="What was done?" yes="Close report" busy={busy} onCancel={() => setAsking(null)} onYes={(w) => act(() => backend.closeChatReport(id, w), 'Report closed. Its words are deleted after 90 days.')} />}
      {asking === 'file' && <Words label="Why remove this file from every phone and every group? This can’t be undone, and nobody can send it again." yes="Remove the file" busy={busy} onCancel={() => setAsking(null)}
        onYes={(w) => act(() => backend.removeChatFile(r.message, w), 'File removed. Each phone drops it the next time it connects.')} />}
      {asking === 'wipe' && <Words label={`Why remove everything ${r.shown} wrote in the last 12 months, in every group and on every phone? This can’t be undone.`} yes="Remove everything" busy={busy} onCancel={() => setAsking(null)}
        onYes={(w) => act(async () => { await backend.removeAllInChat(r.person!, w) }, `Everything ${r.shown} wrote is removed. Each phone drops it the next time it connects.`)} />}
    </section>
  )
}

function Words({ label, yes, busy, onYes, onCancel, children }: { label: string; yes: string; busy: boolean; onYes: (words: string) => void; onCancel: () => void; children?: ReactNode }) {
  const [words, setWords] = useState('')
  return (
    <form className="max-w-xl space-y-3 rounded-2xl border border-slate-200 bg-white p-4" onSubmit={(e) => { e.preventDefault(); onYes(words.trim()) }}>
      {children}
      <label className="block text-sm font-medium">{label}<input autoFocus value={words} maxLength={CHAT_LIMITS.reason} onChange={(e) => setWords(e.target.value)} className={`${inputClass} mt-1`} /></label>
      <div className="flex gap-2"><Button type="submit" disabled={busy || !longEnough(words)}>{yes}</Button><Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button></div>
    </form>
  )
}

function StopForm({ name, busy, onStop, onCancel }: { name: string; busy: boolean; onStop: (days: number | null, why: string) => void; onCancel: () => void }) {
  const [days, setDays] = useState<number | null>(7)
  return (
    <Words label="Why? Only staff see it." yes={`Stop ${name}`} busy={busy} onCancel={onCancel} onYes={(w) => onStop(days, w)}>
      <p className="text-sm text-slate-600">They can read, and write in no chat. They are told until when, and not why.</p>
      <fieldset className="flex flex-wrap gap-4 text-sm"><legend className="sr-only">For how long</legend>
        {STOP_DAYS.map((d) => <label key={d.label} className="flex items-center gap-1.5"><input type="radio" name="days" checked={days === d.days} onChange={() => setDays(d.days)} />{d.label}</label>)}
      </fieldset>
    </Words>
  )
}

function People({ run, busy, setMsg }: PartProps) {
  const [list, again] = useLoad<Stop[]>(backend.chatStops, setMsg)
  if (!list) return <Loading />
  return (
    <section className="space-y-4">
      <Empty>Who can’t write in chat right now. To stop somebody, open a report, or tap the person in the phone app.</Empty>
      {!list.length && <Empty>Nobody is stopped.</Empty>}
      <ul className="space-y-3">
        {list.map((s) => (
          <li key={s.id}><Card className="flex flex-wrap items-center justify-between gap-3 !p-4 text-sm">
            <div className="min-w-0 break-words"><b>{s.name}</b>{card(s.card)}<p className="text-slate-600">{s.until ? `Until ${day(s.until)}` : 'Until staff lift it'}: {s.reason}. By {s.by}, {day(s.at)}</p></div>
            {s.mine && <Button variant="ghost" disabled={busy} onClick={async () => { if (await run(() => backend.letWriteAgain(s.id), `${s.name} can write again.`)) await again() }}>Let them write again</Button>}
          </Card></li>
        ))}
      </ul>
    </section>
  )
}

function Groups({ run, busy, setMsg }: PartProps) {
  const [data, again] = useLoad<{ groups: StaffGroup[]; mayClose: boolean }>(backend.chatGroups, setMsg)
  if (!data) return <Loading />
  return (
    <section className="space-y-4">
      <Empty>Every group and who is in it. What is written isn’t shown to anybody outside the group. Groups are opened and changed in the phone app.</Empty>
      {!data.groups.length && <Empty>No groups yet.</Empty>}
      <ul className="space-y-3">
        {data.groups.map((g) => (
          <li key={g.id}><Card className="space-y-1 !p-4 text-sm">
            <p className="break-words"><b className="text-base">{g.name}</b>{g.closed && <span className="ml-2 rounded-full bg-slate-100 px-2 py-0.5 text-xs font-semibold text-slate-600">Closed {day(g.closed)}</span>}</p>
            <p className="text-slate-600">Run by {g.owner ?? 'nobody'}. {g.who === 'staff' ? 'Only staff write' : 'Everyone writes'}. {g.last ? `Last message ${day(g.last)}` : 'No messages yet'}.</p>
            <details><summary className="cursor-pointer font-medium text-brand-700">{g.people.length === 1 ? '1 person' : `${g.people.length} people`}</summary><p className="mt-1 break-words">{g.people.join(', ')}</p></details>
            {data.mayClose && <button type="button" className={`text-sm font-medium underline ${g.closed ? 'text-brand-700' : 'text-red-700'}`} disabled={busy}
              onClick={async () => {
                if (!g.closed && !confirm(`Close ${g.name}? Nobody can write in it. It can be opened again for 30 days, then it is gone.`)) return
                if (await run(() => backend.closeChatGroup(g.id, !g.closed), g.closed ? `${g.name} is open again.` : `${g.name} is closed.`)) await again()
              }}>{g.closed ? 'Open again' : 'Close this group'}</button>}
          </Card></li>
        ))}
      </ul>
    </section>
  )
}

function Settings({ run, busy, setMsg }: PartProps) {
  const [s, again, setS] = useLoad<ChatSettings>(backend.chatSettings, setMsg)
  const [ask, setAsk] = useState(false)
  if (!s) return <Loading />
  async function save(e: FormEvent) {
    e.preventDefault()
    if (await run(() => backend.saveChatSettings({ rulesOn: s!.rules_on, rules: s!.rules, contact: s!.contact ?? '', again: ask }), 'Saved. The phones have it within a minute.')) { setAsk(false); await again() }
  }
  return (
    <section className="space-y-6">
      <Card className="space-y-2 !p-5">
        <h2 className="text-lg font-semibold">Pause all chat</h2>
        <p className="text-sm text-slate-600">{s.paused ? `Paused ${moment(s.paused)} by ${s.paused_by}. Nobody can write. Everybody can read.` : 'For an emergency: nobody can write until you turn it off. Everybody can still read.'}</p>
        <Button variant={s.paused ? 'primary' : 'ghost'} className={s.paused ? '' : redButton} disabled={busy}
          onClick={async () => { if ((s.paused || confirm('Pause all chat? Nobody in the club can write until it is turned on again.')) && await run(() => backend.pauseChat(!s.paused), s.paused ? 'Chat is on again.' : 'All chat is paused.')) await again() }}>
          {s.paused ? 'Turn chat on again' : 'Pause all chat'}</Button>
      </Card>
      <Trial run={run} busy={busy} />
      <FormerStaff run={run} busy={busy} />
      <Alerts run={run} busy={busy} />
      <form onSubmit={save}><Card className="space-y-4 !p-5">
        <h2 className="text-lg font-semibold">Chat rules and contact</h2>
        <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-1" checked={s.rules_on} onChange={(e) => setS({ ...s, rules_on: e.target.checked })} /><span>Everybody reads the rules and says yes before their first message.</span></label>
        <label className="block text-sm font-medium">The rules<textarea value={s.rules} rows={9} maxLength={CHAT_LIMITS.rules} onChange={(e) => setS({ ...s, rules: e.target.value })} className={`${inputClass} mt-1`} /></label>
        <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-1" checked={ask} onChange={(e) => setAsk(e.target.checked)} /><span>Ask everybody again. For a change that matters, not for a small correction. Until they say yes they can read, but not write.</span></label>
        <label className="block text-sm font-medium">Whom to ask about chat<input value={s.contact ?? ''} maxLength={CHAT_LIMITS.contact} placeholder="For example: WhatsApp the club at +65 …" onChange={(e) => setS({ ...s, contact: e.target.value })} className={`${inputClass} mt-1`} />
          <span className="mt-1 block text-xs font-normal text-slate-500">Members see it with the rules and in Chat settings. Empty: nothing shows.</span></label>
        <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save'}</Button>
      </Card></form>
    </section>
  )
}

/** What stays on the phone of somebody who leaves the staff. Shows nothing while the database doesn't have it. */
function FormerStaff({ run, busy }: Pick<PartProps, 'run' | 'busy'>) {
  const [keep, setKeep] = useState<boolean | null>(null)
  useEffect(() => { backend.chatStaffKeep().then(setKeep).catch(() => {}) }, [])
  if (keep === null) return null
  const turn = async () => {
    if (!keep && !confirm('Let people who leave the staff keep the club chats they had?')) return
    let now = keep
    if (await run(async () => { now = (await backend.chatStaffKeep(!keep)) ?? keep }, keep ? 'From now on these chats go from their phone.' : 'From now on these chats stay on their phone.')) setKeep(now)
  }
  return (
    <Card className="space-y-3 !p-5">
      <h2 className="text-lg font-semibold">When somebody leaves the staff</h2>
      <p className="text-sm text-slate-600">{keep ? 'Club chats and one-to-one chats with members stay on their phone. Nothing new reaches them.' : 'Club chats and one-to-one chats with members go from their phone, the next time it connects.'}</p>
      <Button variant="ghost" disabled={busy} onClick={turn}>{keep ? 'Take them from the phone instead' : 'Let them keep them'}</Button>
    </Card>
  )
}

/** Chat for a trial group first, and whether messages get through. Shows nothing while the database doesn't have it. */
function Trial({ run, busy }: Pick<PartProps, 'run' | 'busy'>) {
  const [t, setT] = useState<ChatTrial | null>(null)
  const [h, setH] = useState<ChatHealth | null>(null)
  const [no, setNo] = useState('')
  const load = () => Promise.all([backend.chatTrial().then(setT), backend.chatHealth().then(setH)]).catch(() => {})
  useEffect(() => { load() }, [])
  if (!t) return null
  const line = h && healthLine(h)
  return (
    <>
      <Card className="space-y-3 !p-5">
        <h2 className="text-lg font-semibold">Trial group</h2>
        <p className="text-sm text-slate-600">{t.on ? 'Only staff and the members below have chat. For everybody else it looks as if chat were off.' : 'Off: every member with the new app has chat. Turn it on to let a few members try it first.'}</p>
        <Button variant={t.on ? 'primary' : 'ghost'} disabled={busy}
          onClick={async () => { if (confirm(t.on ? 'Open chat to every member?' : `Chat only for staff and ${t.people.length} members?`) && await run(() => backend.setChatTrial(!t.on), t.on ? 'Chat is open to everybody.' : 'Chat is only for the trial group.')) await load() }}>
          {t.on ? 'Open chat to everybody' : 'Only for a trial group'}</Button>
        <form className="flex flex-wrap items-end gap-2" onSubmit={async (e) => { e.preventDefault(); if (/^[0-9 ]{1,12}$/.test(no) && await run(() => backend.addToChatTrial(Number(no.replaceAll(' ', ''))), 'Added.')) { setNo(''); await load() } }}>
          <label className="block text-sm font-medium">Add a member by Earth Card ID No.<input value={no} inputMode="numeric" maxLength={12} placeholder="00000012" onChange={(e) => setNo(e.target.value)} className={`${inputClass} mt-1`} /></label>
          <Button type="submit" disabled={busy || !no.trim()}>Add</Button>
        </form>
        <ul className="divide-y divide-slate-100 text-sm">
          {t.people.map((p) => (
            <li key={p.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span>{p.name}{card(p.card)}<span className="block text-xs text-slate-500">{p.app ? 'Has chat on their phone.' : 'Not in the app yet.'}</span></span>
              <button type="button" className={linkClass} disabled={busy} onClick={async () => { if (await run(() => backend.takeOffChatTrial(p.id), `${p.name} is off the list.`)) await load() }}>Take off</button>
            </li>
          ))}
        </ul>
      </Card>
      {h && line && (
        <Card className="space-y-2 !p-5">
          <h2 className="text-lg font-semibold">Do messages get through?</h2>
          <p className={`text-sm font-medium ${line.good ? 'text-emerald-700' : 'text-red-700'}`}>{line.text}</p>
          <p className="text-sm text-slate-600">In the last 7 days: {h.sent} messages, {h.phones} phones in use. {h.away ? `${h.away} not opened for more than a week.` : ''}</p>
        </Card>
      )}
    </>
  )
}

/** "New message" on closed phones. Shows nothing while the database doesn't have it. */
function Alerts({ run, busy }: Pick<PartProps, 'run' | 'busy'>) {
  const [a, setA] = useState<ChatAlerts | null>(null)
  const load = useCallback(() => backend.chatAlerts().then(setA, () => setA(null)), [])
  useEffect(() => { void load() }, [load])
  if (!a) return null
  return (
    <Card className="space-y-2 !p-5">
      <h2 className="text-lg font-semibold">Alerts on phones</h2>
      <p className="text-sm text-slate-600">{alertsLine(a)}{a.sent && ` The last one went out ${moment(a.sent)}.`}</p>
      <Button variant="ghost" disabled={busy} onClick={async () => { await run(async () => { const r = await backend.checkChatAlerts(); if (!r.ready) throw new Error(r.trouble ?? 'It doesn\'t work yet.') }, 'The key works. Alerts go out.'); await load() }}>Check</Button>
    </Card>
  )
}

function Log({ setMsg }: PartProps) {
  const load = useCallback(() => backend.chatLog(), [])
  const [list, , setList] = useLoad<ChatLogLine[]>(load, setMsg)
  const [more, setMore] = useState(true)
  if (!list) return <Loading />
  async function next() {
    try {
      const l = await backend.chatLog(list!.at(-1)!.id)
      setList([...list!, ...(l ?? [])]); setMore((l?.length ?? 0) === 100)
    } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
  }
  return (
    <section className="space-y-4">
      <Empty>What was done in chat, by whom. Kept for 12 months. It never holds what somebody wrote or who reported.</Empty>
      {!list.length && <Empty>Nothing yet.</Empty>}
      <ul className="divide-y divide-slate-100 rounded-2xl border border-slate-200 bg-white text-sm">
        {list.map((l) => <li key={l.id} className="px-4 py-3 break-words"><span className="text-xs text-slate-500">{moment(l.at)}</span><br /><b>{l.by ?? 'The database'}</b>: {l.what}{l.person && `, ${l.person}`}{l.chat && ` (${l.chat})`}{l.note && `. ${l.note}`}</li>)}
      </ul>
      {list.length > 0 && list.length % 100 === 0 && more && <Button variant="ghost" onClick={next}>Show more</Button>}
    </section>
  )
}

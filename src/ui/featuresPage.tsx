import { useEffect, useState } from 'react'
import { backend } from '../data/backend'
import type { FeatureSwitch } from '../domain/features'
import { newsDate } from '../domain/news'
import { Alert, Button, Card } from './kit'

// Settings > Features: one switch for each feature, for everybody at once. The list comes from the database.
// A switch asks for a reason first, because it changes what every member sees. The database checks everything again.
export function FeaturesPage({ onChanged }: { onChanged: () => void }) {
  const [list, setList] = useState<FeatureSwitch[] | null>(null)
  const [missing, setMissing] = useState(false)
  // The key of the switch being changed.
  const [asking, setAsking] = useState<string | null>(null)
  const [reason, setReason] = useState('')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)

  const load = () => backend.listFeatures()
    .then((l) => { if (l) setList(l); else setMissing(true) })
    .catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load() }, [])

  const ask = (key: string) => { setMsg(null); setReason(''); setAsking(key) }
  async function change(f: FeatureSwitch) {
    if (reason.trim().length < 3) { setMsg({ kind: 'error', text: 'Give a reason (at least 3 characters). It is kept with the change.' }); return }
    setBusy(true); setMsg(null)
    try {
      await backend.setFeature(f.key, !f.on, reason.trim())
      setAsking(null); setReason('')
      await load()
      onChanged()
      setMsg({ kind: 'success', text: `${f.label} is now ${f.on ? 'off' : 'on'} for everybody.` })
    } catch (e) {
      setMsg({ kind: 'error', text: (e as Error).message })
    } finally { setBusy(false) }
  }

  if (missing) return <Alert kind="info">Features show after database step 017 is run (supabase/migrations/017_feature_switches.sql).</Alert>
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Features</h1>
        <p className="mt-1 text-sm text-slate-600">Off means off for everybody, on the website and in the phone app. Nothing is deleted, and it comes back when you turn it on.</p>
      </div>
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {!list && !msg && <p className="text-slate-500">Loading…</p>}
      <ul className="space-y-4">
        {list?.map((f) => (
          <li key={f.key}>
            <Card className="!p-5">
              <div className="flex items-start justify-between gap-4">
                <div className="min-w-0">
                  <h2 className="text-lg font-semibold">{f.label}</h2>
                  <p className="mt-1 text-sm text-slate-600">When off: {f.about}</p>
                  {f.changedAt && <p className="mt-1 break-words text-xs text-slate-500">Turned {f.on ? 'on' : 'off'} {newsDate(f.changedAt)} by {f.changedBy ?? 'somebody'}{f.reason && `: ${f.reason}`}</p>}
                </div>
                <button type="button" role="switch" aria-checked={f.on} aria-label={f.label} disabled={busy} onClick={() => ask(f.key)}
                  className="flex shrink-0 items-center gap-2 rounded-lg p-1 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600">
                  <span className={`text-sm font-semibold ${f.on ? 'text-emerald-700' : 'text-slate-500'}`}>{f.on ? 'On' : 'Off'}</span>
                  <span aria-hidden="true" className={`flex h-7 w-12 items-center rounded-full p-1 transition ${f.on ? 'justify-end bg-emerald-600' : 'justify-start bg-slate-300'}`}>
                    <span className="size-5 rounded-full bg-white shadow" />
                  </span>
                </button>
              </div>
              {asking === f.key && (
                <form className="mt-4 space-y-2 border-t border-slate-100 pt-4" onSubmit={(e) => { e.preventDefault(); change(f) }}>
                  <label htmlFor={`reason-${f.key}`} className="block text-sm font-medium">Why are you turning {f.label} {f.on ? 'off' : 'on'}?</label>
                  <input id={`reason-${f.key}`} autoFocus value={reason} maxLength={200} onChange={(e) => setReason(e.target.value)}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:text-sm" />
                  <div className="flex flex-wrap gap-2">
                    <Button type="submit" disabled={busy}>{busy ? 'Saving…' : `Turn ${f.on ? 'off' : 'on'} for everybody`}</Button>
                    <Button type="button" variant="ghost" disabled={busy} onClick={() => setAsking(null)}>Cancel</Button>
                  </div>
                </form>
              )}
            </Card>
          </li>
        ))}
      </ul>
    </div>
  )
}

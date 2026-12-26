import { useEffect, useState, type FormEvent } from 'react'
import { config } from '../config'
import { backend } from '../data/backend'
import { newsDate } from '../domain/news'
import { draftOf, draftProblem, PLATFORMS, type AppDraft, type AppVersion, type NewestApp, type Platform } from '../domain/phoneApp'
import { Alert, Button, Card, Field } from './kit'

/** #app: how to get the phone app. Everybody may open it. */
export function PhoneAppPage() {
  const [apps, setApps] = useState<Record<Platform, NewestApp | null> | null>(null)
  const [problem, setProblem] = useState('')
  useEffect(() => {
    Promise.all(PLATFORMS.map((p) => backend.phoneApp(p.key))).then(([android, iphone]) => setApps({ android, iphone })).catch((e) => setProblem((e as Error).message))
  }, [])
  const android = apps?.android, iphone = apps?.iphone
  return (
    <div className="mx-auto max-w-2xl space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Get the phone app</h1>
        <p className="mt-1 text-sm text-slate-600">Your card, your points and chat. Log in with the same email and password as here.</p>
      </div>
      {problem && <Alert kind="error">{problem}</Alert>}
      {!apps && !problem && <p className="text-slate-500">Loading…</p>}
      {apps && (
        <>
          <Card className="space-y-4">
            <h2 className="text-lg font-semibold">Android</h2>
            {!android ? <p className="text-sm text-slate-600">There is no app to download right now. This website works on your phone too.</p> : (
              <>
                <a href={android.link} rel="noopener" className="inline-block rounded-lg bg-brand-600 px-5 py-3 font-medium text-white hover:bg-brand-700">Download version {android.version}</a>
                <ol className="list-decimal space-y-2 pl-5 text-sm">
                  <li>Open this page on your phone and tap Download.</li>
                  <li>Open the file. Your phone asks once if this browser may install apps: allow it, then tap Install.</li>
                  <li>Open {config.brandName} and log in.</li>
                </ol>
                <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">Do you have the app already? Install the new one over it. Don't remove the old one first: your chats are kept only on your phone and would be gone.</p>
                <WhatsNew app={android} />
              </>
            )}
          </Card>
          <Card className="space-y-4">
            <h2 className="text-lg font-semibold">iPhone</h2>
            {iphone ? (
              <>
                <a href={iphone.link} rel="noopener" className="inline-block rounded-lg bg-brand-600 px-5 py-3 font-medium text-white hover:bg-brand-700">Get version {iphone.version}</a>
                <WhatsNew app={iphone} />
              </>
            ) : <p className="text-sm text-slate-600">There is no iPhone app yet. Open this website in Safari, tap Share, then Add to Home Screen. Chat is only in the app.</p>}
          </Card>
        </>
      )}
    </div>
  )
}

function WhatsNew({ app }: { app: NewestApp }) {
  return (
    <div className="space-y-2 text-sm text-slate-600">
      {app.notes && <p className="whitespace-pre-line"><b>What is new.</b> {app.notes}</p>}
      <p className="text-xs">From {newsDate(app.at)}.</p>
      {app.print && <p className="text-xs break-all">To check the file, its SHA-256 is {app.print}</p>}
    </div>
  )
}

/** Settings > Phone app, for whoever may turn features on or off. */
export function PhoneAppSettings({ onChanged }: { onChanged: () => void }) {
  const [now, setNow] = useState<{ site: string | null; versions: AppVersion[] } | null>(null)
  const [missing, setMissing] = useState(false)
  const [problem, setProblem] = useState('')
  const load = () => backend.phoneApps().then((r) => { if (r) setNow(r); else setMissing(true) }).catch((e) => setProblem((e as Error).message))
  useEffect(() => { load() }, [])
  if (missing) return <Alert kind="info">This page works after database step 026 is run (supabase/migrations/026_phone_app.sql).</Alert>
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold">Phone app</h1>
        <p className="mt-1 text-sm text-slate-600">What you save here shows at once on the page <a href="#app" className="underline">Get the phone app</a>, and in older apps as "There is a newer version".</p>
      </div>
      {problem && <Alert kind="error">{problem}</Alert>}
      {!now && !problem && <p className="text-slate-500">Loading…</p>}
      {now && PLATFORMS.map((p) => {
        const was = now.versions.find((v) => v.platform === p.key)
        return <VersionForm key={p.key + (was?.at ?? '')} platform={p.key} name={p.name} was={was} onSaved={async () => { await load(); onChanged() }} />
      })}
      {now && <SiteForm key={now.site ?? ''} was={now.site ?? ''} onSaved={load} />}
    </div>
  )
}

type Msg = { kind: 'error' | 'success'; text: string } | null

function VersionForm({ platform, name, was, onSaved }: { platform: Platform; name: string; was?: AppVersion; onSaved: () => Promise<void> }) {
  const [d, setD] = useState<AppDraft>(draftOf(was))
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<Msg>(null)
  const field = (k: keyof AppDraft) => ({ id: `${platform}-${k}`, value: d[k], onChange: (e: { target: { value: string } }) => setD({ ...d, [k]: e.target.value }) })
  async function save(next: AppDraft | null) {
    const wrong = next && draftProblem(next, was)
    if (wrong) { setMsg({ kind: 'error', text: wrong }); return }
    if (next && Number(next.oldest) > (was?.oldest ?? 0) && !window.confirm(`Apps below number ${next.oldest} will ask for the update each time they open. Go on?`)) return
    if (!next && !window.confirm(`Offer no ${name} app any more?`)) return
    setBusy(true); setMsg(null)
    try { await backend.savePhoneApp(platform, next); await onSaved() } catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) } finally { setBusy(false) }
  }
  return (
    <Card>
      <h2 className="text-lg font-semibold">{name}</h2>
      <p className="mt-1 text-sm text-slate-600">{was ? `Version ${was.version} since ${newsDate(was.at)}, by ${was.by_email ?? 'somebody'}.` : 'Nothing is offered.'}</p>
      <form className="mt-4 space-y-3" onSubmit={(e: FormEvent) => { e.preventDefault(); save(d) }}>
        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="Version" placeholder="0.13.0" {...field('version')} />
          <Field label="Number" placeholder="14" inputMode="numeric" {...field('build')} />
          <Field label="Oldest number that is still fine" inputMode="numeric" {...field('oldest')} />
        </div>
        <Field label="Link to the file or the store" type="url" placeholder="https://" {...field('link')} />
        <Field label="SHA-256 of the file (you can leave it empty)" {...field('print')} />
        <label htmlFor={`${platform}-notes`} className="block text-sm font-medium text-slate-700">What is new</label>
        <textarea maxLength={500} rows={3} {...field('notes')} className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm" />
        {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
        <div className="flex flex-wrap gap-2">
          <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save'}</Button>
          {was && <Button type="button" variant="ghost" disabled={busy} onClick={() => save(null)}>Offer no {name} app</Button>}
        </div>
      </form>
    </Card>
  )
}

function SiteForm({ was, onSaved }: { was: string; onSaved: () => void }) {
  const [site, setSite] = useState(was)
  const [msg, setMsg] = useState<Msg>(null)
  async function save(e: FormEvent) {
    e.preventDefault()
    try { await backend.saveSiteAddress(site); onSaved(); setMsg({ kind: 'success', text: 'Saved.' }) } catch (err) { setMsg({ kind: 'error', text: (err as Error).message }) }
  }
  return (
    <Card>
      <h2 className="text-lg font-semibold">The website's address</h2>
      <p className="mt-1 text-sm text-slate-600">The app opens the website for the privacy notice. Change this after the website moves. Empty: the address the app was built with.</p>
      <form onSubmit={save} className="mt-4 flex flex-wrap items-end gap-3">
        <div className="min-w-56 flex-1"><Field id="site-address" label="Address" type="url" placeholder="https://" value={site} onChange={(e) => setSite(e.target.value)} /></div>
        <Button type="submit">Save</Button>
      </form>
      {msg && <div className="mt-3"><Alert kind={msg.kind}>{msg.text}</Alert></div>}
    </Card>
  )
}

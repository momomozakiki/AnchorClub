import { seesNews } from '../domain/features'
import { can } from '../domain/permissions'
import { useEffect, useState, type FormEvent } from 'react'
import { backend } from '../data/backend'
import { MSG, type NewsPost, type Profile } from '../data/types'
import { linkParts, newsDate, NEWS_BODY_MAX, NEWS_TITLE_MAX, validateNews, type NewsDraft } from '../domain/news'
import { config } from '../config'
import { Alert, Button, Card, Field } from './kit'
import newsLogo from '../assets/news-logo.svg'
import skyPhone from '../assets/sky-phone.webp'
import skyWide from '../assets/sky-wide.webp'

/** #news: News & Affairs 多管闲事. Approved members read; admins post, edit, pin and delete. */
export function NewsPage({ me, onSeen }: { me: Profile; onSeen: (latest: string | null) => void }) {
  const [posts, setPosts] = useState<NewsPost[] | null>(null)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success' | 'info'; text: string } | null>(null)
  // null: no form open; 'new': writing a new post; otherwise the post being edited.
  const [editing, setEditing] = useState<'new' | NewsPost | null>(null)

  const load = () => backend.listNews()
    .then((list) => {
      if (!list) { setMsg({ kind: 'info', text: MSG.newsNotSetUp }); setPosts([]); return }
      setPosts(list)
      onSeen(list.map((p) => p.createdAt).sort().at(-1) ?? null)
    })
    .catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load() }, [])

  async function act(fn: () => Promise<void>, done: string) {
    setMsg(null)
    try { await fn(); await load(); setMsg({ kind: 'success', text: done }) }
    catch (e) { setMsg({ kind: 'error', text: (e as Error).message }) }
  }
  const togglePin = (p: NewsPost) => act(() => backend.saveNews({ id: p.id, title: p.title, body: p.body, pinned: !p.pinned }), p.pinned ? 'Unpinned.' : 'Pinned to the top.')
  const remove = (p: NewsPost) => {
    if (!window.confirm(`Delete "${p.title}"? Members won't see it any more, and it can't be brought back.`)) return
    act(() => backend.deleteNews(p.id), 'Deleted.')
  }

  return (
    <div className="space-y-6">
      <NewsBanner />
      {!seesNews(me) && <Alert kind="info">News is off, so members can't see this page. You can still get posts ready.</Alert>}
      {can(me, 'news.post') && !editing && (
        <div className="flex justify-end"><Button onClick={() => { setMsg(null); setEditing('new') }}>+ New post</Button></div>
      )}
      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}
      {(can(me, 'news.post') || can(me, 'news.edit')) && editing && (
        <NewsForm key={editing === 'new' ? 'new' : editing.id} post={editing === 'new' ? null : editing}
          onCancel={() => setEditing(null)}
          onSaved={async (text) => { setEditing(null); await load(); setMsg({ kind: 'success', text }) }} />
      )}
      {posts === null && !msg && <p className="text-slate-500">Loading…</p>}
      {posts?.length === 0 && !msg && (
        <Card><p className="text-slate-600">No news yet.{can(me, 'news.post') && ' Press New post to share the first announcement.'}</p></Card>
      )}
      <ul className="space-y-4">
        {posts?.map((p) => (
          <li key={p.id}>
            <Card className="!p-5 md:!p-6">
              {p.pinned && <span className="mb-2 inline-block rounded-full bg-love-50 px-2.5 py-0.5 text-xs font-semibold text-love-700">Pinned</span>}
              <h2 className="text-lg font-semibold text-brand-900">{p.title}</h2>
              <p className="text-sm text-slate-500">
                {newsDate(p.createdAt)}
                {p.updatedAt && ` · edited ${newsDate(p.updatedAt)}`}
              </p>
              <p className="mt-3 whitespace-pre-line break-words text-slate-700">
                {linkParts(p.body).map((part, i) => part.href
                  ? <a key={i} href={part.href} target="_blank" rel="noopener noreferrer" className="text-brand-600 underline">{part.text}</a>
                  : <span key={i}>{part.text}</span>)}
              </p>
              {can(me, 'news.edit') && (
                <div className="mt-4 flex flex-wrap items-center gap-2 border-t border-slate-100 pt-3">
                  <p className="mr-auto text-xs text-slate-500">
                    Posted by {p.createdByName ?? 'an admin'}{p.updatedByName && `, edited by ${p.updatedByName}`}
                  </p>
                  <Button variant="ghost" onClick={() => { setMsg(null); setEditing(p); window.scrollTo(0, 0) }}>Edit</Button>
                  <Button variant="ghost" onClick={() => togglePin(p)}>{p.pinned ? 'Unpin' : 'Pin to top'}</Button>
                  <Button variant="ghost" className="!text-red-700" onClick={() => remove(p)}>Delete</Button>
                </div>
              )}
            </Card>
          </li>
        ))}
      </ul>
    </div>
  )
}

/** The page heading: the News logo on the same sky as the home page. */
function NewsBanner() {
  return (
    <section className="relative isolate overflow-hidden rounded-3xl bg-[#1b5fbf] text-white shadow-sm">
      <picture className="absolute inset-0 -z-10">
        <source media="(min-width: 640px)" srcSet={skyWide} />
        {/* The banner is short, so show the darker top of the sky. On phones the picture is flipped so its
            sun glow sits behind the logo, not behind the words. */}
        <img src={skyPhone} alt="" width={800} height={1000} className="h-full w-full object-cover object-top max-sm:-scale-x-100" />
      </picture>
      {/* A light navy veil keeps the white words readable on every screen (docs/brand/colours.md). */}
      <div aria-hidden="true" className="absolute inset-0 -z-10 bg-[#0a3c96]/30" />
      <div className="flex items-center gap-4 px-5 py-6 sm:gap-6 sm:px-8 sm:py-8 [text-shadow:0_2px_10px_rgb(10_50_120/0.35)]">
        <img src={newsLogo} alt="" width={96} height={96} className="size-20 shrink-0 drop-shadow-[0_3px_6px_rgb(10_50_120/0.3)] sm:size-24" />
        <div>
          <h1 className="text-2xl leading-tight font-extrabold sm:text-3xl">News &amp; Affairs</h1>
          <p lang="zh" className="text-2xl leading-tight font-bold sm:text-3xl">多管闲事</p>
          <p className="mt-1 text-sm text-sky-50 sm:text-base">{config.tagline}</p>
        </div>
      </div>
    </section>
  )
}

function NewsForm({ post, onCancel, onSaved }: { post: NewsPost | null; onCancel: () => void; onSaved: (msg: string) => void }) {
  const [d, setD] = useState<NewsDraft>({ title: post?.title ?? '', body: post?.body ?? '', pinned: post?.pinned ?? false })
  const [errs, setErrs] = useState<Record<string, string>>({})
  const [err, setErr] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault(); setErr('')
    const v = validateNews(d)
    setErrs(v)
    if (Object.keys(v).length) return
    setBusy(true)
    try { await backend.saveNews({ ...d, id: post?.id }); onSaved(post ? 'Saved.' : 'Posted. Members can see it now.') }
    catch (x) { setErr((x as Error).message) }
    finally { setBusy(false) }
  }

  return (
    <Card>
      <h2 className="text-lg font-semibold">{post ? 'Edit post' : 'New post'}</h2>
      <p className="mt-1 text-sm text-slate-600">Every approved member sees it on the News page. Web addresses become links.</p>
      <form onSubmit={submit} className="mt-4 space-y-4" noValidate>
        <Field id="news-title" label="Title" value={d.title} maxLength={NEWS_TITLE_MAX} error={errs.title}
          onChange={(e) => setD({ ...d, title: e.target.value })} />
        <div className="space-y-1">
          <label htmlFor="news-body" className="block text-sm font-medium text-slate-700">Announcement</label>
          <textarea id="news-body" rows={7} value={d.body} maxLength={NEWS_BODY_MAX} onChange={(e) => setD({ ...d, body: e.target.value })}
            aria-invalid={!!errs.body} aria-describedby="news-body-help"
            className={`w-full rounded-lg border px-3 py-2 text-base outline-none focus:ring-2 focus:ring-brand-600/40 md:text-sm ${errs.body ? 'border-red-400' : 'border-slate-300'}`} />
          <p id="news-body-help" className={`text-xs ${errs.body ? 'text-red-600' : 'text-slate-500'}`}>
            {errs.body ?? `${d.body.trim().length.toLocaleString('en')} of ${NEWS_BODY_MAX.toLocaleString('en')} characters`}
          </p>
        </div>
        <label className="flex items-center gap-2 text-sm text-slate-700">
          <input type="checkbox" checked={d.pinned} onChange={(e) => setD({ ...d, pinned: e.target.checked })} className="size-4 accent-brand-600" />
          Pin to the top
        </label>
        {err && <Alert kind="error">{err}</Alert>}
        <div className="flex flex-wrap gap-3">
          <Button type="submit" disabled={busy}>{busy ? 'Saving…' : post ? 'Save' : 'Post'}</Button>
          <Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>Cancel</Button>
        </div>
      </form>
    </Card>
  )
}

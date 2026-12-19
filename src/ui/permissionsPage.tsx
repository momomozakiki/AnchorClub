import { useEffect, useMemo, useState } from 'react'
import { backend } from '../data/backend'
import { groupLabel, ROLES, roleLabel, roleShort, type PermGroup, type PermissionChange, type PermissionGrid, type Role } from '../domain/permissions'
import { Alert, Button, Card } from './kit'

// Settings > Permissions: 30 permissions by 4 roles, like the Permissions page in ScaleDisplay-Army.
// Nothing is saved until Save, which asks for a reason and sends only the cells that changed.
// Locked cells show a padlock and say why instead of being hidden. The database checks everything again.
export function PermissionsPage() {
  const [grid, setGrid] = useState<PermissionGrid | null>(null)
  const [missing, setMissing] = useState(false)
  const [pending, setPending] = useState<Record<string, boolean>>({})
  const [reason, setReason] = useState('')
  const [asking, setAsking] = useState<'save' | 'reset' | null>(null)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState<{ kind: 'error' | 'success'; text: string } | null>(null)
  const [q, setQ] = useState('')

  const load = () => backend.permissionsGrid()
    .then((g) => { if (g) setGrid(g); else setMissing(true) })
    .catch((e) => setMsg({ kind: 'error', text: (e as Error).message }))
  useEffect(() => { load() }, [])

  const changes: PermissionChange[] = useMemo(() => {
    if (!grid) return []
    const out: PermissionChange[] = []
    for (const row of grid.rows) for (const r of ROLES) {
      const id = `${r}|${row.key}`
      if (id in pending && pending[id] !== row.cells[r].on) out.push({ role: r, key: row.key, on: pending[id] })
    }
    return out
  }, [grid, pending])

  if (missing) return <Alert kind="info">Permissions show after database step 014 is run (supabase/migrations/014_roles_permissions.sql).</Alert>
  if (!grid) return msg ? <Alert kind={msg.kind}>{msg.text}</Alert> : <p className="text-slate-500">Loading…</p>

  const valueOf = (r: Role, key: string) => pending[`${r}|${key}`] ?? grid.rows.find((x) => x.key === key)!.cells[r].on
  const toggle = (r: Role, key: string, on: boolean) => { setMsg(null); setPending({ ...pending, [`${r}|${key}`]: on }) }

  async function submit() {
    if (reason.trim().length < 3) { setMsg({ kind: 'error', text: 'Give a reason (at least 3 characters). It goes in the permission log.' }); return }
    setBusy(true); setMsg(null)
    try {
      const n = asking === 'reset' ? await backend.resetPermissions(reason.trim()) : await backend.savePermissions(changes, reason.trim())
      setPending({}); setReason(''); setAsking(null)
      await load()
      setMsg({ kind: 'success', text: n === 1 ? 'Saved 1 change.' : `Saved ${n} changes.` })
    } catch (e) {
      setMsg({ kind: 'error', text: (e as Error).message })
    } finally { setBusy(false) }
  }

  const groups = [...new Set(grid.rows.map((r) => r.group))] as PermGroup[]
  const match = (label: string) => label.toLowerCase().includes(q.trim().toLowerCase())

  return (
    <div className="space-y-6">
      <div>
        <p className="text-xs font-semibold uppercase tracking-wider text-brand-600">Admin</p>
        <h1 className="text-2xl font-bold">Permissions</h1>
        <p className="mt-1 text-sm text-slate-600">
          What each role can see and do. You're {roleLabel[grid.me] === 'Developer' ? 'the Developer' : `a ${roleLabel[grid.me]}`}
          {grid.me === 'developer' ? ', so you change the Super Admin, Admin and Member columns.' : ', so you change the Admin and Member columns.'}
          {' '}A padlock means the cell can't change; hold or hover over it to see why.
        </p>
        <a href="#admin/settings" className="mt-2 inline-block text-sm text-brand-700 underline">‹ Settings</a>
      </div>

      {msg && <Alert kind={msg.kind}>{msg.text}</Alert>}

      <Card className="!p-4 md:!p-6">
        <input aria-label="Search permissions" placeholder="Search permission…" value={q} onChange={(e) => setQ(e.target.value)}
          className="mb-3 w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:w-72 md:py-1.5 md:text-sm" />
        <div className="overflow-x-auto">
          <table className="w-full min-w-[34rem] border-separate border-spacing-0 text-sm">
            <thead>
              <tr>
                <th className="sticky left-0 border-b border-slate-200 bg-white px-2 py-2 text-left font-semibold">Permission</th>
                {ROLES.map((r) => (
                  <th key={r} scope="col" className="border-b border-slate-200 px-1 py-2 text-center font-semibold" title={roleLabel[r]}>
                    <span className="hidden sm:inline">{roleLabel[r]}</span><span className="sm:hidden">{roleShort[r]}</span>
                  </th>
                ))}
              </tr>
            </thead>
            {groups.map((g) => {
              const rows = grid.rows.filter((r) => r.group === g && match(r.label))
              if (!rows.length) return null
              return (
                <tbody key={g}>
                  <tr><th colSpan={5} scope="colgroup" className="bg-slate-50 px-2 py-1.5 text-left text-xs font-semibold uppercase tracking-wider text-slate-600">{groupLabel[g]}</th></tr>
                  {rows.map((row) => (
                    <tr key={row.key}>
                      <th scope="row" className="sticky left-0 border-b border-slate-100 bg-white px-2 py-2 text-left font-normal">{row.label}</th>
                      {ROLES.map((r) => {
                        const cell = row.cells[r]
                        const on = valueOf(r, row.key)
                        const changed = on !== cell.on
                        const fixed = !!cell.whyNot
                        return (
                          <td key={r} className={`border-b border-slate-100 px-1 py-2 text-center ${changed ? 'bg-amber-50' : ''}`}>
                            <label className="inline-flex items-center gap-1" title={cell.whyNot ?? undefined}>
                              <input type="checkbox" checked={on} disabled={fixed || busy}
                                aria-label={`${roleLabel[r]}: ${row.label}${cell.whyNot ? ` (${cell.whyNot})` : ''}`}
                                onChange={(e) => toggle(r, row.key, e.target.checked)}
                                className="size-4 accent-brand-600 disabled:opacity-60" />
                              {cell.lock && <span aria-hidden="true" className="text-xs text-slate-400">🔒</span>}
                            </label>
                          </td>
                        )
                      })}
                    </tr>
                  ))}
                </tbody>
              )
            })}
          </table>
        </div>

        <div className="mt-4 flex flex-col gap-3 border-t border-slate-200 pt-4">
          <p className="text-sm text-slate-600" aria-live="polite">
            {changes.length === 0 ? 'No unsaved changes.' : changes.length === 1 ? '1 unsaved change. Save asks for a reason, which goes in the permission log.' : `${changes.length} unsaved changes. Save asks for a reason, which goes in the permission log.`}
          </p>
          {asking ? (
            <div className="space-y-2">
              <label htmlFor="perm-reason" className="block text-sm font-medium">{asking === 'reset' ? 'Why put your columns back to the defaults?' : 'Why are you changing these?'}</label>
              <input id="perm-reason" value={reason} maxLength={200} onChange={(e) => setReason(e.target.value)} placeholder="For example: Gallen's team now approves sign-ups"
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-base md:text-sm" />
              <div className="flex flex-wrap gap-2">
                <Button onClick={submit} disabled={busy}>{busy ? 'Saving…' : asking === 'reset' ? 'Confirm reset' : 'Confirm save'}</Button>
                <Button variant="ghost" onClick={() => { setAsking(null); setReason('') }} disabled={busy}>Cancel</Button>
              </div>
            </div>
          ) : (
            <div className="flex flex-wrap gap-2">
              <Button onClick={() => setAsking('save')} disabled={!changes.length || busy}>Save</Button>
              <Button variant="ghost" onClick={() => { setPending({}); setMsg(null) }} disabled={!changes.length || busy}>Discard changes</Button>
              <Button variant="ghost" onClick={() => setAsking('reset')} disabled={changes.length > 0 || busy}
                title={changes.length ? 'Save or discard the unsaved changes first.' : undefined}>Reset to defaults</Button>
            </div>
          )}
        </div>
      </Card>
    </div>
  )
}

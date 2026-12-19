import { useEffect, useRef, useState, type PointerEvent, type ReactNode } from 'react'
import { MEMBER_COLUMNS, type MemberColumn, type Sort, type SortKey } from '../domain/memberTable'
import { Button } from './kit'

/** Press and hold (or right-click on a PC) calls onLong. Moving the finger, e.g. to scroll the table, cancels it.
 *  After a long press, the tap that follows is ignored (check wasLong() in onClick). The next press clears it. */
function useLongPress(onLong: () => void, ms = 500) {
  const timer = useRef<number | null>(null)
  const fired = useRef(false)
  const from = useRef<{ x: number; y: number } | null>(null)
  const clear = () => { if (timer.current !== null) { window.clearTimeout(timer.current); timer.current = null } }
  useEffect(() => clear, [])
  return {
    wasLong: () => { const f = fired.current; fired.current = false; return f },
    handlers: {
      onPointerDown: (e: PointerEvent) => {
        if (e.button !== 0) return
        fired.current = false
        from.current = { x: e.clientX, y: e.clientY }
        clear()
        timer.current = window.setTimeout(() => { timer.current = null; fired.current = true; onLong() }, ms)
      },
      onPointerMove: (e: PointerEvent) => {
        const f = from.current
        if (f && Math.hypot(e.clientX - f.x, e.clientY - f.y) > 10) clear()
      },
      onPointerUp: clear,
      onPointerLeave: clear,
      onPointerCancel: clear,
      // Android also sends this on a long press, and a PC on right-click: open once, and no browser menu.
      onContextMenu: (e: { preventDefault: () => void }) => {
        e.preventDefault()
        clear()
        if (!fired.current) { fired.current = true; onLong() }
      },
    },
  }
}

const arrow = (dir: 'asc' | 'desc') => (dir === 'asc' ? '▲' : '▼')

/** A table heading: tap to sort (when sortable), press and hold to choose columns. */
export function HeadCell({ label, tip, sortKey, sort, onSort, onLongPress, className = '', align = 'left' }: {
  label: string
  /** The full name, shown when the mouse rests on the heading (e.g. "Earth Card ID No." for Card ID). */
  tip?: string
  sortKey?: SortKey
  sort: Sort
  onSort: (k: SortKey) => void
  onLongPress: () => void
  className?: string
  align?: 'left' | 'right'
}) {
  const { wasLong, handlers } = useLongPress(onLongPress)
  const active = sortKey && sort?.key === sortKey ? sort.dir : null
  const inner = 'inline-flex select-none items-center gap-1 whitespace-nowrap [-webkit-touch-callout:none]'
  return (
    <th scope="col" aria-sort={active === 'asc' ? 'ascending' : active === 'desc' ? 'descending' : undefined}
      className={`border-b border-slate-200 bg-white px-3 py-2 text-xs font-semibold uppercase text-slate-500 ${align === 'right' ? 'text-right' : ''} ${className}`}>
      {sortKey ? (
        <button type="button" {...handlers}
          // A click from the keyboard (detail 0) always sorts; a tap that ends a press and hold doesn't.
          onClick={(e) => { if (e.detail !== 0 && wasLong()) return; onSort(sortKey) }}
          title={`${tip ? `${tip}. ` : ''}Tap to sort. Press and hold to show or hide columns.`} aria-label={tip ? `${label} (${tip})` : undefined}
          className={`${inner} rounded uppercase hover:text-slate-800 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${active ? 'text-brand-700' : ''}`}>
          {label}<span aria-hidden="true" className={`text-[0.6rem] ${active ? '' : 'opacity-0'}`}>{arrow(active ?? 'asc')}</span>
        </button>
      ) : (
        <span {...handlers} title={`${tip ? `${tip}. ` : ''}Press and hold to show or hide columns.`} className={inner}>{label}</span>
      )}
    </th>
  )
}

/** The list of columns with a tick each. Name is always shown. Opened from the Columns button or by holding a heading. */
export function ColumnsDialog({ shown, highlight, onToggle, onDefault, onClose }: {
  shown: MemberColumn[]
  /** The heading that was held, marked so the admin sees where they are. */
  highlight: MemberColumn | 'name' | null
  onToggle: (id: MemberColumn) => void
  onDefault: () => void
  onClose: () => void
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    return () => d?.close()
  }, [])
  const row = (key: string, label: ReactNode, control: ReactNode, marked: boolean) => (
    <li key={key}>
      <label className={`flex items-center gap-3 rounded-lg px-3 py-2.5 text-sm ${marked ? 'bg-brand-50 ring-1 ring-brand-100' : 'hover:bg-slate-50'}`}>
        {control}{label}
      </label>
    </li>
  )
  return (
    <dialog ref={ref} aria-labelledby="columns-title" onCancel={(e) => { e.preventDefault(); onClose() }}
      onClick={(e) => { if (e.target === ref.current) onClose() }} // tap outside closes
      className="m-auto w-[min(22rem,calc(100%-2rem))] rounded-2xl bg-white p-5 text-slate-900 shadow-xl backdrop:bg-slate-900/50">
      <h2 id="columns-title" className="text-lg font-semibold">Columns to show</h2>
      <p className="mt-1 text-sm text-slate-600">Your choice is kept on this phone or computer.</p>
      <ul className="mt-3 max-h-[60vh] space-y-0.5 overflow-y-auto">
        {row('name', <span>Name <span className="text-slate-500">(always shown)</span></span>,
          <input type="checkbox" checked disabled className="size-4 accent-brand-600" />, highlight === 'name')}
        {MEMBER_COLUMNS.map((c) => row(c.id, c.id === 'idNo' ? <span>{c.label} <span className="text-slate-500">(Earth Card ID No.)</span></span> : c.label,
          <input type="checkbox" checked={shown.includes(c.id)} onChange={() => onToggle(c.id)} className="size-4 accent-brand-600" />,
          highlight === c.id))}
      </ul>
      <div className="mt-4 flex justify-between gap-2">
        <Button variant="ghost" onClick={onDefault}>Reset to default</Button>
        <Button onClick={onClose}>Done</Button>
      </div>
    </dialog>
  )
}

/** A pop-up over the page with a title and a Close button. Esc or a tap outside also closes it.
 *  page: fills the whole screen like a page of its own, with a Back button at the top. */
export function Modal({ title, onClose, children, page = false, backLabel = 'Back' }: { title: ReactNode; onClose: () => void; children: ReactNode; page?: boolean; backLabel?: string }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (d && !d.open) d.showModal()
    return () => d?.close()
  }, [])
  if (page) return (
    <dialog ref={ref} aria-labelledby="modal-title" onCancel={(e) => { e.preventDefault(); onClose() }}
      className="m-0 h-[100dvh] max-h-none w-full max-w-none overflow-y-auto bg-slate-50 p-0 text-slate-900 backdrop:bg-slate-900/50">
      <div className="sticky top-0 z-10 border-b border-slate-200 bg-white/95 backdrop-blur">
        <div className="mx-auto flex max-w-2xl items-center gap-2 px-2 py-1.5">
          <button type="button" onClick={onClose}
            className="flex min-h-11 items-center gap-1 rounded-lg px-2 text-sm font-medium text-brand-700 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" className="size-5"><path d="M15 18l-6-6 6-6" /></svg>
            {backLabel}
          </button>
        </div>
      </div>
      <div className="mx-auto max-w-2xl px-4 pb-6 pt-3">
        <h2 id="modal-title" className="text-xl font-bold">{title}</h2>
        {children}
      </div>
    </dialog>
  )
  return (
    <dialog ref={ref} aria-labelledby="modal-title" onCancel={(e) => { e.preventDefault(); onClose() }}
      onClick={(e) => { if (e.target === ref.current) onClose() }}
      className="m-auto max-h-[calc(100dvh-2rem)] w-[min(32rem,calc(100%-2rem))] overflow-y-auto rounded-2xl bg-white p-5 text-slate-900 shadow-xl backdrop:bg-slate-900/50">
      <div className="flex items-start gap-3">
        <h2 id="modal-title" className="min-w-0 flex-1 text-lg font-semibold">{title}</h2>
        <button type="button" onClick={onClose} aria-label="Close"
          className="-mr-1 -mt-1 flex size-11 shrink-0 items-center justify-center rounded-lg text-slate-500 hover:bg-slate-100 hover:text-slate-800 focus-visible:outline-2 focus-visible:outline-brand-600">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" aria-hidden="true" className="size-5"><path d="M6 6l12 12M18 6L6 18" /></svg>
        </button>
      </div>
      {children}
    </dialog>
  )
}

/** A short label with its full name: shown on mouse hover, and on a tap (phones have no hover). */
export function TipLabel({ label, tip }: { label: string; tip: string }) {
  const [open, setOpen] = useState(false)
  return (
    <span className="relative inline-block">
      <button type="button" title={tip} aria-label={`${label} (${tip})`} aria-expanded={open}
        onClick={() => setOpen((o) => !o)} onBlur={() => setOpen(false)}
        className="cursor-help text-left underline decoration-slate-300 decoration-dotted underline-offset-4 focus-visible:outline-2 focus-visible:outline-brand-600">
        {label}
      </button>
      {open && (
        <span role="tooltip" className="absolute left-0 top-full z-30 mt-1 whitespace-nowrap rounded-md bg-slate-900 px-2 py-1 text-xs text-white shadow-lg">{tip}</span>
      )}
    </span>
  )
}

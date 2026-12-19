import { useState, type ReactNode, type InputHTMLAttributes, type ButtonHTMLAttributes } from 'react'
import { ALL_ELEMENTS, elementName, membershipLabel, type MembershipType } from '../domain/membership'
import goldCoin from '../assets/elements/gold.webp'
import woodCoin from '../assets/elements/wood.webp'
import waterCoin from '../assets/elements/water.webp'
import fireCoin from '../assets/elements/fire.webp'
import earthCoin from '../assets/elements/earth.webp'
import { tierLabel, type Tier } from '../domain/tiers'

export function Card({ children, className = '' }: { children: ReactNode; className?: string }) {
  return <div className={`rounded-2xl border border-slate-200 bg-white p-6 shadow-sm ${className}`}>{children}</div>
}

export function Button({ variant = 'primary', className = '', ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: 'primary' | 'ghost' }) {
  const v = variant === 'primary'
    ? 'bg-brand-600 text-white hover:bg-brand-700 disabled:bg-slate-300'
    : 'border border-slate-300 bg-white text-slate-700 hover:bg-slate-50 disabled:text-slate-400'
  return <button {...p} className={`rounded-lg px-4 py-2 text-sm font-medium transition focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${v} ${className}`} />
}

export function Field({ label, error, id, ...p }: InputHTMLAttributes<HTMLInputElement> & { label: string; error?: string; id: string }) {
  return (
    <div className="space-y-1">
      <label htmlFor={id} className="block text-sm font-medium text-slate-700">{label}</label>
      <input id={id} {...p} aria-invalid={!!error} aria-describedby={error ? `${id}-err` : undefined}
        className={`w-full rounded-lg border px-3 py-2 text-sm outline-none focus:ring-2 focus:ring-brand-600/40 ${error ? 'border-red-400' : 'border-slate-300'}`} />
      {error && <p id={`${id}-err`} className="text-xs text-red-600">{error}</p>}
    </div>
  )
}

/** A password box with an eye button to show or hide what was typed. Starts hidden. */
export function PasswordField({ label, error, hint, id, ...p }: Omit<InputHTMLAttributes<HTMLInputElement>, 'type'> & { label: string; error?: string; hint?: string; id: string }) {
  const [shown, setShown] = useState(false)
  const describedBy = error ? `${id}-err` : hint ? `${id}-hint` : undefined
  return (
    <div className="space-y-1">
      <label htmlFor={id} className="block text-sm font-medium text-slate-700">{label}</label>
      <div className="relative">
        <input id={id} {...p} type={shown ? 'text' : 'password'} autoCapitalize="none" autoCorrect="off" spellCheck={false}
          aria-invalid={!!error} aria-describedby={describedBy}
          className={`w-full rounded-lg border py-2 pl-3 pr-10 text-sm outline-none focus:ring-2 focus:ring-brand-600/40 ${error ? 'border-red-400' : 'border-slate-300'}`} />
        <button type="button" onClick={() => setShown((v) => !v)} aria-label={shown ? 'Hide password' : 'Show password'} aria-pressed={shown} aria-controls={id}
          className="absolute inset-y-0 right-0 flex w-10 items-center justify-center rounded-r-lg text-slate-500 hover:text-slate-700 focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-brand-600">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" className="size-5">
            <path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z" /><circle cx="12" cy="12" r="3" />
            {shown && <path d="M3 3l18 18" />}
          </svg>
        </button>
      </div>
      {error ? <p id={`${id}-err`} className="text-xs text-red-600">{error}</p>
        : hint && <p id={`${id}-hint`} className="text-xs text-slate-500">{hint}</p>}
    </div>
  )
}

const tierStyle: Record<Tier, string> = {
  basic: 'bg-slate-100 text-slate-700',
  silver: 'bg-zinc-200 text-zinc-800',
  gold: 'bg-amber-100 text-amber-800',
}
export function TierBadge({ tier }: { tier: Tier }) {
  return <span className={`inline-block rounded-full px-2.5 py-0.5 text-xs font-semibold ${tierStyle[tier]}`}>{tierLabel[tier]}</span>
}

export function Alert({ kind, children }: { kind: 'error' | 'success' | 'info'; children: ReactNode }) {
  const s = { error: 'bg-red-50 text-red-700 border-red-200', success: 'bg-emerald-50 text-emerald-700 border-emerald-200', info: 'bg-brand-50 text-brand-900 border-brand-100' }[kind]
  return <div role={kind === 'error' ? 'alert' : 'status'} className={`rounded-lg border px-4 py-3 text-sm ${s}`}>{children}</div>
}

// All membership types are on the same level, so each has its own colour, not a ranking.
const membershipStyle: Record<MembershipType, string> = {
  gold: 'bg-yellow-100 text-yellow-900',
  fire: 'bg-red-100 text-red-800',
  wood: 'bg-emerald-100 text-emerald-800',
  water: 'bg-blue-100 text-blue-800',
  earth: 'bg-amber-100 text-amber-900',
}
export function MembershipBadge({ type }: { type: MembershipType }) {
  return (
    <span className={`inline-flex items-center gap-1.5 rounded-full py-0.5 pl-0.5 pr-2.5 text-xs font-semibold ${membershipStyle[type]}`}>
      <ElementCoin type={type} size={20} decorative />{elementName[type]}
    </span>
  )
}

// Each element's badge: the owner's five element coins (docs/brand/colours.md, "Element coins").
const elementCoin: Record<MembershipType, string> = { gold: goldCoin, wood: woodCoin, water: waterCoin, fire: fireCoin, earth: earthCoin }

/** The round coin of one element. decorative: the element's name is already written next to it. */
export function ElementCoin({ type, size = 24, decorative = false }: { type: MembershipType; size?: number; decorative?: boolean }) {
  return <img src={elementCoin[type]} width={size} height={size} alt={decorative ? '' : membershipLabel[type]} className="inline-block shrink-0 select-none" draggable={false} />
}

/** A member's element: its coin and English name (the coin shows the character), or "All elements (Super Admin)" for a Super Admin, who has no element. */
export function MemberElement({ p, size = 20 }: { p: { membershipType: MembershipType; isSuperAdmin?: boolean }; size?: number }) {
  if (p.isSuperAdmin) return <span>{ALL_ELEMENTS}</span>
  return <span className="inline-flex items-center gap-1.5"><ElementCoin type={p.membershipType} size={size} decorative />{elementName[p.membershipType] ?? p.membershipType}</span>
}

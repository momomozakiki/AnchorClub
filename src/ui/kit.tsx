import type { ReactNode, InputHTMLAttributes, ButtonHTMLAttributes } from 'react'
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

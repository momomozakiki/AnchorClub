export interface RegistrationInput {
  name: string
  email: string
  /** As saved: the country code and the number, e.g. "+65 8316 6156". */
  phone: string
  /** Two-letter country code, e.g. SG. */
  nationality: string
  password: string
  consent: boolean
}

export interface PasswordChangeInput {
  current: string
  next: string
  confirm: string
}

/** The register form: what is saved, plus the password typed a second time (never sent anywhere).
 *  The phone is picked as a country code and typed as the rest of the number; joinPhone() puts them together. */
export type RegistrationForm = Omit<RegistrationInput, 'phone'> & { phoneCountry: string; phoneLocal: string; confirm: string }

import { isCountry, joinPhone } from './countries'

// Invisible or text-direction characters, and "Earth Card" text, are refused in names so a name can't
// pose as another member's Earth Card ID No. on the points screens (same rule as the database, 011).
const HIDDEN_CHARS = /[\u0001-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/
export function nameProblem(name: string): string | null {
  const n = name.trim()
  if (n.length < 2) return 'Please enter your name.'
  if (n.length > 100) return 'Keep your name to 100 characters.'
  if (HIDDEN_CHARS.test(n)) return 'Please remove the hidden characters from your name.'
  if (/earth\s*card/i.test(n)) return 'Please enter just your name.'
  return null
}

// Client-side checks are for UX only. The database re-validates (check constraints + RLS).
export function validateRegistration(i: RegistrationForm): Record<string, string> {
  const e: Record<string, string> = {}
  const nameError = nameProblem(i.name)
  if (nameError) e.name = nameError
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(i.email.trim())) e.email = 'Please enter a valid email.'
  if (i.phoneLocal.trim().startsWith('+')) e.phone = 'Pick the country code from the list, then type the rest of the number.'
  else if (!joinPhone(i.phoneCountry, i.phoneLocal)) e.phone = 'Please enter your phone number, digits only.'
  if (!isCountry(i.nationality)) e.nationality = 'Please choose your nationality.'
  if (i.password.length < 8) e.password = 'At least 8 characters.'
  if (!i.confirm) e.confirm = 'Please type your password again.'
  else if (i.confirm !== i.password) e.confirm = 'The two passwords do not match.'
  if (!i.consent) e.consent = 'You must agree to the privacy notice to register.'
  return e
}

export function validatePasswordChange(i: PasswordChangeInput): Record<string, string> {
  const e: Record<string, string> = {}
  if (!i.current) e.current = 'Please enter your current password.'
  if (i.next.length < 8) e.next = 'At least 8 characters.'
  else if (i.next === i.current) e.next = 'Choose a new password that is different from your current one.'
  if (i.confirm !== i.next) e.confirm = 'The two new passwords do not match.'
  return e
}

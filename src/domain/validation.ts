export interface RegistrationInput {
  name: string
  email: string
  phone: string
  password: string
  consent: boolean
}

export interface PasswordChangeInput {
  current: string
  next: string
  confirm: string
}

/** The register form: what is saved, plus the password typed a second time (never sent anywhere). */
export type RegistrationForm = RegistrationInput & { confirm: string }

// Client-side checks are for UX only. The database re-validates (check constraints + RLS).
export function validateRegistration(i: RegistrationForm): Record<string, string> {
  const e: Record<string, string> = {}
  if (i.name.trim().length < 2) e.name = 'Please enter your name.'
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(i.email.trim())) e.email = 'Please enter a valid email.'
  if (!/^\+?[0-9 ()-]{7,20}$/.test(i.phone.trim())) e.phone = 'Use digits, optionally starting with + and country code.'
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

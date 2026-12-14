export interface RegistrationInput {
  name: string
  email: string
  phone: string
  password: string
  consent: boolean
}

// Client-side checks are for UX only. The database re-validates (check constraints + RLS).
export function validateRegistration(i: RegistrationInput): Record<string, string> {
  const e: Record<string, string> = {}
  if (i.name.trim().length < 2) e.name = 'Please enter your name.'
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(i.email.trim())) e.email = 'Please enter a valid email.'
  if (!/^\+?[0-9 ()-]{7,20}$/.test(i.phone.trim())) e.phone = 'Use digits, optionally starting with + and country code.'
  if (i.password.length < 8) e.password = 'At least 8 characters.'
  if (!i.consent) e.consent = 'You must agree to the privacy notice to register.'
  return e
}

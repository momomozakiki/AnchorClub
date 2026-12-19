import { config } from '../config'
import { countryName } from '../domain/countries'
import type { RegistrationInput } from '../domain/validation'

/**
 * Sends the new registration to Formspree, whose WhatsApp plugin forwards it to the
 * owner's verified WhatsApp number. Fire-and-forget: a failed notification must never
 * block a successful registration. Never sends the password.
 */
export async function notifyNewRegistration(i: RegistrationInput, element: string): Promise<'sent' | 'skipped' | 'failed'> {
  if (!config.formspreeFormId) return 'skipped'
  try {
    const res = await fetch(`https://formspree.io/f/${config.formspreeFormId}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({
        _subject: 'New member registration',
        name: i.name.trim(),
        email: i.email.trim(),
        phone: i.phone.trim(),
        nationality: countryName(i.nationality),
        element,
      }),
    })
    return res.ok ? 'sent' : 'failed'
  } catch {
    return 'failed'
  }
}

// WhatsApp "click to chat" links (https://wa.me/<number>?text=...).
// WhatsApp never lets a website send a message by itself: the link opens the chat
// with the text pre-filled and the customer taps Send.
import { config } from '../config'
import type { RegistrationInput } from './validation'

/** "+65 8279-2132" -> "6582792132". Returns null if it isn't a plausible international number. */
export function normalizeWhatsappNumber(input: string): string | null {
  const digits = input.replace(/[\s()+-]/g, '')
  return /^[1-9][0-9]{7,14}$/.test(digits) ? digits : null
}

export function whatsappLink(number: string, text?: string) {
  const base = `https://wa.me/${number}`
  return text ? `${base}?text=${encodeURIComponent(text)}` : base
}

export function registrationMessage(i: RegistrationInput) {
  return [
    `Hi ${config.brandName}! I just registered.`,
    `Name: ${i.name.trim()}`,
    `Email: ${i.email.trim()}`,
    `Phone: ${i.phone.trim()}`,
    `Tier: Basic`,
  ].join('\n')
}

// WhatsApp "click to chat" links (https://wa.me/<number>?text=...).
// WhatsApp never lets a website send a message by itself: the link opens the chat
// with the text pre-filled and the customer taps Send.
import { config } from '../config'
import type { RegistrationInput } from './validation'

export function whatsappLink(text?: string) {
  const base = `https://wa.me/${config.whatsappNumber}`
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

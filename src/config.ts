export const config = {
  brandName: 'AnchorClub',
  // Business WhatsApp number: digits only, with country code, no + or spaces.
  whatsappNumber: '6582792132',
  tagline: 'Your marine membership. Join free, and unlock better perks as your tier rises.',
  supabaseUrl: import.meta.env.VITE_SUPABASE_URL as string | undefined,
  supabaseAnonKey: import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined,
  formspreeFormId: import.meta.env.VITE_FORMSPREE_FORM_ID as string | undefined,
}

export const isDemoMode = !config.supabaseUrl || !config.supabaseAnonKey

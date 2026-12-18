export const config = {
  brandName: 'AnchorClub',
  // Fallback business WhatsApp number (digits only, with country code). The live number is
  // edited by admins on the Admin page and stored in the database (site_settings).
  whatsappNumber: '6582792132',
  tagline: 'Your marine membership. Join free, and unlock better perks as your tier rises.',
  // The club's YouTube channel, shown on the home page. The channel ID (starts with UC) is on the
  // channel's YouTube page under About > Share channel > Copy channel ID.
  youtube: { name: 'LPJ365', handle: '@LPJ365', channelId: 'UCqP31Vwgu9bQijlrq-TjuYg' },
  supabaseUrl: import.meta.env.VITE_SUPABASE_URL as string | undefined,
  supabaseAnonKey: import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined,
  formspreeFormId: import.meta.env.VITE_FORMSPREE_FORM_ID as string | undefined,
}

// Read straight from import.meta.env so the build can see the value: when the Supabase values are set
// (the live site), isDemoMode is false at build time and the demo code and demo logins are left out.
export const isDemoMode = !import.meta.env.VITE_SUPABASE_URL || !import.meta.env.VITE_SUPABASE_ANON_KEY

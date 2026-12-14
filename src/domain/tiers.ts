// Pure business rules: no React, no Supabase, no fetch.
// The same ordering is enforced in the database by public.tier_rank() (supabase/schema.sql).
export const TIERS = ['basic', 'silver', 'gold'] as const
export type Tier = (typeof TIERS)[number]

export const tierRank = (t: Tier) => TIERS.indexOf(t)

export const isEligible = (userTier: Tier, minTier: Tier) => tierRank(userTier) >= tierRank(minTier)

export const tierLabel: Record<Tier, string> = { basic: 'Basic', silver: 'Silver', gold: 'Gold' }

export function formatDiscount(type: 'percentage' | 'fixed', value: number) {
  return type === 'percentage' ? `${value}% off` : `$${value.toFixed(2)} off`
}

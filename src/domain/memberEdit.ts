// Pure rules for an admin editing a member in the full details pop-up. No React, no Supabase.
import type { MemberStatus, Profile } from '../data/types'
import { countryName } from './countries'
import { earthCardNo, membershipLabel, type MembershipType } from './membership'

/** Admin pages say "Card ID"; this full name shows on hover or tap. Members see it on their own Profile page. */
export const EARTH_CARD_TIP = 'Earth Card ID No.'

export const statusLabel: Record<MemberStatus, string> = { pending: 'Waiting', approved: 'Approved', rejected: 'Rejected' }

export const cardIdOf = (c: Profile) => (c.memberNo === null ? '—' : earthCardNo(c.memberNo))

/** The fields an admin edits with Edit, then Save. Approve / Reject, admin access and password reset are separate
 *  actions, each asked about once, because they change what the member can do. */
export type Draft = { nationality: string; membershipType: MembershipType }

export const draftOf = (c: Pick<Profile, 'nationality' | 'membershipType'>): Draft =>
  ({ nationality: c.nationality ?? '', membershipType: c.membershipType })

const FIELDS: { key: keyof Draft; label: string; show: (v: string) => string }[] = [
  { key: 'nationality', label: 'Nationality', show: (v) => countryName(v) || 'Not set' },
  { key: 'membershipType', label: 'Membership', show: (v) => membershipLabel[v as MembershipType] ?? v },
]

/** What changed between two drafts, in the order of the form, as words ("Membership: 金 Gold → 木 Wood"). */
export function draftChanges(from: Draft, to: Draft) {
  return FIELDS.filter((f) => from[f.key] !== to[f.key]).map((f) => ({ key: f.key, label: f.label, from: f.show(from[f.key]), to: f.show(to[f.key]) }))
}

/** Fields that someone else changed since Edit was pressed, among the ones this admin is changing. */
export function changedMeanwhile(opened: Draft, now: Draft, editing: Draft) {
  const mine = new Set(draftChanges(opened, editing).map((c) => c.key))
  return draftChanges(opened, now).filter((c) => mine.has(c.key))
}

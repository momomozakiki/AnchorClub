// Pure business rules: no React, no Supabase, no fetch.
// The membership tier is the element (database step 015; the Basic / Silver / Gold tier is gone).
// Each promo code lists the elements it is for, and a member sees and uses a code when their element
// is on the list. A Super Admin (or the Developer) has all elements, so they can use any code.
// The database enforces the same rule (public._promo_for_me).
import { MEMBERSHIP_TYPES, elementName, type MembershipType } from './membership'

/** May this member see and use this code? (Managers also see codes that are off, on the Promo codes page.) */
export function isForMember(p: { isActive: boolean; elements: readonly MembershipType[] },
  m: { membershipType: MembershipType; isSuperAdmin?: boolean }) {
  return p.isActive && (!!m.isSuperAdmin || p.elements.includes(m.membershipType))
}

/** True when a code is for all five elements. */
export const isForAllElements = (elements: readonly MembershipType[]) => MEMBERSHIP_TYPES.every((t) => elements.includes(t))

/** The elements a code is for, in the usual order and without repeats. */
export const sortElements = (elements: readonly MembershipType[]) => MEMBERSHIP_TYPES.filter((t) => elements.includes(t))

/** "All elements", or "Wood, Water". */
export const elementsText = (elements: readonly MembershipType[]) =>
  isForAllElements(elements) ? 'All elements' : sortElements(elements).map((t) => elementName[t]).join(', ')

export function formatDiscount(type: 'percentage' | 'fixed', value: number) {
  return type === 'percentage' ? `${value}% off` : `$${value.toFixed(2)} off`
}

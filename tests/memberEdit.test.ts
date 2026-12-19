// Run: bun test tests/   (rules for editing a member in the full details pop-up)
import { describe, expect, test } from 'bun:test'
import { cardIdOf, changedMeanwhile, draftChanges, draftOf } from '../src/domain/memberEdit'

const base = draftOf({ nationality: null, membershipType: 'fire' })

describe('edit then save', () => {
  test('nothing changed: nothing to save', () => expect(draftChanges(base, base)).toEqual([]))
  test('lists the changes in words, form order', () => {
    expect(draftChanges(base, { nationality: 'MY', membershipType: 'wood' })).toEqual([
      { key: 'nationality', label: 'Nationality', from: 'Not set', to: 'Malaysia' },
      { key: 'membershipType', label: 'Membership', from: '火 Fire', to: '木 Wood' },
    ])
  })
  test('clearing nationality reads Not set', () => {
    expect(draftChanges({ ...base, nationality: 'SG' }, base)[0]).toEqual({ key: 'nationality', label: 'Nationality', from: 'Singapore', to: 'Not set' })
  })
  test('someone else changed a field I am changing: caught', () => {
    const mine = { ...base, membershipType: 'wood' as const }
    const now = { ...base, membershipType: 'earth' as const }
    expect(changedMeanwhile(base, now, mine).map((c) => c.key)).toEqual(['membershipType'])
  })
  test('someone else changed a field I am not changing: not in the way', () => {
    const mine = { ...base, nationality: 'SG' }
    const now = { ...base, membershipType: 'wood' as const }
    expect(changedMeanwhile(base, now, mine)).toEqual([])
  })
  test('Card ID is 8 digits, or a dash before database step 008', () => {
    expect(cardIdOf({ memberNo: 2 } as never)).toBe('00000002'); expect(cardIdOf({ memberNo: null } as never)).toBe('—')
  })
})

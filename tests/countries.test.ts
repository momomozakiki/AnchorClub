// Run: bun test tests/   (phone country code and nationality rules; no packages needed)
import { describe, expect, test } from 'bun:test'
import { COUNTRIES, COUNTRIES_NEARBY_FIRST, countryName, DEFAULT_COUNTRY, isCountry, joinPhone, NEARBY, splitPhone } from '../src/domain/countries'
import { validateRegistration } from '../src/domain/validation'

describe('country list', () => {
  test('codes are two capital letters and unique', () => {
    expect(COUNTRIES.every(([c]) => /^[A-Z]{2}$/.test(c))).toBe(true)
    expect(new Set(COUNTRIES.map(([c]) => c)).size).toBe(COUNTRIES.length)
  })
  test('every country has a calling code', () => expect(COUNTRIES.every(([, , d]) => /^[0-9]{1,4}$/.test(d))).toBe(true))
  test('Singapore first, then its neighbours', () => {
    expect(DEFAULT_COUNTRY).toBe('SG')
    expect(COUNTRIES_NEARBY_FIRST.nearby.map(([c]) => c)).toEqual(['SG', 'MY', 'ID', 'VN', 'TH', 'PH', 'BN', 'KH', 'LA', 'MM', 'TL'])
  })
  test('nearby countries are not listed twice', () => {
    expect(COUNTRIES_NEARBY_FIRST.rest.some(([c]) => NEARBY.includes(c))).toBe(false)
    expect(COUNTRIES_NEARBY_FIRST.nearby.length + COUNTRIES_NEARBY_FIRST.rest.length).toBe(COUNTRIES.length)
  })
  test('calling codes of the nearby countries', () => {
    const dial = Object.fromEntries(COUNTRIES.map(([c, , d]) => [c, d]))
    expect([dial.SG, dial.MY, dial.ID, dial.VN, dial.TH, dial.PH, dial.BN, dial.KH, dial.LA, dial.MM, dial.TL]).toEqual(['65', '60', '62', '84', '66', '63', '673', '855', '856', '95', '670'])
  })
  test('names', () => {
    expect(countryName('SG')).toBe('Singapore'); expect(countryName('TL')).toBe('Timor-Leste')
    expect(countryName(null)).toBe(''); expect(isCountry('ZZ')).toBe(false)
  })
})

describe('phone number', () => {
  test('joins code and number', () => expect(joinPhone('SG', '8316 6156')).toBe('+65 8316 6156'))
  test('drops the leading 0 used at home', () => expect(joinPhone('MY', '012-345 6789')).toBe('+60 12 345 6789'))
  test('brackets and dashes become spaces', () => expect(joinPhone('ID', '(0812) 3456-789')).toBe('+62 812 3456 789'))
  test('refuses letters, too short, too long', () => {
    expect(joinPhone('SG', 'abc')).toBeNull(); expect(joinPhone('SG', '123')).toBeNull()
    expect(joinPhone('SG', '1234567890123456')).toBeNull(); expect(joinPhone('ZZ', '81234567')).toBeNull()
  })
  test('what it makes passes the database phone rule', () => {
    for (const [code] of COUNTRIES) {
      const p = joinPhone(code, '812 345 678')
      if (p) expect(/^\+?[0-9 ()-]{7,20}$/.test(p)).toBe(true)
    }
  })
  test('splits a saved phone back', () => {
    expect(splitPhone('+65 8316 6156')).toEqual({ country: 'SG', local: '8316 6156' })
    expect(splitPhone('+6583166156')).toEqual({ country: 'SG', local: '83166156' })
    expect(splitPhone('+673 712 3456')).toEqual({ country: 'BN', local: '712 3456' })
    expect(splitPhone('94312301')).toEqual({ country: 'SG', local: '94312301' })
  })
})

describe('sign-up form', () => {
  const ok = { name: 'Sia Tan', email: 'sia@example.com', phoneCountry: 'SG', phoneLocal: '8123 4567', nationality: 'SG', password: 'longenough', confirm: 'longenough', consent: true }
  test('a good form passes', () => expect(validateRegistration(ok)).toEqual({}))
  test('nationality is required', () => expect(validateRegistration({ ...ok, nationality: '' }).nationality).toBeTruthy())
  test('a full number with + typed in the box is explained', () => expect(validateRegistration({ ...ok, phoneLocal: '+65 8123 4567' }).phone).toContain('country code from the list'))
  test('a bad number is refused', () => expect(validateRegistration({ ...ok, phoneLocal: '12' }).phone).toBeTruthy())
})

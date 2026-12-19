import type { SelectHTMLAttributes } from 'react'
import { COUNTRIES_NEARBY_FIRST, type CountryRow } from '../domain/countries'

/** A country list with Singapore and its neighbours first, then every country A to Z.
 *  withDial: each choice starts with its calling code ("+65 Singapore"), for the phone number. */
export function CountrySelect({ withDial = false, placeholder, ...p }: SelectHTMLAttributes<HTMLSelectElement> & { withDial?: boolean; placeholder?: string }) {
  const opt = ([code, name, dial]: CountryRow) => (
    <option key={code} value={code}>{withDial ? `+${dial} ${name}` : name}</option>
  )
  return (
    <select {...p}>
      {placeholder !== undefined && <option value="">{placeholder}</option>}
      <optgroup label="Nearby">{COUNTRIES_NEARBY_FIRST.nearby.map(opt)}</optgroup>
      <optgroup label="All countries">{COUNTRIES_NEARBY_FIRST.rest.map(opt)}</optgroup>
    </select>
  )
}

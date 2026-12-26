// Pure business rules: no React, no Supabase, no fetch.
// One-time keys, so a repeated tap or a retry after a lost answer never moves points twice. The same rules as the phone app
// (mobile/lib/src/format.dart): the database keeps its answer to each key and gives the same one again.

/** A refusal or a lost answer. code is the database's short word for it, or 'network' when nobody knows whether it was done. */
export class Refusal extends Error {
  readonly code: string
  constructor(code: string, message: string) { super(message); this.code = code }
}
export const codeOf = (e: unknown) => (e instanceof Refusal ? e.code : 'server')

/** No final answer: the points may have moved. */
const unclear = ['network', 'in_progress']
/** Refused before the database looked at the key, so nothing was saved for it. */
const notSaved = ['server', 'too_fast', 'not_signed_in', 'transfers_off', 'not_allowed']
/** Some calls answer these before looking at the key, others save them. */
const maybeSaved = ['not_admin', 'super_admin_only']

export class RequestKey {
  value: string = crypto.randomUUID()
  /** True while a try with this key may have worked without us knowing. */
  unsure = false
  /** Call with the code of the refusal, or null when it worked. */
  after(code: string | null) {
    if (code && unclear.includes(code)) this.unsure = true
    else if (!(code && notSaved.includes(code)) && !(this.unsure && code && maybeSaved.includes(code))) {
      this.unsure = false
      this.value = crypto.randomUUID()
    }
  }
}

/** A key for each set of details (who, what, how much, why): the same details after a lost answer are a retry, not a second time.
 *  They must be what the database compares, so never the PIN. */
export class RequestKeys {
  private keys = new Map<string, RequestKey>()
  of(...details: (string | number)[]): RequestKey {
    const id = JSON.stringify(details)
    let k = this.keys.get(id)
    if (!k) this.keys.set(id, (k = new RequestKey()))
    return k
  }
  /** Runs one points action with the right key. */
  async run<T>(details: (string | number)[], act: (key: string) => Promise<T>): Promise<T> {
    const k = this.of(...details)
    try {
      const r = await act(k.value)
      k.after(null)
      return r
    } catch (e) {
      k.after(codeOf(e))
      throw e
    }
  }
}

import { describe, expect, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { emailLink } from '../src/domain/emailLink'
import { movedLink } from '../src/domain/moved'

describe('the link in an email', () => {
  test('confirmed, used up, broken', () => {
    expect(emailLink('#access_token=a.b.c&expires_in=3600&refresh_token=r&token_type=bearer&type=signup')).toBe('confirmed')
    expect(emailLink('#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired')).toBe('expired')
    expect(emailLink('#error=server_error&error_code=unexpected_failure')).toBe('failed')
  })
  test('ordinary pages, and other kinds of login, say nothing', () => {
    for (const h of ['', '#', '#login', '#/admin/clients', '#companies/12', '#access_token=a&type=recovery']) expect(emailLink(h)).toBeNull()
  })
})

describe('the old address after a move', () => {
  const old = { origin: 'https://momomozakiki.github.io', hash: '' }
  test('nothing has moved', () => { expect(movedLink(undefined, old)).toBeNull(); expect(movedLink('', old)).toBeNull() })
  test('the same page at the new address', () => {
    expect(movedLink('https://anchorclub.example', old)).toBe('https://anchorclub.example/')
    expect(movedLink('https://anchorclub.example/', { ...old, hash: '#companies/12' })).toBe('https://anchorclub.example/#companies/12')
  })
  test('never on the new address itself, and only to https', () => {
    expect(movedLink('https://anchorclub.example', { origin: 'https://anchorclub.example', hash: '' })).toBeNull()
    expect(movedLink('http://anchorclub.example', old)).toBeNull()
    expect(movedLink('javascript:alert(1)', old)).toBeNull()
    expect(movedLink('anchorclub.example', old)).toBeNull()
  })
  test('a login in the address stays behind', () => expect(movedLink('https://anchorclub.example', { ...old, hash: '#access_token=secret&type=signup' })).toBe('https://anchorclub.example/'))
})

describe('the move to the Cloudflare address', () => {
  const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8')
  const to = /VITE_MOVED_TO: \$\{\{ vars\.MOVED_TO \|\| '([^']+)' \}\}/.exec(read('.github/workflows/deploy.yml'))?.[1]
  test('the old address leads to it, and it never leads to itself', () => {
    expect(movedLink(to, { origin: 'https://momomozakiki.github.io', hash: '#news' })).toBe('https://anchorclub.kbsim2004.workers.dev/#news')
    expect(movedLink(to, { origin: 'https://anchorclub.kbsim2004.workers.dev', hash: '#news' })).toBeNull()
  })
  test('only the old address is built with it', () => {
    for (const path of ['.env.production', '.env.example', 'wrangler.jsonc', 'package.json', 'vite.config.ts']) expect(read(path)).not.toContain('MOVED_TO')
  })
  test('the phone app opens the same address', () => expect(read('mobile/lib/src/app_version.dart')).toContain(`'SITE_URL', defaultValue: '${to}'`))
})

// Run: bun test tests/   (the last check before a build goes on Cloudflare; no packages needed)
import { afterEach, describe, expect, test } from 'bun:test'
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { problemsIn } from '../scripts/check-live-build.mjs'

const ADDRESS = 'https://eeqctpkymuyeldxgiedi.supabase.co'
const HTML = '<script type="module" crossorigin src="./assets/a.js"></script>'
const dirs: string[] = []
afterEach(() => { for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true }) })

// A small built site with the real public/_headers; each test breaks one thing.
function site({ js = `x("${ADDRESS}","sb_publishable_abc")`, html = HTML, headers = undefined as string | null | undefined } = {}) {
  const d = mkdtempSync(join(tmpdir(), 'live-build-')); dirs.push(d)
  mkdirSync(join(d, 'assets'))
  writeFileSync(join(d, 'index.html'), html)
  writeFileSync(join(d, 'assets', 'a.js'), js)
  if (headers === undefined) cpSync(join(import.meta.dir, '../public/_headers'), join(d, '_headers'))
  else if (headers !== null) writeFileSync(join(d, '_headers'), headers)
  return d
}
const jwt = (role: string) => ['{"alg":"HS256"}', JSON.stringify({ role }), 'signature'].map((s) => Buffer.from(s).toString('base64url')).join('.')

describe('check before a build goes on Cloudflare', () => {
  test('a normal live build passes', () => expect(problemsIn(site())).toEqual([]))
  test('no build', () => expect(problemsIn('/no/such/folder')[0]).toContain('was not built'))
  test('demo logins', () => expect(problemsIn(site({ js: `"${ADDRESS}","admin@demo.test"` }))).toEqual(['demo logins are in the build']))
  test('no Supabase settings', () => expect(problemsIn(site({ js: 'x()' }))[0]).toContain('demo mode'))
  test('new-style secret key', () => expect(problemsIn(site({ js: `"${ADDRESS}","sb_secret_abcdefgh123"` }))[0]).toContain('secret key'))
  test('old-style secret key', () => expect(problemsIn(site({ js: `"${ADDRESS}","${jwt('service_role')}"` }))[0]).toContain('secret key'))
  test('old-style public key is fine', () => expect(problemsIn(site({ js: `"${ADDRESS}","${jwt('anon')}"` }))).toEqual([]))
  test('no headers file', () => expect(problemsIn(site({ headers: null }))[0]).toContain('_headers is missing'))
  test('headers without a content policy', () => expect(problemsIn(site({ headers: '/*\n  X-Frame-Options: DENY\n' }))[0]).toContain('no Content-Security-Policy'))
  test('another Supabase project the headers do not allow', () => expect(problemsIn(site({ js: '"https://aaaaaaaaaaaaaaaaaaaa.supabase.co"' }))[0]).toContain('login would fail'))
  test('inline script', () => expect(problemsIn(site({ html: HTML + '<script>x()</script>' }))[0]).toContain('inline script'))
})

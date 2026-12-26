// Last check before a build may be published on Cloudflare (npm run build:cloudflare).
// Stops the deploy if dist/ is a demo build, holds a secret key, or its security headers don't fit it.
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

/** The problems found in a built site folder; an empty list means it may go live. */
export function problemsIn(dir) {
  let files
  try {
    files = readdirSync(dir, { recursive: true, withFileTypes: true }).filter((f) => f.isFile()).map((f) => join(f.parentPath, f.name))
  } catch { return [`${dir} is missing: the site was not built`] }
  const texts = files.filter((f) => /\.(html|js|css|json|map)$/.test(f)).map((f) => readFileSync(f, 'utf8'))
  const has = (re) => texts.some((t) => re.test(t))
  const out = []

  if (!files.includes(join(dir, 'index.html'))) out.push('index.html is missing')
  if (has(/@demo\.test/)) out.push('demo logins are in the build')
  // Legacy secret keys are JWTs, so look inside each one for the role.
  const jwts = texts.flatMap((t) => t.match(/eyJ[\w-]+\.eyJ[\w-]+\.[\w-]+/g) ?? [])
  if (has(/sb_secret_\w{8}/) || jwts.some((j) => Buffer.from(j.split('.')[1], 'base64url').toString().includes('service_role'))) out.push('a Supabase secret key is in the build')

  const projects = [...new Set(texts.flatMap((t) => t.match(/https:\/\/[a-z0-9]{20}\.supabase\.co/g) ?? []))]
  if (!projects.length) out.push('no Supabase address in the build (check .env.production): it would run in demo mode')

  let headers = ''
  try { headers = readFileSync(join(dir, '_headers'), 'utf8') } catch { out.push('_headers is missing: the site would have no security headers') }
  if (headers) {
    const csp = /^\s+Content-Security-Policy:(.*)$/m.exec(headers)?.[1] ?? ''
    const connect = csp.split(';').map((d) => d.trim().split(/\s+/)).find(([name]) => name === 'connect-src') ?? []
    if (!csp) out.push('_headers has no Content-Security-Policy')
    else for (const p of projects) if (!connect.includes(p)) out.push(`public/_headers does not allow ${p}: login would fail`)
    // Cloudflare cuts off or drops lines longer than this.
    if (headers.split('\n').some((l) => l.length > 2000)) out.push('a line in _headers is over 2,000 characters')
  }
  // The headers block inline scripts, so one in index.html would silently not run.
  const html = files.filter((f) => f.endsWith('.html')).map((f) => readFileSync(f, 'utf8')).join('\n')
  if (/<script(?![^>]*\ssrc=)[^>]*>/i.test(html) || /<style/i.test(html)) out.push('index.html has an inline script or style, which the security headers block')
  return out
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const problems = problemsIn(process.argv[2] ?? 'dist')
  if (problems.length) {
    console.error('Not safe to publish:\n' + problems.map((p) => `- ${p}`).join('\n'))
    process.exit(1)
  }
  console.log('Build check passed: live settings, no demo logins, no secret key, security headers in place.')
}

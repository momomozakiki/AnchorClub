// Makes one HTML file: the website, using ANOTHER Supabase project than the live one, for a test on a computer.
// Nothing is published, and .env.production (the live website and the phone app) isn't read or changed.
//   node scripts/build-test-copy.mjs <name> <Supabase address> <publishable key> <file to write>
// Both values are public. Never give it the secret key.
import { execFileSync } from 'node:child_process'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const [name, address, key, file] = process.argv.slice(2)
const stop = (why) => { console.error(why); process.exit(1) }
if (!file) stop('Usage: node scripts/build-test-copy.mjs <name> <Supabase address> <publishable key> <file to write>')
if (!/^[\w ]+$/.test(name)) stop('The name may only have letters, digits and spaces.')
if (!/^https:\/\/[a-z0-9]{20}\.supabase\.co$|^http:\/\/127\.0\.0\.1:\d+$/.test(address)) stop('The address must look like https://<project>.supabase.co')
if (!/^sb_publishable_[\w-]+$/.test(key)) stop('The key must be the publishable one (sb_publishable_...).')
const live = /^VITE_SUPABASE_URL=(.*)$/m.exec(readFileSync('.env.production', 'utf8'))?.[1].trim()
if (address === live) stop('That is the live project. A test copy must use another one.')

const out = mkdtempSync(join(tmpdir(), 'test-copy-'))
try {
  execFileSync(process.execPath, ['node_modules/vite/bin/vite.js', 'build', '--mode', 'single', '--outDir', out, '--emptyOutDir', '--logLevel', 'warn'], {
    stdio: 'inherit',
    env: { ...process.env, VITE_SUPABASE_URL: address, VITE_SUPABASE_ANON_KEY: key, VITE_FORMSPREE_FORM_ID: '' },
  })
  let html = readFileSync(join(out, 'index.html'), 'utf8')
  const swap = (from, to) => { if (html.split(from).length !== 2) stop(`Expected exactly one ${from}`); html = html.replace(from, () => to) }
  html = html.replace(/<link rel="(icon|apple-touch-icon)"[^>]*>\s*/g, '') // the icons are the only files it would still ask for
  // A bar that stays in view, so nobody takes it for the live website.
  swap('<title>AnchorClub</title>', `<title>TEST COPY (${name}) - AnchorClub</title>`)
  swap('<div id="root"></div>', `<div style="background:#b91c1c;color:#fff;font:600 14px/1.4 system-ui,sans-serif;text-align:center;padding:8px 12px">TEST COPY, not the live website. Uses the ${name} database.</div>
    <div style="position:fixed;left:8px;bottom:72px;z-index:99;pointer-events:none;background:#b91c1c;color:#fff;font:600 11px/1 system-ui,sans-serif;padding:5px 8px;border-radius:6px">TEST: ${name}</div>
    <div id="root"></div>`)

  const projects = [...new Set(html.match(/https:\/\/[a-z0-9]{20}\.supabase\.co/g) ?? [])].filter((p) => p !== address)
  if (!html.includes(address) || !html.includes(key)) stop('The new address or key is not in the file.')
  if (projects.length || html.includes(live) || html.includes(new URL(live).hostname.split('.')[0])) stop(`Another project is in the file: ${projects}`)
  if (/@demo\.test/.test(html)) stop('Demo logins are in the file.')
  if (/sb_secret_\w{8}/.test(html)) stop('A secret key is in the file.')
  if (/<(script|link)[^>]+(src|href)="(?!data:)/.test(html)) stop('The file needs another file, so it would not open by itself.')
  writeFileSync(file, html)
  console.log(`Test copy for ${name}: ${file}, ${Math.round(html.length / 1024)} KB, uses only ${address}`)
} finally {
  rmSync(out, { recursive: true, force: true })
}

// One address for a throwaway local project, as Supabase gives a real one: /auth/v1, /rest/v1, /functions/v1 (and /realtime/v1).
// Only for tests on this computer.   node supabase/tests/gateway.mjs <port>   with AUTH_PORT, REST_PORT, FN_PORT, RT_PORT, STORE_PORT
import http from 'node:http'
import net from 'node:net'

const to = { '/auth/v1': process.env.AUTH_PORT, '/rest/v1': process.env.REST_PORT, '/functions/v1/admin-reset-password': process.env.FN_PORT, '/functions/v1': process.env.FN_PORT, '/realtime/v1': process.env.RT_PORT, '/storage/v1': process.env.STORE_PORT }
const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*, authorization, apikey, content-type, x-client-info, prefer, accept-profile, content-profile, x-supabase-api-version, x-region, range', 'access-control-allow-methods': '*', 'access-control-expose-headers': '*' }
const route = (url) => Object.keys(to).find((p) => to[p] && (url.startsWith(p + '/') || url === p || url.startsWith(p + '?')))
http.createServer((req, res) => {
  if (req.method === 'OPTIONS') { res.writeHead(204, cors); res.end(); return }
  const p = route(req.url)
  if (!p) { res.writeHead(404, cors); res.end('{"message":"no route"}'); return }
  const headers = { ...req.headers, host: '127.0.0.1' }
  // The public key says "nobody is logged in", as Supabase's own gateway does.
  if (/^Bearer sb_publishable_|^Bearer public$/.test(headers.authorization ?? '')) delete headers.authorization
  const path = p === '/realtime/v1' ? '/socket' + req.url.slice(p.length) : req.url.slice(p.length) || '/'
  const up = http.request({ host: '127.0.0.1', port: to[p], method: req.method, path: path.startsWith('/') ? path : '/' + path, headers }, (r) => {
    const h = Object.fromEntries(Object.entries(r.headers).filter(([k]) => !k.startsWith('access-control-')))
    res.writeHead(r.statusCode, { ...h, ...cors }); r.pipe(res)
  })
  up.on('error', (e) => { res.writeHead(502, cors); res.end(JSON.stringify({ message: String(e) })) })
  req.pipe(up)
}).on('upgrade', (req, socket, head) => {
  const up = net.connect(Number(process.env.RT_PORT), '127.0.0.1', () => {
    const path = req.url.replace('/realtime/v1', '/socket')
    up.write(`${req.method} ${path} HTTP/1.1\r\n` + Object.entries({ ...req.headers, host: process.env.RT_HOST ?? 'realtime-dev.localhost' }).map(([k, v]) => `${k}: ${v}`).join('\r\n') + '\r\n\r\n')
    up.write(head); up.pipe(socket); socket.pipe(up)
  })
  up.on('error', () => socket.destroy()); socket.on('error', () => up.destroy())
}).listen(Number(process.argv[2]), '127.0.0.1', () => console.log('ready'))

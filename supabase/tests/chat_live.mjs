// Live signals of chat, with Supabase's own client and its own program for them. Started by test_chat.py with
// CASE = {gate, key, chat, phone, me: {id, token}, mate, outsider, removed}, everybody logged in; "removed" is out of the group already.
import { createClient } from '@supabase/supabase-js'
import { randomUUID } from 'node:crypto'

const c = JSON.parse(process.env.CASE)
const wait = (ms) => new Promise((r) => setTimeout(r, ms))
const client = (token) => createClient(c.gate, c.key, { accessToken: async () => token })
const line = (name, ok, more) => console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : `  -> ${JSON.stringify(more)}`))
/** Joins a channel and keeps what it hears. */
async function listen(token, topic, isPrivate) {
  const heard = []
  const cl = client(token)
  await cl.realtime.setAuth() // the token must be there before the channel asks
  const ch = cl.channel(topic, { config: { private: isPrivate } })
  ch.on('broadcast', { event: '*' }, (m) => heard.push(m.payload))
  const status = await new Promise((r) => { ch.subscribe((s) => r(s)); setTimeout(() => r('no answer'), 8000) })
  return { heard, status, ch }
}
const inbox = (p) => `inbox:${p.id}`
const [mine, spy, open, out] = await Promise.all([
  listen(c.mate.token, inbox(c.mate), true), listen(c.outsider.token, inbox(c.mate), true), listen(c.outsider.token, inbox(c.mate), false), listen(c.removed.token, inbox(c.removed), true)])
line('a member joins their own channel', mine.status === 'SUBSCRIBED', mine.status)
line('nobody joins somebody else\'s channel', spy.status !== 'SUBSCRIBED', spy.status)
const words = `Secret words ${randomUUID()}`
const push = await client(c.me.token).rpc('chat_push', { chat: c.chat, id: randomUUID(), body: words, salt: randomUUID().replaceAll('-', '') })
const from = Date.now()
while (Date.now() - from < 8000 && !mine.heard.length) await wait(20)
const took = Date.now() - from
await wait(300)
line(`a message rings at once (${took} ms)`, push.data?.ok && mine.heard.some((m) => m.chat === c.chat && m.no === push.data.no), [push, mine.heard])
line('the signal has only the group and the number, no words', mine.heard.every((m) => Object.keys(m).every((k) => ['chat', 'no', 'id', 'meta'].includes(k)) && !JSON.stringify(m).includes('Secret')), mine.heard)
line('whoever was removed hears nothing, though still connected', out.status === 'SUBSCRIBED' && out.heard.length === 0, [out.status, out.heard])
line('an open channel of the same name hears nothing', open.heard.length === 0, open.heard)
const twin = await listen(c.mate.token, inbox(c.mate), true)
await mine.ch.send({ type: 'broadcast', event: 'chat', payload: { chat: 'fake', no: 1 } }).catch(() => {})
await wait(800)
line('nobody can send a signal by themselves', !twin.heard.some((m) => m.chat === 'fake'), twin.heard)
process.exit(0)

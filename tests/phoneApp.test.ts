import { beforeEach, describe, expect, test } from 'bun:test'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { demoBackend as demo, resetDemoData } from '../src/data/demoBackend'
import { draftOf, draftProblem, type AppDraft } from '../src/domain/phoneApp'
import { Privacy } from '../src/ui/pages'

const good: AppDraft = { version: '0.13.0', build: '14', link: 'https://example.com/app.apk', notes: '', print: '', oldest: '0' }

describe('the phone app', () => {
  beforeEach(() => resetDemoData())

  test('what staff type is checked before it is sent', () => {
    expect(draftProblem(good)).toBeNull()
    for (const wrong of [{ version: '1.2' }, { build: '0' }, { build: 'x' }, { link: 'http://example.com/a' }, { link: 'https://a b.com' }, { print: 'abc' }, { oldest: '15' }, { notes: 'x'.repeat(501) }]) {
      expect(draftProblem({ ...good, ...wrong })).not.toBeNull()
    }
    expect(draftProblem({ ...good, build: '12' }, { ...draftOf(), platform: 'android', version: '0.12.0', build: 13, oldest: 0, link: '', notes: null, print: null, at: '', by_email: null })).toContain('13')
  })

  test('only those who may turn features on or off change it; everybody sees it', async () => {
    await demo.login('wood@demo.test', 'member1234')
    expect(demo.savePhoneApp('android', good)).rejects.toThrow()
    expect(demo.phoneApps()).rejects.toThrow()
    expect(await demo.phoneApp('android')).toBeNull()
    await demo.login('admin@demo.test', 'admin1234')
    await demo.savePhoneApp('android', good)
    expect((await demo.phoneApps())!.versions.map((v) => [v.platform, v.version, v.build])).toEqual([['android', '0.13.0', 14]])
    await demo.logout()
    expect((await demo.phoneApp('android'))!.link).toBe(good.link)
    expect(await demo.phoneApp('iphone')).toBeNull()
  })
})

test('the privacy notice names what the app does', () => {
  const text = renderToStaticMarkup(createElement(Privacy))
  for (const word of ['chat', 'camera', 'YouTube', 'Formspree', 'delete']) expect(text).toContain(word)
  expect(text).not.toContain('Template')
})

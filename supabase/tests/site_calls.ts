// Everything a website reads, and what it writes most, over its own code: prints one line of JSON, so that two states of a database can be
// compared. Used by rehearse_golive_stages.sh with the website of before.   SITE=<folder with src/> GATE_PORT=... PW=... bun site_calls.ts <a word that is new each time>
const { config } = await import(`${process.env.SITE}/src/config.ts`)
const { makeSupabaseBackend } = await import(`${process.env.SITE}/src/data/supabaseBackend.ts`)
Object.assign(config, { supabaseUrl: `http://127.0.0.1:${process.env.GATE_PORT}`, supabaseAnonKey: 'public' })
const word = process.argv[2], pw = process.env.PW!, out: Record<string, unknown> = {}
const note = async (name: string, f: () => Promise<unknown>) => { try { out[name] = (await f()) ?? null } catch (e) { out[name] = 'REFUSED: ' + (e as Error).message } }
for (const who of ['visitor', 'amy', 'admin', 'dev']) {
  const site = makeSupabaseBackend()
  if (who !== 'visitor') await note(`${who} login`, () => site.login(`${who}@demo.test`, pw))
  // Every question without details, by itself: a new one is found too.
  for (const fn of Object.keys(site).filter((k) => typeof site[k] === 'function' && !site[k].length && !['logout'].includes(k)).sort()) await note(`${who} ${fn}`, () => site[fn]())
  if (who === 'amy') {
    await note('amy changePassword', () => site.changePassword(pw, pw + 'x').then(() => site.changePassword(pw + 'x', pw)))
    await note('amy saveCompany', () => site.saveCompany(null, { name: `Amy ${word}` }).then(() => 'saved'))
    await note('amy setStatus', () => site.setStatus('00000000-0000-0000-0000-000000000000', 'approved'))
  }
  if (who === 'dev') {
    const amy = (await site.listClients()).find((c: { email: string }) => c.email === 'amy@demo.test')
    await note('dev saveNews', () => site.saveNews({ title: `News ${word}`, body: 'Text', youtubeUrl: '', published: true }).then(() => 'saved'))
    await note('dev topUpPoints', () => site.topUpPoints(amy.id, 5, 'Helped the club', process.env.PIN!, crypto.randomUUID()).then(() => 'done'))
    await note('dev setNationality', () => site.setNationality(amy.id, 'MY').then(() => site.setNationality(amy.id, 'SG')).then(() => 'done'))
    await note('dev setMembershipType', () => site.setMembershipType(amy.id, 'fire').then(() => site.setMembershipType(amy.id, amy.membershipType)).then(() => 'done'))
    await note('dev setStatus', () => site.setStatus(amy.id, 'rejected').then(() => site.setStatus(amy.id, 'approved')).then(() => 'done'))
    await note('dev setAdmin', () => site.setAdmin(amy.id, true).then(() => site.setAdmin(amy.id, false)).then(() => 'done'))
    await note('dev setFeature', () => site.setFeature('companies', false, 'A test').then(() => site.setFeature('companies', true, 'A test')).then(() => 'done'))
    await note('dev allIntroductions', () => site.allIntroductions(''))
    await note('dev recentClaims', () => site.recentClaims(''))
  }
  if (who !== 'visitor') await note(`${who} logout`, () => site.logout())
}
const fresh = makeSupabaseBackend()
await note('register', () => fresh.register({ name: 'New Person', email: `new-${word}@demo.test`, phone: '+65 8222 2222', password: pw, nationality: 'SG', consent: true }).then((r: { profile: unknown }) => typeof r))
console.log(JSON.stringify(out))
process.exit(0)

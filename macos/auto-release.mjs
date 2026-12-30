// GitHub Actions only. No local release state or signing credentials in the repository.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createPublicKey, verify } from 'node:crypto'
import { cpSync, mkdirSync, readFileSync, writeFileSync, appendFileSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const home = dirname(dirname(fileURLToPath(import.meta.url)))
const site = join(home, 'dist-macos/site')
const updates = join(site, 'updates/macos')
const config = JSON.parse(readFileSync(join(home,'macos/release.json')))
const base = 'https://label-print.kyto.site/updates/macos/'
const planFile = join(home,'dist-macos/plan.json')
const pl = (file, key) => read('plutil', ['-extract', key, 'raw', '-o', '-', file])
const archive = (n) => 'LABEL-PRINT-mac-' + n + '.zip'

function read(cmd, args) {
  return execFileSync(cmd, args, { encoding: 'utf8', timeout: 60000 }).trim()
}

function run(cmd, args, cwd, env = {}) {
  execFileSync(cmd, args, { cwd, stdio: 'inherit', env: { ...process.env, ...env } })
}

function download(url) {
  return execFileSync(
    'curl',
    // Keep successful downloads byte-for-byte intact. Only failures emit the status on stdout.
    ['--proto', '=https', '--fail', '--silent', '--show-error', '--retry', '2',
      '--max-time', '90', '--write-out', '%{onerror}%{http_code}', url],
    { maxBuffer: 26 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe'] },
  )
}

const publicKey = createPublicKey({
  format: 'jwk',
  key: { kty: 'OKP', crv: 'Ed25519', x: Buffer.from(config.publicKey, 'base64').toString('base64url') },
})

// Sparkle signs the exact XML bytes before the signature comment.
function feed(xml) {
  const end = xml.indexOf('<!-- sparkle-signatures:')
  const sig = xml
    .subarray(end)
    .toString()
    .match(/edSignature: (.+)\nlength: (\d+)/)
  assert.ok(
    sig &&
      Number(sig[2]) === end &&
      verify(null, xml.subarray(0, end), publicKey, Buffer.from(sig[1], 'base64')),
    'Sparkleの更新情報の署名が一致しません',
  )
  const body = xml.subarray(0, end).toString()
  const build = Number(body.match(/<sparkle:version>([1-9]\d{0,3})<\/sparkle:version>/)?.[1])
  const version = body.match(/<sparkle:shortVersionString>(\d+\.\d+\.\d+)<\/sparkle:shortVersionString>/)?.[1]
  const item = body.match(/<enclosure url="([^"]+)" length="(\d+)".*?edSignature="([^"]+)"/)
  assert.ok(
    build &&
      version &&
      item &&
      body.includes('<sparkle:bundleIdentifier>' + config.bundle + '</sparkle:bundleIdentifier>'),
  )
  assert.equal(item[1], (build === 15 ? 'https://kyto.site/updates/macos/' : base) + archive(build))
  return { build, version, url: item[1], size: Number(item[2]), signature: Buffer.from(item[3], 'base64') }
}

function verifyArchive(info, bytes) {
  assert.equal(bytes.length, info.size)
  assert.ok(verify(null, bytes, publicKey, info.signature), 'ZIPの署名を検証できません')
}

function verifyApp(folder, info, preview) {
  const app = join(folder, 'LABEL PRINT.app')
  const plist = join(app, 'Contents/Info.plist')
  assert.equal(pl(plist, 'CFBundleVersion'), String(info.build))
  assert.equal(pl(plist, 'CFBundleShortVersionString'), info.version)
  assert.equal(pl(plist, 'CFBundleIdentifier'), config.bundle)
  assert.equal(pl(plist, 'SUPublicEDKey'), config.publicKey)
  assert.equal(pl(plist, 'SUFeedURL'), base + 'appcast.xml')
  for (const k of [
    'SURequireSignedFeed',
    'SURequireFeedBundleIdentifier',
    'SUEnableAutomaticChecks',
    'SUAutomaticallyUpdate',
  ]) {
    assert.equal(pl(plist, k), 'true')
  }
  run('codesign', ['--verify', '--deep', '--strict', app], home)
  if (preview) return
  run('codesign',['--verify','--strict','-R','=anchor apple generic and certificate leaf[subject.OU] = "' + config.team + '"',app],home)
  run('xcrun', ['stapler', 'validate', app], home)
}


function isMain() {
  const { GITHUB_REPOSITORY, GITHUB_SHA } = process.env
  assert.match(GITHUB_SHA, /^[0-9a-f]{40}$/)
  assert.equal(read('git',['rev-parse','HEAD']), GITHUB_SHA)
  return read('gh',['api','repos/'+GITHUB_REPOSITORY+'/git/ref/heads/main','--jq','.object.sha']) === GITHUB_SHA
}

const current = () => download(base+'appcast.xml')
function plan() {
  if (!isMain()) return console.log('新しいmainがあるため公開をスキップします')
  const xml = current()
  const last = feed(xml)
  const build = last.build + 1
  assert.ok(build <= 9999)
  const [major, minor, patch] = last.version.split('.').map(Number)
  const version = [major, minor, patch + 1].join('.')
  mkdirSync(updates,{recursive:true})
  writeFileSync(planFile, JSON.stringify({build, version, previous:xml.toString('base64')}))
  appendFileSync(process.env.GITHUB_OUTPUT, 'version='+version+'\nbuild='+build+'\n')
  appendFileSync(process.env.GITHUB_ENV,'LABEL_PRINT_PREVIEW_PUBLIC_KEY='+config.publicKey+'\n')
  console.log('公開中の版:', last.version, '次の版:', version, 'build', build)
}

// The new feed can reach a distribution edge before its ZIP does.
export function waitForDeployment(xml, url) {
  const attempts = 21
  for (let attempt = 1; attempt <= attempts; attempt++) {
    try {
      if (current().equals(xml)) return download(url)
    } catch (error) {
      // curl exit codes vary by version. Only retry a confirmed HTTP 404.
      if (error.stdout?.toString() !== '404') throw error
      console.log(`公開直後の404を確認しました。配布先への反映待ち (${attempt}/${attempts})`)
    }
    if (attempt < attempts) read('sleep', ['3'])
  }
  throw Error('配布先で新しい更新情報とZIPを確認できません: ' + url)
}

function publish(preview) {
  const {build, version, previous} = JSON.parse(readFileSync(planFile))
  const dir = join(home,'dist-macos',(preview?'updater-preview-':'release-')+build)
  verifyApp(dir, {build,version}, preview)
  if (preview) return console.log('署名不要の検証が完了しました。公開は行いません。')
  const published = Buffer.from(previous,'base64')
  const old = feed(published)
  const artifact = join(dir,'updates/macos')
  const xml = readFileSync(join(artifact,'appcast.xml'))
  const info = feed(xml)
  assert.equal(info.build,old.build+1)
  assert.equal(info.build,build)
  assert.equal(info.version,version)
  verifyArchive(info,readFileSync(join(artifact,archive(build))))
  // A Worker deploy replaces all assets. Retain existing immutable download URLs.
  for (let n=15;n<=old.build;n++) {
    const bytes = download(base+archive(n))
    if (n === old.build) verifyArchive(old,bytes)
    writeFileSync(join(updates,archive(n)),bytes)
  }
  cpSync(join(home,'macos/distribution'),site,{recursive:true})
  cpSync(artifact,updates,{recursive:true})
  assert.ok(published.equals(current()), 'ビルド中に配布先が変わりました')
  if (!isMain()) return console.log('mainが進んだのでこの版を公開しません')
  run('node_modules/.bin/wrangler',['deploy','--config','macos/wrangler.jsonc','--no-autoconfig'],home)
  verifyArchive(info, waitForDeployment(xml, info.url))
  console.log('公開後の署名検証成功:',version, info.url)
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  switch (process.argv[2]) {
    case 'plan': plan(); break
    case 'preview': publish(true); break
    case 'publish': publish(false); break
    default: throw Error('Use plan, preview or publish')
  }
}

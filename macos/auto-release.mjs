// Installed on the signing Mac. Run only through its per-user LaunchAgent.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createPublicKey, verify } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, writeFileSync, renameSync, cpSync, rmSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const home = dirname(fileURLToPath(import.meta.url))
const site = join(home, 'dist-macos/site')
const updates = join(site, 'updates/macos')
const config = JSON.parse(readFileSync(join(home, 'settings.json')))
const base = 'https://label-print.kyto.site/updates/macos/'
const repo = config.repo
const work = join(home, 'work')
const source = join(work, 'source')
const statePath = join(home, 'state.json')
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
    ['--proto', '=https', '--fail', '--silent', '--show-error', '--retry', '2', '--max-time', '90', url],
    { maxBuffer: 26 * 1024 * 1024 },
  )
}

function save(state) {
  writeFileSync(statePath + '.new', JSON.stringify(state) + '\n')
  renameSync(statePath + '.new', statePath)
}

function latest() {
  const sha = read('git', [
    'ls-remote',
    '--exit-code',
    'https://github.com/' + repo + '.git',
    'refs/heads/main',
  ]).split(/\s/)[0]
  assert.match(sha, /^[0-9a-f]{40}$/)
  return sha
}

function passed(sha) {
  // Only accept a successful push workflow for this exact commit in the upstream repo.
  const query = '/actions/workflows/ci.yml/runs?branch=main&event=push&head_sha=' + sha
  const runs = JSON.parse(read('gh', ['api', 'repos/' + repo + query])).workflow_runs
  return runs.some(
    (r) =>
      r.head_sha === sha &&
      r.head_branch === 'main' &&
      r.event === 'push' &&
      r.head_repository?.full_name === repo &&
      r.conclusion === 'success',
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

function verifyApp(folder, info) {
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
  run('xcrun', ['stapler', 'validate', app], home)
}

function release() {
  const sha = latest()
  const state = existsSync(statePath) ? JSON.parse(readFileSync(statePath)) : {}
  if (sha === state.published) return
  if (!passed(sha)) {
    console.log('GitHub CIの成功待ち', sha)
    return
  }

  const currentXML = download(base + 'appcast.xml')
  const current = feed(currentXML)
  if (current.build < (state.build || 15)) throw Error('公開版の巻き戻りを検出しました')
  const output = join(home, 'releases')
  const number = current.build + 1
  const pending = join(output, 'release-' + number)
  const artifact = join(pending, 'updates/macos')
  const manifest = join(pending, 'commit')
  // A deployment can be live even if the previous process died before saving state.
  const previous = join(output, 'release-' + current.build)
  if (existsSync(join(previous, 'commit')) && current.build !== state.build) {
    assert.ok(currentXML.equals(readFileSync(join(previous, 'updates/macos/appcast.xml'))))
    verifyArchive(current, download(current.url))
    cpSync(join(previous, 'updates/macos'), updates, { recursive: true })
    save({ published: readFileSync(join(previous, 'commit'), 'utf8'), build: current.build })
    return
  }
  if (!existsSync(join(updates, archive(current.build)))) {
    const bytes = download(current.url)
    verifyArchive(current, bytes)
    writeFileSync(join(updates, archive(current.build)), bytes)
  }
  if (existsSync(pending) && !existsSync(manifest)) throw Error('未確認の配布物: ' + pending)
  if (existsSync(manifest) && readFileSync(manifest, 'utf8') !== sha) {
    // Never publish a stale, unpublished candidate after a newer push.
    rmSync(pending, { recursive: true })
  }
  console.log(new Date().toISOString(), 'main', sha, 'build', number)
  run(
    'git',
    [
      'clone',
      '-q',
      '--depth=1',
      '--single-branch',
      '--branch',
      'main',
      'https://github.com/' + repo + '.git',
      source,
    ],
    work,
  )
  if (read('git', ['-C', source, 'rev-parse', 'HEAD']) !== sha) return
  const [major, minor, patch] = current.version.split('.').map(Number)
  const version = [major, minor, patch + 1].join('.')
  run('npm', ['ci', '--ignore-scripts', '--no-audit', '--no-fund'], source)
  if (!existsSync(pending)) {
    run(
      'zsh',
      [join(source, 'scripts/build-label-print-mac-app.sh'), '--release', version, String(number)],
      source,
      {
        LABEL_PRINT_MAC_OUTPUT_DIR: output,
        LABEL_PRINT_SPARKLE_CACHE: join(home, 'sparkle'),
        LABEL_PRINT_DEVELOPER_ID: config.identity,
        TMPDIR: work + '/',
      },
    )
    writeFileSync(manifest, sha)
  }
  const xml = readFileSync(join(artifact, 'appcast.xml'))
  const info = feed(xml)
  assert.equal(info.build, number)
  assert.equal(info.version, version)
  const zip = readFileSync(join(artifact, archive(number)))
  verifyArchive(info, zip)
  verifyApp(pending, info)
  if (latest() !== sha || !passed(sha)) {
    console.log('mainが進んだので未公開のビルドを破棄します。')
    rmSync(pending, { recursive: true })
    return
  }
  assert.ok(currentXML.equals(download(base + 'appcast.xml')), 'ビルド中に配布先が変わりました')
  const assets = join(work, 'site')
  cpSync(join(source, 'macos/distribution'), assets, { recursive: true })
  cpSync(updates, join(assets, 'updates/macos'), { recursive: true })
  cpSync(artifact, join(assets, 'updates/macos'), { recursive: true })
  const deploy = JSON.parse(readFileSync(join(home, 'macos/wrangler.jsonc')))
  deploy.assets.directory = assets
  writeFileSync(join(work, 'wrangler.json'), JSON.stringify(deploy))
  run(
    join(source, 'node_modules/.bin/wrangler'),
    ['deploy', '--config', join(work, 'wrangler.json'), '--no-autoconfig'],
    work,
    { CLOUDFLARE_ACCOUNT_ID: config.account },
  )
  const live = download(base + 'appcast.xml')
  assert.ok(xml.equals(live), '公開後の更新情報が一致しません。次回再検証します')
  verifyArchive(info, download(info.url))
  cpSync(artifact, updates, { recursive: true })
  save({ published: sha, build: number })
  console.log(new Date().toISOString(), '公開完了', version, sha)
}

process.umask(0o077)
if (process.argv[2] === '--check') {
  const sha = latest()
  console.log({ sha, ci: passed(sha), release: feed(download(base + 'appcast.xml')).version })
} else if (process.argv[2] === '--publish') {
  // launchd runs only one instance of this job. Clean up after interrupted builds.
  rmSync(work, { recursive: true, force: true })
  mkdirSync(work)
  try {
    release()
  } finally {
    rmSync(work, { recursive: true, force: true })
  }
} else {
  throw Error('Use --check or --publish')
}

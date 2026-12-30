import { execFileSync } from 'node:child_process'
import { beforeEach, expect, it, vi } from 'vitest'
import { waitForDeployment } from './auto-release.mjs'

vi.mock('node:child_process', () => ({ execFileSync: vi.fn() }))

const xml = Buffer.from('new feed')
const url = 'https://example.com/update.zip'
const zip = Buffer.from([0x50, 0x4b, 0xff, 0x00])
const httpError = (status, exitCode = 22) => Object.assign(new Error(`HTTP ${status}`), {
  status: exitCode, stdout: Buffer.from(String(status)),
})

beforeEach(() => {
  execFileSync.mockReset()
})

it('waits for the feed and retries a missing ZIP until both are available', () => {
  const downloads = []
  let waits = 0
  execFileSync.mockImplementation((cmd, args) => {
    if (cmd === 'sleep') {
      waits++
      return ''
    }
    downloads.push(args.at(-1))
    if (waits === 0) throw httpError(404)
    if (waits === 1) return Buffer.from('old feed')
    if (args.at(-1) !== url) return xml
    if (waits === 2) throw httpError(404, 56)
    return zip
  })
  expect(waitForDeployment(xml, url)).toEqual(zip)
  const feed = expect.stringMatching(/\/appcast\.xml$/)
  expect(downloads).toEqual([feed, feed, feed, url, feed, url])
})

it('fails when the ZIP stays unavailable', () => {
  execFileSync.mockImplementation((cmd, args) => {
    if (cmd === 'sleep') return ''
    if (args.at(-1) === url) throw httpError(404)
    return xml
  })
  expect(() => waitForDeployment(xml, url)).toThrow(url)
})

it('fails immediately on a forbidden download', () => {
  execFileSync.mockReturnValueOnce(xml).mockImplementationOnce(() => { throw httpError(403) })
  expect(() => waitForDeployment(xml, url)).toThrow('HTTP 403')
  expect(execFileSync).toHaveBeenCalledTimes(2)
})

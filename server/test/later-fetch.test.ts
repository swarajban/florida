import { EventEmitter } from 'node:events'
import { Readable } from 'node:stream'
import { beforeEach, expect, it, vi } from 'vitest'
import { fetchLaterMetadata } from '../src/later-metadata.js'

const { request, lookup } = vi.hoisted(() => ({ request: vi.fn(), lookup: vi.fn() }))
vi.mock('node:https', () => ({ request }))
vi.mock('node:dns', () => ({ lookup }))

const item = { url: 'https://example.org/story', title: 'Saved title', site: 'example.org', kind: 'article' as const, estMinutes: null }
const x = { ...item, url: 'https://x.com/writer/status/123' }

function answer(statusCode: number, body = '', contentType = 'text/html'): void {
  request.mockImplementation((_url, options, respond) => {
    const outgoing = new EventEmitter()
    return Object.assign(outgoing, { end: () => queueMicrotask(() => {
      options.lookup('example.org', { all: true }, (error: Error | null) => {
        if (error) outgoing.emit('error', error)
        else respond(Object.assign(Readable.from([Buffer.from(body)]), {
          statusCode, headers: { 'content-type': contentType },
        }))
      })
    }) })
  })
}

beforeEach(() => {
  request.mockReset()
  lookup.mockReset()
  lookup.mockImplementation((_host, _options, done) => done(null, [{ address: '93.184.216.34', family: 4 }]))
})

it.each([408, 429, 500, 502, 503])('marks HTTP %d as temporary for web and FxTwitter', async (status) => {
  answer(status)
  for (const target of [item, x]) {
    await expect(fetchLaterMetadata(target)).resolves.toMatchObject({
      title: 'Saved title', estMinutes: 5, content: { status: 'retry' },
    })
  }
})

it.each([401, 402, 403, 404, 410])('does not retry HTTP %d for web or FxTwitter', async (status) => {
  answer(status)
  for (const target of [item, x]) {
    await expect(fetchLaterMetadata(target)).resolves.toMatchObject({ content: { status: 'unavailable' } })
  }
})

it.each(['ABORT_ERR', 'ECONNRESET', 'EAI_AGAIN', 'ENOTFOUND'])('marks %s as temporary', async (code) => {
  const error = Object.assign(new Error('Unable to connect'), { code })
  if (code === 'EAI_AGAIN' || code === 'ENOTFOUND') {
    lookup.mockImplementation((_host, _options, done) => done(error))
    answer(200)
  } else {
    request.mockImplementation(() => {
      const outgoing = new EventEmitter()
      return Object.assign(outgoing, { end: () => queueMicrotask(() => outgoing.emit('error', error)) })
    })
  }
  await expect(fetchLaterMetadata(item)).resolves.toMatchObject({ content: { status: 'retry' } })
})

it('does not retry a hostname resolving exclusively to a blocked address', async () => {
  lookup.mockImplementation((_host, _options, done) => done(null, [{ address: '127.0.0.1', family: 4 }]))
  answer(200)
  await expect(fetchLaterMetadata(item)).resolves.toMatchObject({ content: { status: 'unavailable' } })
})

it('honors a temporary FxTwitter API error in an otherwise successful HTTP response', async () => {
  answer(200, '{"code":429,"message":"Too many requests"}', 'application/json')
  await expect(fetchLaterMetadata(x)).resolves.toMatchObject({ content: { status: 'retry' } })
  expect(request.mock.calls[0]?.[0].href).toBe('https://api.fxtwitter.com/writer/status/123')
})

it('distinguishes a measured duration from a temporary or no-text fallback', async () => {
  answer(200, '<title>Recorded talk</title><meta property="og:type" content="video.other"><meta property="video:duration" content="2700">')
  await expect(fetchLaterMetadata(item)).resolves.toMatchObject({
    content: { status: 'unavailable' }, kind: 'video', estMinutes: 45, measuredEstimate: true,
  })
})

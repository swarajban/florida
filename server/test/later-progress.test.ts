import { expect, it, vi } from 'vitest'
import { createApp } from '../src/app.js'
import { ChangeBus } from '../src/changes.js'
import { laterItems } from '../src/db/schema.js'
import { createTestDb } from './db.js'
import { FakeSync, testConfig as config } from './fixtures.js'

it('syncs the last actual turn independently of Later edits and ignores stale devices and retries', async () => {
  const { db, close } = await createTestDb()
  try {
    const changes = new ChangeBus()
    const publish = vi.fn()
    changes.subscribe(publish)
    const laterChanged = vi.fn()
    const app = createApp({ db, config, sync: new FakeSync(), changes, laterChanged })
    const request = (method: string, path: string, body?: object) => app.request(`/api/${path}`, {
      method, headers: { authorization: `Bearer ${config.API_TOKEN}`, 'content-type': 'application/json' },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    })
    const put = (progress: object) => request('PUT', 'later/story/progress', progress)
    const capture = { url: 'https://example.com/story', kind: 'article' }
    await request('PUT', 'later/story', capture)
    await db.update(laterItems).set({ contentVersion: 'v1', updatedAt: new Date(0) })
    publish.mockClear()
    laterChanged.mockClear()
    const old = { version: 'v1', position: 500, percent: 100, movedAt: '2026-01-01T00:00:00.000Z' }
    const next = { ...old, position: 100, percent: 20, movedAt: '2026-01-01T00:01:00.000Z' }
    for (const bad of [{ position: -1 }, { percent: 101 }, { movedAt: 'invalid' }, { movedAt: '9999-01-01T00:00:00Z' }]) {
      expect((await put({ ...old, ...bad })).status).toBe(400)
    }
    expect(await (await put(old)).json()).toMatchObject({ readingProgress: old, readAt: null, archivedAt: null })
    const winner = await (await put(next)).json()
    expect(winner).toMatchObject({ readingProgress: next })
    for (const stale of [old, next, { ...old, movedAt: next.movedAt }, { ...next, version: 'v0' }]) {
      expect(await (await put(stale)).json()).toEqual(winner)
    }
    expect(publish).toHaveBeenCalledTimes(2)
    expect(laterChanged).not.toHaveBeenCalled()
    expect((await (await request('GET', 'sync?since=2020-01-01T00:00:00Z')).json()).laterItems).toEqual([winner])
    const edits = { labels: ['News'], isFavorite: true, action: 'read' }
    const read = await (await request('PATCH', 'later/story', edits)).json()
    expect(read).toMatchObject({ readingProgress: next, readAt: expect.any(String) })
    expect(await (await request('PUT', 'later/story', capture)).json()).toEqual(read)
    await db.update(laterItems).set({ contentVersion: 'v2', kind: 'other' })
    const replacement = { ...old, version: 'v2' }
    expect(await (await put(replacement)).json()).toMatchObject({
      kind: 'other', readingProgress: replacement, readAt: read.readAt, labels: edits.labels, isFavorite: true,
    })
    expect(await (await put(next)).json()).toMatchObject({ readingProgress: replacement })
    await request('DELETE', 'later/story')
    expect(await (await put(next)).json()).toMatchObject({ deletedAt: expect.any(String), readingProgress: null })
  } finally {
    await close()
  }
})

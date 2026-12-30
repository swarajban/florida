import { eq, sql } from 'drizzle-orm'
import { expect, it, vi } from 'vitest'
import { createApp } from '../src/app.js'
import { laterItems } from '../src/db/schema.js'
import { enrichPendingLater } from '../src/later-jobs.js'
import { fetchLaterMetadata } from '../src/later-metadata.js'
import { noReaderText, readyReaderText } from '../src/later-reader.js'
import { parseLaterWeb } from '../src/later-web.js'
import { laterXEndpoint, parseLaterX } from '../src/later-x.js'
import { saveLater } from '../src/later.js'
import { createTestDb } from './db.js'
import { FakeSync, testConfig as config } from './fixtures.js'

const url = new URL('https://example.org/posts/story')
const web = (body: string, head = '<title>Reading on the web</title>') =>
  parseLaterWeb(Buffer.from(`<html><head>${head}</head><body>${body}</body></html>`), url)

it('extracts safe reader blocks, preserves markup and drops site chrome', () => {
  const result = web(`<header><nav>Navigation links</nav></header><main><article>
    <h1>Reading on the web</h1><p>Here is a <strong>bold <em>idea</em></strong>,
    a <code>symbol</code>, and <a href="../elsewhere">a reference</a>.
    <a href="javascript:alert(1)">Bad link</a> stays plain.</p>
    <h2>The details</h2><blockquote><p>A quote worth reading on its own.</p></blockquote>
    <ol start="3"><li>Third point<ul><li>Nested point</li></ul></li><li>Fourth point</li></ol>
    <hr><pre><code>line 1\n  line 2</code></pre>
    <figure><img src="photo.jpg"><figcaption>Image caption to remove.</figcaption></figure>
    <div class="newsletter-signup">Newsletter prompt</div><div class="advertisement">Banner ad</div>
    <div class="related-posts">More articles from us</div><div class="share-buttons">Share controls</div>
    <iframe src="player"></iframe><footer>Legal boilerplate</footer>
    </article></main>`, `<title>Reading on the web</title><meta name="author" content="Author Name">
    <meta property="og:site_name" content="Example"><meta property="article:published_time" content="2026-04-01T10:30:00-04:00">`)
  expect(result).toMatchObject({
    status: 'ready', title: 'Reading on the web', author: 'Author Name', site: 'Example', publishedAt: '2026-04-01T14:30:00.000Z',
  })
  if (result.status !== 'ready') throw new Error('reader returned no text')
  expect(result.blocks.map(({ type }) => type)).toEqual([
    'paragraph', 'heading', 'quote', 'listItem', 'listItem', 'listItem', 'divider', 'code',
  ])
  expect(result.blocks[0]?.runs).toEqual(expect.arrayContaining([
    { text: 'bold ', bold: true }, { text: 'idea', bold: true, italic: true },
    { text: 'symbol', code: true }, { text: 'a reference', href: 'https://example.org/elsewhere' }, { text: '. Bad link stays plain.' },
  ]))
  expect(result.blocks.slice(3, 6)).toMatchObject([{ ordered: true, index: 3 }, { ordered: false }, { ordered: true, index: 4 }])
  expect(result.blocks.at(-1)?.runs.map(({ text }) => text).join('')).toBe('line 1\n  line 2')
  expect(JSON.stringify(result.blocks)).not.toMatch(/Navigation links|Image caption|Newsletter prompt|Banner ad|More articles|Share controls|Legal boilerplate/)
})

it.each([
  ['login', '<title>Sign in | Example</title>', '<form><input type="password"></form>'],
  ['consent', '<title>Story</title>', '<main class="cookie-wall"><h1>Before you continue</h1><button>Accept</button></main>'],
  ['paywall', '<title>Story</title>', '<article><p>Short preview.</p><p>Subscribe to continue reading.</p></article>'],
  ['structured paywall', '<title>Story</title><script type="application/ld+json">{"@type":"Article","isAccessibleForFree":false}</script>', '<article><p>Preview.</p></article>'],
])('does not pass a %s page off as content', (_kind, head, body) => {
  expect(web(body, head)).toEqual({
    status: 'unavailable', reason: 'This page requires sign-in, a subscription, or consent.',
  })
})

it('translates X Draft.js blocks and joins ranges by their entity key, not array order', () => {
  const block = (type: string, text: string) => ({ type, text })
  const payload = { tweet: {
    id: '123', text: 'Post announcing the article', author: { name: 'Writer', screen_name: 'writer' },
    created_timestamp: 1704067200,
    article: { title: 'A better title', content: {
      blocks: [
        block('header-two', 'Heading'),
        { ...block('unstyled', '🧪 Bold link!'), inlineStyleRanges: [
          { offset: 0, length: 1, style: 'Code' }, { offset: 2, length: 9, style: 'Bold' }, { offset: 7, length: 4, style: 'Italic' },
        ], entityRanges: [{ offset: 7, length: 4, key: 1 }] },
        block('ordered-list-item', 'First'), block('ordered-list-item', 'Second'), block('unordered-list-item', 'Bullet'),
        block('blockquote', 'A quote'), block('code-block', 'const value = 1\n  + 2'),
        block('atomic', 'An embed'), block('caption', 'A caption'), block('divider', ''),
        block('unstyled', 'Last paragraph'),
      ],
      entityMap: [
        { key: '9', value: { type: 'MEDIA' } },
        { key: '5', value: { type: 'LINK', data: { url: 'https://example.org/wrong-link' } } },
        { key: '1', value: { type: 'LINK', data: { url: 'https://example.org/reference' } } },
      ],
    } },
  } }
  const article = parseLaterX(payload, '123')
  expect(article).toMatchObject({
    title: 'A better title', author: 'Writer', publishedAt: '2024-01-01T00:00:00.000Z', site: 'X',
    blocks: [
      { type: 'heading', level: 2, runs: [{ text: 'Heading' }] },
      { type: 'paragraph', runs: [
        { text: '🧪', code: true }, { text: ' ' }, { text: 'Bold ', bold: true },
        { text: 'link', bold: true, italic: true, href: 'https://example.org/reference' }, { text: '!' },
      ] },
      { type: 'listItem', ordered: true, index: 1 }, { type: 'listItem', ordered: true, index: 2 },
      { type: 'listItem', ordered: false }, { type: 'quote' },
      { type: 'code', runs: [{ text: 'const value = 1\n  + 2' }] }, { type: 'divider', runs: [] }, { type: 'paragraph' },
    ],
  })
  expect(parseLaterX(payload, '456')).toBeUndefined()
})

it('keeps a full X long post and links out without incorporating linked content or media', () => {
  const tweet = {
    id: '123', author: { name: 'Post Author', screen_name: 'who' },
    text: `${'Some words in a long post. '.repeat(25).trim()}\n\nA &amp; B, a < b. https://example.org/actual-post. https://pic.twitter.com/abc`,
    card: { title: 'Linked article title', url: 'https://example.org/actual-post' }, is_note_tweet: true,
  }
  expect(parseLaterX({ tweet }, '123')).toMatchObject({
    title: 'Linked article title', author: 'Post Author',
    blocks: [
      { type: 'paragraph', runs: [{ text: 'Some words in a long post. '.repeat(25).trim() }] },
      { type: 'paragraph', runs: [
        { text: 'A & B, a < b. ' }, { text: 'https://example.org/actual-post', href: 'https://example.org/actual-post' },
        { text: '. ' },
      ] },
    ],
  })
  expect(laterXEndpoint(new URL('https://x.com/who/status/123?s=20'))?.url.href).toBe('https://api.fxtwitter.com/who/status/123')
  expect(laterXEndpoint(new URL('https://x.com/i/web/status/123'))?.url.href).toBe('https://api.fxtwitter.com/status/123')
  expect(laterXEndpoint(new URL('https://x.com.example.org/who/status/123'))).toBeUndefined()
})

it('refuses a nonpublic network address and returns a terminal unavailable result', async () => {
  const item = { url: 'http://127.0.0.1/', title: 'Private', kind: 'article' as const, site: 'Private', estMinutes: null }
  expect((await fetchLaterMetadata(item)).content).toEqual(noReaderText)
})

it('backfills reader content once for live, read and archived rows and syncs only the version', async () => {
  const { db, close } = await createTestDb()
  try {
    const app = createApp({
      db, config, sync: new FakeSync(),
      reschedule: async () => ({ placements: [], unscheduled: [], optional: [], routine: [], missed: [], capacity: [] }),
    })
    const headers = { authorization: `Bearer ${config.API_TOKEN}` }
    const get = (id: string) => app.request(`/api/later/${id}/content`, { headers })
    const content = readyReaderText({
      title: 'A cached article', author: 'Author', site: 'Example', publishedAt: null,
      blocks: [{ type: 'paragraph', runs: [{ text: `Private article body. ${'word '.repeat(228)}\u0000\ud800` }] }],
    })
    if (content.status !== 'ready') throw new Error('test text was not ready')
    expect(content.blocks[0]?.runs[0]?.text).toBe(`Private article body. ${'word '.repeat(228)}\uFFFD`)
    const save = (id: string, estMinutes?: number, action?: 'read' | 'archive') => saveLater(db, id, {
      url: `https://example.org/${id}`, source: 'manual',
      ...(estMinutes === undefined ? {} : { estMinutes }), ...(action ? { state: { action } } : {}),
    })
    await save('active')
    await save('read', undefined, 'read')
    await save('archived', 9, 'archive')
    await save('blocked')
    await save('deleted')
    await app.request('/api/later/deleted', { method: 'DELETE', headers })
    const since = '2026-01-01T00:00:00.000Z'
    await db.update(laterItems).set({ updatedAt: new Date(since), enrichedAt: new Date(since) })
    await db.update(laterItems).set({ estMinutes: 50 }).where(eq(laterItems.id, 'read'))
    expect(await (await get('archived')).json()).toEqual({ itemId: 'archived', status: 'pending' })
    expect((await app.request('/api/later/active/content')).status).toBe(401)
    expect((await get('missing')).status).toBe(404)
    expect((await get('deleted')).status).toBe(404)

    const fetch = vi.fn(async (item: Parameters<typeof fetchLaterMetadata>[0]) => ({
      title: content.title, site: content.site, kind: 'article' as const,
      estMinutes: item.estMinutes ?? Math.ceil(content.wordCount / 230),
      content: item.url.endsWith('/blocked') ? noReaderText : content,
    }))
    expect(await enrichPendingLater(db, fetch)).toBe(true)
    expect(await enrichPendingLater(db, fetch)).toBe(false)
    expect(fetch).toHaveBeenCalledTimes(4)
    for (const id of ['active', 'read', 'archived']) {
      expect(await (await get(id)).json()).toEqual({ itemId: id, ...content })
    }
    expect(await (await get('blocked')).json()).toEqual({ itemId: 'blocked', ...noReaderText })
    const sync = await app.request(`/api/sync?since=${encodeURIComponent(since)}`, { headers }).then((r) => r.json())
    expect(sync.laterItems).toHaveLength(4)
    expect(sync.laterItems).toEqual(expect.arrayContaining([
      expect.objectContaining({ id: 'read', estMinutes: 2, contentVersion: content.version }),
      expect.objectContaining({ id: 'archived', estMinutes: 9, contentVersion: content.version }),
      expect.objectContaining({ id: 'blocked', contentVersion: null }),
    ]))
    expect(JSON.stringify(sync)).not.toMatch(/readerContent|estMinutesExplicit|Private article body/)
    expect(await app.request('/api/later?status=all', { headers }).then((r) => r.text())).not.toContain('Private article body')
    await app.request('/api/later/active', { method: 'DELETE', headers })
    expect((await get('active')).status).toBe(404)
    expect(await db.select({ content: laterItems.readerContent }).from(laterItems).where(sql`${laterItems.id} = 'active'`))
      .toEqual([{ content: null }])
  } finally {
    await close()
  }
})

import { load } from 'cheerio'
import { z } from 'zod'
import { readerDate, readerHref, readerText } from './later-reader.js'
import type { ReaderArticle, ReaderBlock, ReaderRun } from './later-reader.js'

const span = z.object({ offset: z.number().int().nonnegative(), length: z.number().int().positive() })
const entity = z.object({ type: z.string(), data: z.object({ url: z.string().optional() }).optional() })
const document = z.object({
  blocks: z.array(z.object({
    type: z.string(),
    text: z.string(),
    depth: z.number().int().nonnegative().optional(),
    inlineStyleRanges: z.array(span.extend({ style: z.string() })).default([]),
    entityRanges: z.array(span.extend({ key: z.union([z.number(), z.string()]) })).default([]),
  })).max(5_000),
  entityMap: z.union([z.array(z.object({ key: z.union([z.string(), z.number()]), value: entity })), z.record(z.string(), entity)]),
})
const post = z.object({
  id: z.string(),
  text: z.string(),
  created_timestamp: z.number().int().positive().max(253402300799).optional(),
  author: z.object({ name: z.string(), screen_name: z.string() }),
  card: z.object({ title: z.string(), url: z.string() }).nullish(),
  article: z.object({ title: z.string(), created_at: z.string().optional(), content: document }).nullish(),
})

export function laterXEndpoint(url: URL): { url: URL; id: string } | undefined {
  if (!/^(?:(?:www|mobile)\.)?(?:x|twitter)\.com\.?$/i.test(url.hostname)) return undefined
  const status = /^\/([a-z0-9_]{1,15}|i\/web)\/status(?:es)?\/(\d{1,24})(?:\/|$)/i.exec(url.pathname)
  const user = status?.[1]
  const id = status?.[2]
  if (user === undefined || id === undefined) return undefined
  const path = user.toLowerCase() === 'i/web' ? '' : `/${user}`
  return { url: new URL(`https://api.fxtwitter.com${path}/status/${id}`), id }
}

function draftBlocks(content: z.infer<typeof document>): ReaderBlock[] {
  const entities = Array.isArray(content.entityMap)
    ? new Map(content.entityMap.map(({ key, value }) => [String(key), value]))
    : new Map(Object.entries(content.entityMap))
  const blocks: ReaderBlock[] = []
  const listIndexes: number[] = []
  for (const block of content.blocks) {
    if (block.type === 'atomic' || /^(?:image|embed|media|caption)$/i.test(block.type)) continue
    if (block.type === 'divider' || block.type === 'horizontal-rule') {
      blocks.push({ type: 'divider', runs: [] })
      listIndexes.length = 0
      continue
    }
    if (!readerText(block.text)) continue
    const chars = Array.from(block.text)
    const styles = new Map<string, ReaderRun>()
    const runs: ReaderRun[] = []
    const ranges = [
      ...block.inlineStyleRanges.flatMap(({ style, ...range }) => {
        const flag = /^(?:bold|italic|code)$/i.test(style) ? style.toLowerCase() as 'bold' | 'italic' | 'code' : null
        return flag ? [{ ...range, mark: { [flag]: true } }] : []
      }),
      ...block.entityRanges.flatMap(({ key, ...range }) => {
        const value = entities.get(String(key))
        const href = value?.type.toLowerCase() === 'link' ? readerHref(value.data?.url) : undefined
        return href ? [{ ...range, mark: { href } }] : []
      }),
    ]
    const changes = new Map<number, { key: string; mark?: ReaderRun }[]>()
    function boundary(offset: number, change: { key: string; mark?: ReaderRun }): void {
      const entries = changes.get(offset) ?? []
      entries.push(change)
      changes.set(offset, entries)
    }
    ranges.forEach(({ offset, length, mark }, index) => {
      if (offset >= chars.length) return
      const key = String(index)
      boundary(offset, { key, mark: { text: '', ...mark } })
      boundary(Math.min(offset + length, chars.length), { key })
    })
    let start = 0
    for (const end of [...new Set([...changes.keys(), chars.length])].sort((a, b) => a - b)) {
      if (end > start) runs.push({ ...Object.assign({}, ...styles.values()), text: chars.slice(start, end).join('') })
      for (const { key, mark } of changes.get(end) ?? []) {
        if (mark) styles.set(key, mark)
        else styles.delete(key)
      }
      start = end
    }
    const heading = ['header-one', 'header-two', 'header-three', 'header-four', 'header-five', 'header-six'].indexOf(block.type)
    if (block.type === 'ordered-list-item' || block.type === 'unordered-list-item') {
      const ordered = block.type === 'ordered-list-item'
      const depth = Math.min(block.depth ?? 0, 20)
      listIndexes.splice(depth + 1)
      if (!ordered) delete listIndexes[depth]
      else listIndexes[depth] = (listIndexes[depth] ?? 0) + 1
      blocks.push({ type: 'listItem', ordered, ...(ordered ? { index: listIndexes[depth]! } : {}), runs })
    } else {
      listIndexes.length = 0
      if (heading >= 0) blocks.push({ type: 'heading', level: Math.min(heading + 1, 3) as 1 | 2 | 3, runs })
      else blocks.push({ type: block.type === 'blockquote' ? 'quote' : block.type === 'code-block' ? 'code' : 'paragraph', runs })
    }
  }
  return blocks
}

function postBlocks(value: string): ReaderBlock[] {
  const text = load(value.replace(/</g, '&lt;'), { xml: false }, false).text()
  return text.replace(/\r\n?/g, '\n').split(/\n[ \t]*\n+/).filter((part) => part.trim()).map((part) => {
    const runs: ReaderRun[] = []
    let start = 0
    for (const match of part.matchAll(/https?:\/\/[^\s<>]+/gi)) {
      const link = match[0].replace(/[.,!?;:)\]]+$/, '')
      const href = readerHref(link)
      if (!href) continue
      if (match.index > start) runs.push({ text: part.slice(start, match.index) })
      if (!/^https?:\/\/(?:www\.)?(?:pic\.twitter\.com|pic\.x\.com)\//i.test(link)) runs.push({ text: link, href })
      start = match.index + link.length
    }
    if (start < part.length) runs.push({ text: part.slice(start) })
    return { type: 'paragraph', runs }
  })
}

export function parseLaterX(payload: unknown, id: string): ReaderArticle | undefined {
  const parsed = z.object({ tweet: post }).safeParse(payload)
  if (!parsed.success || parsed.data.tweet.id !== id) return undefined
  const tweet = parsed.data.tweet
  const blocks = tweet.article ? draftBlocks(tweet.article.content) : postBlocks(tweet.text)
  const author = readerText(tweet.author.name) || `@${tweet.author.screen_name}`
  const first = readerText(blocks[0]?.runs.filter((run) => !run.href).map((run) => run.text).join(''))
  const sentence = first.split(/(?<=[.!?])\s/u, 1)[0] ?? ''
  const headline = sentence.length <= 95 ? sentence : `${sentence.slice(0, 92).replace(/\s+\S*$/u, '')}…`
  const cardHref = readerHref(tweet.card?.url)
  const cardTitle = cardHref && blocks.some(({ runs }) => runs.some(({ href }) => href === cardHref)) ? readerText(tweet.card?.title) : ''
  return {
    title: (readerText(tweet.article?.title) || cardTitle || headline || `${author} on X`).slice(0, 200),
    author,
    site: 'X',
    publishedAt: readerDate(tweet.article?.created_at)
      ?? (tweet.created_timestamp === undefined ? null : new Date(tweet.created_timestamp * 1000).toISOString()),
    blocks,
  }
}

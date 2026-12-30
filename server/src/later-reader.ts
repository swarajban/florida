import { createHash } from 'node:crypto'

export type ReaderRun = { text: string; bold?: boolean; italic?: boolean; code?: boolean; href?: string }
export type ReaderBlock = {
  type: 'heading' | 'paragraph' | 'quote' | 'listItem' | 'code' | 'divider'
  level?: 1 | 2 | 3
  ordered?: boolean
  index?: number
  runs: ReaderRun[]
}
export type ReaderArticle = {
  title: string
  author: string | null
  site: string
  publishedAt: string | null
  blocks: ReaderBlock[]
}
export type ReaderContent =
  | ({ status: 'ready'; version: string; wordCount: number } & ReaderArticle)
  | { status: 'unavailable'; reason: string }

export const noReaderText: ReaderContent = { status: 'unavailable', reason: 'No readable text was found at this link.' }
export const blockedReaderText: ReaderContent = { status: 'unavailable', reason: 'This page requires sign-in, a subscription, or consent.' }

export function readerString(value: string): string {
  return value.toWellFormed().replaceAll('\u0000', '')
}

export function readerText(value: unknown): string {
  return typeof value === 'string' ? readerString(value).replace(/\s+/gu, ' ').trim() : ''
}

export function readerDate(value: unknown): string | null {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}(?:T|$)/i.test(value)) return null
  const timestamp = Date.parse(/T\d{2}:\d{2}:\d{2}(?:\.\d+)?$/i.test(value) ? `${value}Z` : value)
  return Number.isFinite(timestamp) ? new Date(timestamp).toISOString() : null
}

export function readerHref(value: unknown, base?: string): string | undefined {
  if (typeof value !== 'string' || !value.trim() || value.trimStart().startsWith('#')) return undefined
  try {
    const url = new URL(value, base)
    if (['https:', 'http:'].includes(url.protocol) && !url.username && !url.password && url.href.length <= 4096) {
      return url.href
    }
  } catch {}
  return undefined
}

export function readyReaderText(article: ReaderArticle): ReaderContent {
  const clean: ReaderArticle = {
    title: readerString(article.title),
    author: article.author === null ? null : readerString(article.author),
    site: readerString(article.site),
    publishedAt: article.publishedAt,
    blocks: article.blocks.map((block) => ({
      ...block,
      runs: block.runs.map((run) => ({
        ...run, text: readerString(run.text), ...(run.href === undefined ? {} : { href: readerString(run.href) }),
      })),
    })),
  }
  const words = new Intl.Segmenter(undefined, { granularity: 'word' })
  let wordCount = 0
  for (const block of clean.blocks) {
    for (const word of words.segment(block.runs.map((run) => run.text).join(''))) {
      if (word.isWordLike) wordCount++
    }
  }
  if (wordCount === 0) return noReaderText
  const version = createHash('sha256').update(JSON.stringify(clean)).digest('hex')
  return { status: 'ready', ...clean, wordCount, version }
}

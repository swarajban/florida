import { and, DrizzleQueryError, eq, isNull } from 'drizzle-orm'
import { z } from 'zod'
import type { Db } from './db/client.js'
import { widgetQuotes } from './db/schema.js'
import { writeTimestamp } from './db/sync-clock.js'
import { badRequest, notFound } from './validation.js'

const maxCharacters = 145
const fitMessage = `Use a shorter, single-line quote (at most ${maxCharacters} characters) so it fits the small Lock Screen widget.`
const nonPrinting = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u
const duoLineBudget = 136
const duoMaxLines = 5
const spaceWidth = 2.25

function newYorkItalicWidth(glyph: string): number {
  if ("iljt.,:;!'’‘`|/".includes(glyph)) return 2.75
  if ('Irf'.includes(glyph)) return 3.75
  if ('mw'.includes(glyph)) return 7.5
  if ('WM@%'.includes(glyph)) return 10
  if (/[A-Z0-9&]/.test(glyph)) return 7
  return glyph < '\x80' ? 5 : 10
}

function fitsWidget(text: string): boolean {
  if (nonPrinting.test(text)) return false
  let lines = 1
  let used = 0
  for (const word of text.split(' ')) {
    let width = 0
    for (const glyph of word) width += newYorkItalicWidth(glyph)
    if (width > duoLineBudget) return false
    if (used + spaceWidth + width > duoLineBudget && used > 0) {
      if (++lines > duoMaxLines) return false
      used = width
    } else {
      used += (used === 0 ? 0 : spaceWidth) + width
    }
  }
  return true
}

export const quoteBody = z.object({
  text: z.string().trim().min(1).max(maxCharacters, fitMessage).refine(fitsWidget, fitMessage),
  author: z.string().trim().min(1).max(80).refine((author) => !nonPrinting.test(author), 'Use a single-line author name.'),
})
export const quoteEdit = quoteBody.partial()
export const quoteId = z.number().int().positive().max(2_147_483_647)

const quoteFields = { id: widgetQuotes.id, text: widgetQuotes.text, author: widgetQuotes.author }
const duplicateMessage = 'This quote and author are already in the widget list.'

export function listQuotes(db: Db) {
  return db.select(quoteFields).from(widgetQuotes).where(isNull(widgetQuotes.deletedAt)).orderBy(widgetQuotes.id)
}

export async function addQuote(db: Db, body: z.infer<typeof quoteBody>) {
  const [quote] = await db.insert(widgetQuotes).values({ ...body, updatedAt: writeTimestamp })
    .onConflictDoNothing().returning(quoteFields)
  if (!quote) throw badRequest(duplicateMessage)
  return quote
}

export async function editQuote(db: Db, id: number, body: z.infer<typeof quoteEdit>) {
  if (body.text === undefined && body.author === undefined) throw badRequest('Provide new quote text, author, or both.')
  try {
    const [quote] = await db.update(widgetQuotes).set({ ...body, updatedAt: writeTimestamp })
      .where(and(eq(widgetQuotes.id, id), isNull(widgetQuotes.deletedAt))).returning(quoteFields)
    if (!quote) throw notFound('Quote')
    return quote
  } catch (error) {
    if (error instanceof DrizzleQueryError && error.cause && 'code' in error.cause && error.cause.code === '23505') {
      throw badRequest(duplicateMessage)
    }
    throw error
  }
}

export async function deleteQuote(db: Db, id: number): Promise<void> {
  const [quote] = await db.update(widgetQuotes).set({ deletedAt: writeTimestamp, updatedAt: writeTimestamp })
    .where(and(eq(widgetQuotes.id, id), isNull(widgetQuotes.deletedAt))).returning({ id: widgetQuotes.id })
  if (!quote) throw notFound('Quote')
}

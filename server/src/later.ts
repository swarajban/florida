import { and, DrizzleQueryError, eq, getTableColumns, isNotNull, isNull, or, sql } from 'drizzle-orm'
import type { Hono } from 'hono'
import { HTTPException } from 'hono/http-exception'
import { z } from 'zod'
import type { Db } from './db/client.js'
import { laterItems } from './db/schema.js'
import type { LaterItem } from './db/schema.js'
import { writeTimestamp } from './db/sync-clock.js'
import { isSafeSourceUrl } from './task-source.js'
import { isoInstant, notFound } from './validation.js'

export const laterId = z.string().min(1).max(200)
export const laterCapture = z.object({
  url: z.string().trim().max(4096).refine((url) => /^https?:\/\//i.test(url) && isSafeSourceUrl(url), 'expected a safe HTTP(S) URL'),
  title: z.string().trim().max(200).optional(),
  kind: z.enum(['article', 'video', 'other']).optional(),
  estMinutes: z.number().int().min(1).max(1440).optional(),
})
const laterAction = z.object({ action: z.enum(['read', 'later', 'archive']), at: isoInstant.optional() })
const readingProgress = z.object({
  version: z.string().min(1).max(128),
  position: z.number().int().min(0).max(2147483647),
  percent: z.number().int().min(0).max(100),
  movedAt: isoInstant.refine((value) => Date.parse(value) >= 0 && Date.parse(value) <= Date.now() + 300_000)
    .transform((value) => new Date(value).toISOString()),
})
const label = z.string().transform((value) => value.replace(/\p{White_Space}+/gu, ' ').trim())
  .refine((name) => name.length > 0 && name.length <= 64 && !/[\p{Cc}\p{Cs}]/u.test(name), 'expected a label of 1–64 characters')
export const laterLabels = z.array(label).transform((names) => {
  const unique = new Map<string, string>()
  for (const name of names) {
    const key = name.toLowerCase().normalize('NFC')
    if (!unique.has(key)) unique.set(key, name)
  }
  return [...unique.values()]
}).refine((names) => names.length <= 20, 'expected at most 20 distinct labels')
const organization = z.object({
  labels: laterLabels.optional(),
  isFavorite: z.boolean().optional(),
})
const laterPatch = laterAction.partial().extend(organization.shape).refine(
  ({ action, at, labels, isFavorite }) => action !== undefined || (at === undefined && (labels !== undefined || isFavorite !== undefined)),
  'expected an action, labels or isFavorite; at requires an action',
)
const laterPut = laterCapture.extend({
  ...organization.shape,
  source: z.enum(['share', 'mcp', 'manual']).default('manual'),
  savedAt: isoInstant.optional(),
  state: laterAction.optional(),
})
export const laterStatus = z.enum(['queue', 'read', 'archived', 'all']).default('queue')
export const laterPage = z.object({
  status: laterStatus,
  limit: z.number().int().min(1).max(200).default(50),
  offset: z.number().int().min(0).max(2147483647).default(0),
})

export const unreadLater = and(isNull(laterItems.archivedAt), isNull(laterItems.readAt), isNull(laterItems.deletedAt))!
const {
  readerContent, readerAttempts, estMinutesExplicit, labelsAssigned, labelAttempts, labelRetryAt, ...laterItemFields
} = getTableColumns(laterItems)
export { laterItemFields }
export const defaultLaterMinutes = (kind: LaterItem['kind']): number => kind === 'video' ? 10 : 5
export const needsLaterEnrichment = (item: LaterItem): boolean =>
  item.enrichedAt === null && item.deletedAt === null

export function listLater(db: Db, { status, limit, offset }: z.infer<typeof laterPage>) {
  const state = status === 'archived' ? isNotNull(laterItems.archivedAt)
    : status === 'all' ? undefined
    : and(isNull(laterItems.archivedAt), status === 'read' ? isNotNull(laterItems.readAt) : isNull(laterItems.readAt))
  return db.select(laterItemFields).from(laterItems).where(and(isNull(laterItems.deletedAt), state))
    .orderBy(laterItems.savedAt, laterItems.id).limit(limit).offset(offset)
}

function editValues({ action, at, labels, isFavorite }: z.infer<typeof laterPatch>) {
  const when = at === undefined ? writeTimestamp : new Date(at)
  return {
    ...(action === undefined ? {} : { readAt: action === 'read' ? when : null, archivedAt: action === 'archive' ? when : null }),
    ...(labels === undefined ? {} : { labels, labelsAssigned: true, labelRetryAt: null }),
    ...(isFavorite === undefined ? {} : { isFavorite }),
  }
}

function laterWriteError(error: unknown): never {
  if (error instanceof DrizzleQueryError) throw new Error('Could not save Later item')
  throw error
}

export async function saveLater(db: Db, id: string, body: z.infer<typeof laterPut>): Promise<LaterItem> {
  const url = new URL(body.url)
  url.hash = ''
  const kind = body.kind ?? (/(^|\.)(youtube\.com|youtu\.be|vimeo\.com)\.?$/.test(url.hostname) ? 'video' : 'article')
  const edits = editValues({ ...body.state, labels: body.labels, isFavorite: body.isFavorite })
  const insert = db.insert(laterItems).values({
    id, url: body.url, canonicalUrl: url.href, title: body.title || url.hostname, site: url.hostname, kind,
    estMinutes: body.estMinutes ?? null, estMinutesExplicit: body.estMinutes !== undefined, source: body.source,
    savedAt: body.savedAt === undefined ? writeTimestamp : new Date(body.savedAt),
    updatedAt: writeTimestamp,
    ...edits,
  })
  const [written] = await (Object.keys(edits).length === 0
    ? insert.onConflictDoNothing({ target: laterItems.id })
    : insert.onConflictDoUpdate({
      target: laterItems.id,
      set: { ...edits, updatedAt: writeTimestamp },
      setWhere: and(isNull(laterItems.deletedAt), eq(laterItems.url, body.url))!,
    })).returning(laterItemFields).catch(laterWriteError)
  if (written !== undefined) return written
  const item = await getLater(db, id)
  if (item.deletedAt !== null) throw notFound('Later item')
  if (item.url !== body.url) throw new HTTPException(409, { message: 'Later item id belongs to another URL' })
  return item
}

export async function getLater(db: Db, id: string): Promise<LaterItem> {
  const [item] = await db.select(laterItemFields).from(laterItems).where(eq(laterItems.id, id))
  if (item === undefined) throw notFound('Later item')
  return item
}

export async function setLaterState(db: Db, id: string, patch: z.infer<typeof laterPatch>): Promise<LaterItem> {
  const [item] = await db.update(laterItems).set({ ...editValues(patch), updatedAt: writeTimestamp })
    .where(and(eq(laterItems.id, id), isNull(laterItems.deletedAt))).returning(laterItemFields).catch(laterWriteError)
  if (item === undefined) throw notFound('Later item')
  return item
}

export function mountLater(app: Hono, db: Db, publish: (needsEnrichment: boolean, affectsQueue?: boolean) => void): void {
  const path = '/api/later'
  app.get(path, async (c) => c.json({ items: await listLater(db, laterPage.extend({
    limit: z.coerce.number().int().min(1).max(200).default(50),
    offset: z.coerce.number().int().min(0).max(2147483647).default(0),
  }).parse(c.req.query())) }))
  app.get(`${path}/:id`, async (c) => c.json(await getLater(db, c.req.param('id'))))
  app.get(`${path}/:id/content`, async (c) => {
    const itemId = c.req.param('id')
    const [item] = await db.select({ content: laterItems.readerContent }).from(laterItems)
      .where(and(eq(laterItems.id, itemId), isNull(laterItems.deletedAt)))
    if (!item) throw notFound('Later item')
    return c.json({ itemId, ...(item.content ?? { status: 'pending' as const }) })
  })
  app.put(`${path}/:id/progress`, async (c) => {
    const id = c.req.param('id')
    const progress = readingProgress.parse(await c.req.json())
    const current = laterItems.readingProgress
    const [item] = await db.update(laterItems).set({ readingProgress: progress, updatedAt: writeTimestamp })
      .where(and(eq(laterItems.id, id), isNull(laterItems.deletedAt), eq(laterItems.kind, 'article'),
        eq(laterItems.contentVersion, progress.version),
        or(isNull(current), sql`${current}->>'version' <> ${progress.version}`,
          sql`(${current}->>'movedAt')::timestamptz < ${progress.movedAt}::timestamptz`)))
      .returning(laterItemFields).catch(laterWriteError)
    if (item) publish(false, false)
    return c.json(item ?? await getLater(db, id))
  })
  app.put(`${path}/:id`, async (c) => {
    const item = await saveLater(db, laterId.parse(c.req.param('id')), laterPut.parse(await c.req.json()))
    publish(needsLaterEnrichment(item))
    return c.json(item)
  })
  app.patch(`${path}/:id`, async (c) => {
    const patch = laterPatch.parse(await c.req.json())
    const item = await setLaterState(db, c.req.param('id'), patch)
    publish(needsLaterEnrichment(item), patch.action !== undefined)
    return c.json(item)
  })
  app.delete(`${path}/:id`, async (c) => {
    const id = c.req.param('id')
    const [item] = await db.update(laterItems).set({
      readerContent: null, contentVersion: null, readingProgress: null, deletedAt: writeTimestamp, updatedAt: writeTimestamp,
    })
      .where(and(eq(laterItems.id, id), isNull(laterItems.deletedAt))).returning({ id: laterItems.id })
    if (item === undefined) await getLater(db, id)
    else publish(false)
    return c.body(null, 204)
  })
}

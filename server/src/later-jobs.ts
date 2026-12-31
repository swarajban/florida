import { DAY } from '@florida/scheduler'
import { and, eq, isNull, lt, sql } from 'drizzle-orm'
import type { Db } from './db/client.js'
import { laterItems } from './db/schema.js'
import { writeTimestamp } from './db/sync-clock.js'
import { unreadLater } from './later.js'
import { fetchLaterMetadata } from './later-metadata.js'
import type { LaterEnrichment } from './later-metadata.js'
import { noReaderText } from './later-reader.js'

type Enrich = (item: Parameters<typeof fetchLaterMetadata>[0]) => Promise<
  Omit<LaterEnrichment, 'content'> & Partial<Pick<LaterEnrichment, 'content'>>
>
const MAX_READER_ATTEMPTS = 5
const exhaustedReaderText = { status: 'unavailable', reason: 'This page could not be loaded after multiple attempts.' } as const

export async function archiveStaleLater(db: Db, now = new Date()): Promise<boolean> {
  const archived = await db.update(laterItems).set({ archivedAt: now, updatedAt: writeTimestamp })
    .where(and(unreadLater, lt(laterItems.savedAt, new Date(now.getTime() - 30 * DAY))))
    .returning({ id: laterItems.id })
  return archived.length > 0
}

export async function enrichPendingLater(
  db: Db, fetchMetadata: Enrich = fetchLaterMetadata, retryTemporary = false, attempted = new Set<string>(),
): Promise<boolean> {
  const { id, url, title, site, kind, estMinutes, estMinutesExplicit, readerAttempts } = laterItems
  const savedAt = sql<string>`${laterItems.savedAt}::text`
  const livePending = and(
    isNull(laterItems.deletedAt), isNull(laterItems.readerContent),
    retryTemporary ? undefined : eq(readerAttempts, 0),
  )!
  const batchSize = 4
  let after: { savedAt: string; id: string } | undefined
  let changed = false
  try {
    for (;;) {
      const queue = await db.select({ id, url, title, site, kind, estMinutes, estMinutesExplicit, readerAttempts, savedAt })
        .from(laterItems).where(and(livePending, after === undefined ? undefined
          : sql`(${laterItems.savedAt}, ${id}) > (${after.savedAt}::timestamptz, ${after.id})`))
        .orderBy(laterItems.savedAt, laterItems.id).limit(batchSize)
      after = queue.at(-1)
      const written = await Promise.allSettled(queue.filter((item) => !attempted.has(item.id)).map(async (item) => {
        attempted.add(item.id)
        const { content: result = noReaderText, title, site, kind, estMinutes: estimate, measuredEstimate } = await fetchMetadata({
          url: item.url, title: item.title, site: item.site, kind: item.kind,
          estMinutes: item.estMinutesExplicit ? item.estMinutes : null,
        })
        const attempts = item.readerAttempts + 1
        const content = result.status === 'retry' ? (attempts >= MAX_READER_ATTEMPTS ? exhaustedReaderText : null) : result
        return db.update(laterItems).set({
          title, site, kind,
          estMinutes: content?.status === 'ready' || measuredEstimate ? estimate : item.estMinutes ?? estimate,
          readerAttempts: attempts,
          readerContent: content,
          contentVersion: content?.status === 'ready' ? content.version : null,
          enrichedAt: sql`coalesce(${laterItems.enrichedAt}, ${writeTimestamp})`,
          updatedAt: writeTimestamp,
        })
          .where(and(eq(id, item.id), eq(readerAttempts, item.readerAttempts), livePending)).returning({ id })
      }))
      if (written.some((result) => result.status === 'rejected')) throw new Error()
      changed ||= written.some((result) => result.status === 'fulfilled' && result.value.length > 0)
      if (queue.length < batchSize) return changed
    }
  } catch {
    throw new Error('Could not enrich Later items')
  }
}

export function createLaterRefresh(
  db: Db, onEnriched: () => void, fetchMetadata: Enrich = fetchLaterMetadata, refreshLabels?: () => void,
) {
  let active: Promise<void> | undefined
  let requested = false
  let hourlyRequested = false
  let retry = false

  function refresh(fromWrite = false, hourly = false): Promise<void> {
    requested ||= fromWrite
    hourlyRequested ||= hourly
    return active ??= (async () => {
      let notify = false
      let changed = false
      const attempted = new Set<string>()
      try {
        do {
          notify ||= requested
          const retryTemporary = hourlyRequested
          requested = false
          hourlyRequested = false
          if (await enrichPendingLater(db, fetchMetadata, retryTemporary, attempted)) changed = true
        } while (requested || hourlyRequested)
        retry = false
        if (notify && changed) onEnriched()
        refreshLabels?.()
      } catch (error) {
        retry = true
        throw error
      } finally {
        active = undefined
      }
    })()
  }

  return { refresh, isPending: () => retry || active !== undefined }
}

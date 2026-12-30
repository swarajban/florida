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

export async function archiveStaleLater(db: Db, now = new Date()): Promise<boolean> {
  const archived = await db.update(laterItems).set({ archivedAt: now, updatedAt: writeTimestamp })
    .where(and(unreadLater, lt(laterItems.savedAt, new Date(now.getTime() - 30 * DAY))))
    .returning({ id: laterItems.id })
  return archived.length > 0
}

export async function enrichPendingLater(db: Db, fetchMetadata: Enrich = fetchLaterMetadata): Promise<boolean> {
  const livePending = and(isNull(laterItems.deletedAt), isNull(laterItems.readerContent))!
  const batchSize = 4
  let changed = false
  try {
    for (;;) {
      const { id, url, title, site, kind, estMinutes, estMinutesExplicit } = laterItems
      const queue = await db.select({ id, url, title, site, kind, estMinutes, estMinutesExplicit }).from(laterItems).where(livePending)
        .orderBy(laterItems.savedAt, laterItems.id).limit(batchSize)
      const written = await Promise.allSettled(queue.map(async (item) => {
        const { content = noReaderText, ...enriched } = await fetchMetadata({
          ...item, estMinutes: item.estMinutesExplicit ? item.estMinutes : null,
        })
        return db.update(laterItems).set({
          ...enriched,
          estMinutes: content.status === 'unavailable' ? item.estMinutes ?? enriched.estMinutes : enriched.estMinutes,
          readerContent: content,
          contentVersion: content.status === 'ready' ? content.version : null,
          enrichedAt: sql`coalesce(${laterItems.enrichedAt}, ${writeTimestamp})`,
          updatedAt: writeTimestamp,
        })
          .where(and(eq(laterItems.id, item.id), livePending)).returning({ id: laterItems.id })
      }))
      if (written.some((result) => result.status === 'rejected')) throw new Error()
      changed ||= written.some((result) => result.status === 'fulfilled' && result.value.length > 0)
      if (queue.length < batchSize) return changed
    }
  } catch {
    throw new Error('Could not enrich Later items')
  }
}

export function createLaterRefresh(db: Db, onEnriched: () => void, fetchMetadata: Enrich = fetchLaterMetadata) {
  let active: Promise<void> | undefined
  let requested = false
  let retry = false

  function refresh(fromWrite = false): Promise<void> {
    requested ||= fromWrite
    return active ??= (async () => {
      let notify = false
      let changed = false
      try {
        do {
          notify ||= requested
          requested = false
          if (await enrichPendingLater(db, fetchMetadata)) changed = true
        } while (requested)
        retry = false
        if (notify && changed) onEnriched()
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

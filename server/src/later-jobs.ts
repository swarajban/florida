import { DAY } from '@florida/scheduler'
import { and, eq, isNull, lt } from 'drizzle-orm'
import type { Db } from './db/client.js'
import { laterItems } from './db/schema.js'
import { writeTimestamp } from './db/sync-clock.js'
import { unreadLater } from './later.js'
import { fetchLaterMetadata } from './later-metadata.js'

export async function archiveStaleLater(db: Db, now = new Date()): Promise<boolean> {
  const archived = await db.update(laterItems).set({ archivedAt: now, updatedAt: writeTimestamp })
    .where(and(unreadLater, lt(laterItems.savedAt, new Date(now.getTime() - 30 * DAY))))
    .returning({ id: laterItems.id })
  return archived.length > 0
}

export async function enrichPendingLater(db: Db, fetchMetadata = fetchLaterMetadata): Promise<boolean> {
  const livePending = and(isNull(laterItems.deletedAt), isNull(laterItems.archivedAt), isNull(laterItems.enrichedAt))!
  const batchSize = 4
  let changed = false
  try {
    for (;;) {
      const queue = await db.select().from(laterItems).where(livePending)
        .orderBy(laterItems.savedAt, laterItems.id).limit(batchSize)
      const written = await Promise.allSettled(queue.map(async (item) => {
        const enriched = await fetchMetadata(item)
        return db.update(laterItems).set({ ...enriched, enrichedAt: writeTimestamp, updatedAt: writeTimestamp })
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

export function createLaterRefresh(db: Db, onEnriched: () => void, fetchMetadata = fetchLaterMetadata) {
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

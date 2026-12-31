import { and, desc, eq, isNotNull, isNull, lt, lte, not, or, sql } from 'drizzle-orm'
import type { LaterLabeler } from './ai/label-later.js'
import type { Db } from './db/client.js'
import { laterItems } from './db/schema.js'
import { writeTimestamp } from './db/sync-clock.js'

const { id, title, site, kind, readerContent, labels, labelsAssigned, labelAttempts, labelRetryAt, deletedAt } = laterItems
const unassigned = and(isNull(deletedAt), eq(kind, 'article'), isNotNull(readerContent), not(labelsAssigned))
const eligible = and(unassigned, lt(labelAttempts, 3), or(isNull(labelRetryAt), lte(labelRetryAt, sql`now()`)))

async function recentLabels(db: Db) {
  const rows = await db.select({ labels }).from(laterItems)
    .where(and(isNull(deletedAt), sql`${labels} <> '[]'::jsonb`))
    .orderBy(desc(laterItems.updatedAt)).limit(40)
  return rows.flatMap((row) => row.labels)
}

export function createLaterLabeling(db: Db, labeler: LaterLabeler, publish: () => void) {
  let active: Promise<void> | undefined
  let requested = false

  async function drain() {
    const byVersion = new Map<string, string[]>()
    let known: string[] | undefined
    for (;;) {
      const queue = await db.select({ id }).from(laterItems).where(eligible)
        .orderBy(laterItems.savedAt, id).limit(20)
      if (!queue.length) return
      known ??= await recentLabels(db)
      for (const candidate of queue) {
        const [item] = await db.update(laterItems).set({
          labelAttempts: sql`${labelAttempts} + 1`, labelRetryAt: sql`now() + interval '30 minutes'`,
        }).where(and(eq(id, candidate.id), eligible)).returning({ title, site, readerContent, labelAttempts })
        if (!item) continue
        const version = item.readerContent?.status === 'ready' ? item.readerContent.version : undefined
        let suggested = version ? byVersion.get(version) : undefined
        if (!suggested) {
          try {
            suggested = await labeler.suggest(item, [...new Set(known)])
          } catch {
            console.warn('[later] label suggestion failed')
            continue
          }
          if (version) byVersion.set(version, suggested)
        }
        const written = await db.update(laterItems).set({
          labels: suggested, labelsAssigned: true, labelRetryAt: null, updatedAt: writeTimestamp,
        }).where(and(eq(id, candidate.id), unassigned, eq(labelAttempts, item.labelAttempts))).returning({ id })
        if (written.length) {
          known.unshift(...suggested)
          publish()
        }
      }
      if (queue.length < 20) return
    }
  }

  return function refresh() {
    requested = true
    return active ??= (async () => {
      try {
        do {
          requested = false
          await drain()
        } while (requested)
      } catch {
        console.error('[later] could not refresh labels')
      } finally {
        active = undefined
      }
    })()
  }
}

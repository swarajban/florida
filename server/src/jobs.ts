import type { SchedulerResult } from '@florida/scheduler'
import type { ChangeBus } from './changes.js'
import type { BriefRow } from './db/schema.js'
import type { CalendarSyncService } from './google/sync.js'

export interface JobDeps {
  sync: Pick<CalendarSyncService, 'syncAll' | 'ensureAllWatches'>
  reschedule: () => Promise<SchedulerResult>
  /** Notified after every scheduler run so `/api/events` subscribers pull. */
  changes?: Pick<ChangeBus, 'publish'>
  /** Writes the daily brief and weekly review that are due and missing; absent when Claude is not configured. */
  ensureBriefs?: () => Promise<BriefRow[]>
  briefDue?: (now: Date) => boolean
  planDue?: (now: number) => boolean
  refreshAllDayJudgments?: () => Promise<void>
  repairJudgmentCursors?: () => Promise<void>
  refreshLater?: (hourly: boolean) => Promise<void>
  laterPending?: () => boolean
  archiveLater?: () => Promise<boolean>
}

const MINUTE = 60_000
const HOUR = 60 * MINUTE

const STARTUP_DELAY = 5_000
const TICK_INTERVAL = 15 * MINUTE
const WATCH_INTERVAL = 6 * HOUR
const ARCHIVE_INTERVAL = 24 * HOUR

/** Starts the periodic jobs and returns a function that stops them. */
export function startJobs(deps: JobDeps): () => void {
  const startedAt = Date.now()
  let running = false

  function every(interval: number) {
    let lastSlot = 0
    return (now: number): boolean => {
      const slot = Math.floor((now - startedAt) / interval)
      if (slot <= lastSlot) return false
      lastSlot = slot
      return true
    }
  }
  const syncDue = every(HOUR)
  const watchesDue = every(WATCH_INTERVAL)
  const archiveDue = every(ARCHIVE_INTERVAL)

  async function run(name: string, job: () => Promise<void>): Promise<void> {
    const started = Date.now()
    try {
      await job()
      console.log(`[jobs] ${name}: ok in ${Date.now() - started}ms`)
    } catch (err) {
      console.error(`[jobs] ${name}: failed after ${Date.now() - started}ms:`, err instanceof Error ? err.message : err)
    }
  }

  const reschedule = async (): Promise<void> => {
    await deps.reschedule()
    deps.changes?.publish()
  }

  const briefs = async (): Promise<void> => {
    const written = (await deps.ensureBriefs?.()) ?? []
    if (written.length > 0) deps.changes?.publish()
  }
  async function tick(startup = false): Promise<void> {
    if (running) {
      console.log('[jobs] tick: skipped, previous run still active')
      return
    }
    const now = Date.now()
    const syncNow = startup || syncDue(now)
    const watchNow = startup || watchesDue(now)
    const archiveNow = deps.archiveLater !== undefined && (startup || archiveDue(now))
    const laterNow = syncNow || deps.laterPending?.() === true
    const briefNow = deps.ensureBriefs !== undefined && (syncNow || (deps.briefDue?.(new Date(now)) ?? true))
    if (!syncNow && !watchNow && !archiveNow && !laterNow && !briefNow && deps.planDue?.(now) === false) return
    running = true
    try {
      if (startup) {
        if (deps.repairJudgmentCursors !== undefined) await run('repair judgments', deps.repairJudgmentCursors)
        if (deps.refreshAllDayJudgments !== undefined) {
          await run('refresh judgments', deps.refreshAllDayJudgments)
          await run('reschedule', reschedule)
        }
      }
      if (watchNow) await run('watches', () => deps.sync.ensureAllWatches())
      if (syncNow) {
        await run('sync', () => deps.sync.syncAll())
        if (deps.refreshAllDayJudgments !== undefined) await run('refresh judgments', deps.refreshAllDayJudgments)
      }
      if (archiveNow && deps.archiveLater !== undefined) {
        const archive = deps.archiveLater
        await run('later archive', async () => { await archive() })
      }
      if (laterNow && deps.refreshLater !== undefined) {
        const refresh = deps.refreshLater
        await run('later refresh', () => refresh(syncNow && !startup))
      }
      await run('reschedule', reschedule)
      if (briefNow) await run('briefs', briefs)
    } finally {
      running = false
    }
  }

  const startupTimer = setTimeout(() => void tick(true), STARTUP_DELAY)
  const timer = setInterval(() => void tick(), TICK_INTERVAL)
  return () => {
    clearTimeout(startupTimer)
    clearInterval(timer)
  }
}

import { serve } from '@hono/node-server'
import { ClaudeBriefWriter } from './ai/brief.js'
import { ClaudeLaterLabeler } from './ai/label-later.js'
import { ClaudeTaskParser } from './ai/parse-task.js'
import { ClaudeCategorySuggester } from './ai/suggest-category.js'
import { createApp } from './app.js'
import { briefJob } from './briefs.js'
import { ChangeBus } from './changes.js'
import { loadConfig } from './config.js'
import { createDb } from './db/client.js'
import { GoogleSync } from './google/sync.js'
import { refreshAllDayJudgments, repairLegacyJudgmentCursors } from './google/all-day-state.js'
import { startJobs } from './jobs.js'
import { archiveStaleLater, createLaterRefresh } from './later-jobs.js'
import { createLaterLabeling } from './later-labeling.js'
import { runScheduling } from './scheduling.js'
import type { PlanTiming } from './scheduling.js'

const config = loadConfig()
const { db, close } = createDb(config.DATABASE_URL)
const sync = new GoogleSync(db, config)
const changes = new ChangeBus()
let planTiming: PlanTiming | undefined
const planCommitted = (timing: PlanTiming) => { planTiming = timing }
const reschedule = async (reason?: string) => {
  try {
    return await runScheduling(db, config, new Date(), reason, planCommitted)
  } catch (error) {
    planTiming = undefined
    throw error
  }
}
const claude =
  config.ANTHROPIC_API_KEY === undefined ? undefined : { apiKey: config.ANTHROPIC_API_KEY, model: config.ANTHROPIC_MODEL }
const briefWriter = claude === undefined ? undefined : new ClaudeBriefWriter(claude)
const aiDeps =
  claude === undefined || briefWriter === undefined
    ? {}
    : { ai: new ClaudeTaskParser(claude), categorySuggester: new ClaudeCategorySuggester(claude), briefWriter }
let laterDirty = false
let laterPlanning = false
const replanLater = async () => {
  laterDirty = true
  if (laterPlanning) return
  laterPlanning = true
  try {
    do {
      laterDirty = false
      await reschedule('rescheduled due to Later queue update')
      changes.publish()
    } while (laterDirty)
  } catch {
    laterDirty = true
    console.error('[jobs] Could not refresh the Catch up plan')
  } finally {
    laterPlanning = false
  }
}
const refreshLabels = claude === undefined ? undefined : createLaterLabeling(db, new ClaudeLaterLabeler(claude), () => changes.publish())
const later = createLaterRefresh(db, () => { void replanLater() }, undefined, refreshLabels)
const laterChanged = (needsEnrichment: boolean) => {
  void replanLater()
  if (needsEnrichment) void later.refresh(true).catch((error: Error) => console.error('[jobs]', error.message))
}
const app = createApp({ db, config, sync, reschedule, changes, planCommitted, laterChanged, ...aiDeps })
if (claude === undefined) console.log('[server] ANTHROPIC_API_KEY not set; /api/ai/* disabled')

const server = serve({ fetch: app.fetch, port: config.PORT }, (info) => {
  console.log(`[server] listening on port ${info.port}, public URL ${config.PUBLIC_URL}`)
})
const briefs = briefWriter === undefined ? undefined : briefJob(db, briefWriter)
const stopJobs = startJobs({
  sync,
  reschedule,
  changes,
  archiveLater: () => archiveStaleLater(db),
  refreshLater: (hourly) => later.refresh(false, hourly),
  laterPending: later.isPending,
  planDue: (now) => planTiming === undefined || planTiming.nextReplanAt <= now,
  refreshAllDayJudgments: () => refreshAllDayJudgments(db),
  repairJudgmentCursors: () => repairLegacyJudgmentCursors(db),
  ...(briefs === undefined ? {} : {
    ensureBriefs: briefs,
    briefDue: (now) => planTiming === undefined || briefs.isDue(now, planTiming.timeZone),
  }),
})

let shuttingDown = false
function shutdown(signal: string): void {
  if (shuttingDown) return
  shuttingDown = true
  console.log(`[server] ${signal} received, shutting down`)
  stopJobs()
  server.close(() => {
    void close().finally(() => process.exit(0))
  })
  setTimeout(() => process.exit(1), 10_000).unref()
}

process.on('SIGTERM', () => shutdown('SIGTERM'))
process.on('SIGINT', () => shutdown('SIGINT'))

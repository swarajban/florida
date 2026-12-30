import { describe, expect, it, vi } from 'vitest'
import { startJobs } from '../src/jobs.js'
import { nextPlanCheck } from '../src/scheduling.js'

const MINUTE = 60_000
const emptyPlan = { placements: [], unscheduled: [], optional: [], routine: [], missed: [], capacity: [] }

describe('automatic judgment background job', () => {
  it('backfills at startup before Google work and again after sync before rescheduling', async () => {
    vi.useFakeTimers()
    const calls: string[] = []
    const stop = startJobs({
      sync: {
        ensureAllWatches: async () => { calls.push('watches') },
        syncAll: async () => { calls.push('sync') },
      },
      refreshAllDayJudgments: async () => { calls.push('backfill') },
      reschedule: async () => {
        calls.push('reschedule')
        return { placements: [], unscheduled: [], optional: [], routine: [], missed: [], capacity: [] }
      },
    })
    try {
      expect(calls).toEqual([])
      await vi.advanceTimersByTimeAsync(5000)
      expect(calls).toEqual(['backfill', 'reschedule', 'watches', 'sync', 'backfill', 'reschedule'])
    } finally {
      stop()
      vi.useRealTimers()
    }
  })

  it('repairs old cursors only at startup before refresh and publication', async () => {
    vi.useFakeTimers()
    const calls: string[] = []
    const stop = startJobs({
      sync: {
        ensureAllWatches: async () => { calls.push('watches') },
        syncAll: async () => { calls.push('sync') },
      },
      repairJudgmentCursors: async () => { calls.push('repair') },
      refreshAllDayJudgments: async () => { calls.push('refresh') },
      changes: { publish: () => { calls.push('publish') } },
      reschedule: async () => {
        calls.push('reschedule')
        return { placements: [], unscheduled: [], optional: [], routine: [], missed: [], capacity: [] }
      },
    })
    try {
      await vi.advanceTimersByTimeAsync(5000)
      expect(calls).toEqual(['repair', 'refresh', 'reschedule', 'publish', 'watches', 'sync', 'refresh', 'reschedule', 'publish'])
      await vi.advanceTimersByTimeAsync(60 * 60_000)
      expect(calls.filter((call) => call === 'repair')).toHaveLength(1)
      expect(calls.filter((call) => call === 'sync')).toHaveLength(2)
    } finally {
      stop()
      vi.useRealTimers()
    }
  })
})

describe('shared background tick', () => {
  it.each([false, true])('leaves horizon-only work to the hourly pass (slipped placement: %s)', async (slipped) => {
    vi.useFakeTimers()
    const start = Date.parse('2026-12-25T02:00:00Z')
    vi.setSystemTime(start)
    const calls: string[] = []
    let nextReplanAt = start
    const stop = startJobs({
      sync: {
        ensureAllWatches: async () => { calls.push('watches') },
        syncAll: async () => { calls.push('sync') },
      },
      refreshLater: async () => { calls.push('later') },
      ensureBriefs: async () => { calls.push('briefs'); return [] },
      briefDue: () => false,
      planDue: (now) => now >= nextReplanAt,
      reschedule: async () => {
        calls.push('plan')
        const plan = {
          ...emptyPlan,
          unscheduled: [{ taskId: 'full-horizon', reason: 'no_fit_in_horizon' as const, unplacedMinutes: 30 }],
          placements: slipped && Date.now() < start + 15 * MINUTE ? [{
            taskId: 'already-placed', pinned: false, start: '2026-12-25T02:06:00Z', end: '2026-12-25T02:12:00Z',
          }] : [],
        }
        nextReplanAt = nextPlanCheck({
          now: new Date().toISOString(),
          routine: { timeZone: 'UTC', blocks: [] }, busy: [], tasks: [],
        }, plan, [], [])
        return plan
      },
    })
    try {
      await vi.advanceTimersByTimeAsync(5_000)
      expect(calls.splice(0)).toEqual(['watches', 'sync', 'later', 'plan', 'briefs'])
      await vi.advanceTimersByTimeAsync(15 * MINUTE - 5_000)
      expect(calls.splice(0)).toEqual(slipped ? ['plan'] : [])
      await vi.advanceTimersByTimeAsync(45 * MINUTE - 1)
      expect(calls).toEqual([])
      await vi.advanceTimersByTimeAsync(1)
      expect(calls).toEqual(['sync', 'later', 'plan', 'briefs'])
    } finally {
      stop()
      vi.useRealTimers()
    }
  })

  it('does no database job between startup and the hourly boundary when nothing is due', async () => {
    vi.useFakeTimers()
    vi.setSystemTime(0)
    const calls: [string, number][] = []
    const laterPasses: boolean[] = []
    const record = (name: string) => { calls.push([name, Date.now()]) }
    const stop = startJobs({
      sync: {
        ensureAllWatches: async () => { record('watches') },
        syncAll: async () => { record('sync') },
      },
      reschedule: async () => { record('plan'); return emptyPlan },
      ensureBriefs: async () => { record('briefs'); return [] },
      refreshLater: async (hourly) => { record('later'); laterPasses.push(hourly) },
      archiveLater: async () => { record('archive'); return false },
      planDue: () => false,
      briefDue: () => false,
      laterPending: () => false,
    })
    try {
      await vi.advanceTimersByTimeAsync(5_000)
      expect(calls).toEqual(['watches', 'sync', 'archive', 'later', 'plan', 'briefs'].map((name) => [name, 5_000]))
      calls.length = 0
      await vi.advanceTimersByTimeAsync(60 * MINUTE - 5_001)
      expect(calls).toEqual([])
      await vi.advanceTimersByTimeAsync(1)
      expect(calls).toEqual(['sync', 'later', 'plan', 'briefs'].map((name) => [name, 60 * MINUTE]))
      expect(laterPasses).toEqual([false, true])
    } finally {
      stop()
      vi.useRealTimers()
    }
  })

  it('runs due work on non-hourly boundaries and continues after a job fails', async () => {
    vi.useFakeTimers()
    vi.setSystemTime(0)
    const calls: string[] = []
    const stop = startJobs({
      sync: {
        ensureAllWatches: async () => {},
        syncAll: async () => { if (Date.now() >= 60 * MINUTE) throw new Error('sync failed') },
      },
      reschedule: async () => { calls.push('plan'); return emptyPlan },
      ensureBriefs: async () => { calls.push('briefs'); return [] },
      refreshLater: async () => {
        calls.push('later')
        if (Date.now() === 30 * MINUTE) throw new Error('Later failed')
      },
      planDue: (now) => now >= 8 * MINUTE && now <= 15 * MINUTE,
      briefDue: (now) => now.getTime() === 45 * MINUTE,
      laterPending: () => Date.now() === 30 * MINUTE,
    })
    try {
      await vi.advanceTimersByTimeAsync(15 * MINUTE - 1)
      expect(calls.splice(0)).toEqual(['later', 'plan', 'briefs'])
      await vi.advanceTimersByTimeAsync(1)
      expect(calls.splice(0)).toEqual(['plan'])
      await vi.advanceTimersByTimeAsync(15 * MINUTE)
      expect(calls.splice(0)).toEqual(['later', 'plan'])
      await vi.advanceTimersByTimeAsync(15 * MINUTE)
      expect(calls.splice(0)).toEqual(['plan', 'briefs'])
      await vi.advanceTimersByTimeAsync(15 * MINUTE)
      expect(calls).toEqual(['later', 'plan', 'briefs'])
    } finally {
      stop()
      vi.useRealTimers()
    }
  })

  it('skips overlapping ticks', async () => {
    vi.useFakeTimers()
    const gate = Promise.withResolvers<void>()
    const syncAll = vi.fn(() => gate.promise)
    const reschedule = vi.fn(async () => emptyPlan)
    const stop = startJobs({ sync: { syncAll, ensureAllWatches: async () => {} }, reschedule })
    try {
      await vi.advanceTimersByTimeAsync(60 * MINUTE)
      expect(syncAll).toHaveBeenCalledTimes(1)
      expect(reschedule).not.toHaveBeenCalled()
      gate.resolve()
      await vi.advanceTimersByTimeAsync(0)
      expect(reschedule).toHaveBeenCalledTimes(1)
      await vi.advanceTimersByTimeAsync(15 * MINUTE)
      expect(syncAll).toHaveBeenCalledTimes(2)
      expect(reschedule).toHaveBeenCalledTimes(2)
    } finally {
      stop()
      vi.useRealTimers()
    }
  })
})

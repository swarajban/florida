import type { Attention, CatchUpBlock, CatchUpSettings, DayCapacity, DayKind, DeadlineType, MissedCommitment, Priority, RoutineSlot, TaskContext, UnscheduledReason } from '@florida/scheduler'
import { sql } from 'drizzle-orm'
import { boolean, index, integer, jsonb, pgTable, text, timestamp, uniqueIndex } from 'drizzle-orm/pg-core'
import { DEFAULT_CATCH_UP } from '../config.js'
import type { RecurrenceRule, RecurringTaskTemplate } from '../recurrence.js'
import type { ReaderContent } from '../later-reader.js'
import type { TaskSource } from '../task-source.js'

const ts = (name: string) => timestamp(name, { withTimezone: true, mode: 'date' })

export const laterItems = pgTable('later_items', {
  id: text('id').primaryKey(),
  url: text('url').notNull(),
  canonicalUrl: text('canonical_url').notNull(),
  title: text('title').notNull(),
  site: text('site').notNull(),
  kind: text('kind', { enum: ['article', 'video', 'other'] }).notNull(),
  labels: jsonb('labels').$type<string[]>().notNull().default([]),
  labelsAssigned: boolean('labels_assigned').notNull().default(false),
  labelAttempts: integer('label_attempts').notNull().default(0),
  labelRetryAt: ts('label_retry_at'),
  isFavorite: boolean('is_favorite').notNull().default(false),
  estMinutes: integer('est_minutes'),
  estMinutesExplicit: boolean('est_minutes_explicit').notNull().default(false),
  contentVersion: text('content_version'),
  readingProgress: jsonb('reading_progress').$type<{
    version: string; position: number; percent: number; movedAt: string
  }>(),
  readerContent: jsonb('reader_content').$type<ReaderContent>(),
  readerAttempts: integer('reader_attempts').notNull().default(0),
  enrichedAt: ts('enriched_at'),
  savedAt: ts('saved_at').notNull(),
  readAt: ts('read_at'),
  archivedAt: ts('archived_at'),
  source: text('source', { enum: ['share', 'mcp', 'manual'] }).notNull(),
  updatedAt: ts('updated_at').notNull(),
  deletedAt: ts('deleted_at'),
}, (table) => [
  index('later_items_updated_idx').on(table.updatedAt),
  index('later_items_reader_pending_idx').on(table.savedAt, table.id)
    .where(sql`${table.deletedAt} is null and ${table.readerContent} is null`),
  index('later_items_labels_pending_idx').on(table.savedAt, table.id)
    .where(sql`${table.deletedAt} is null and not ${table.labelsAssigned} and ${table.kind} = 'article'`),
])

export type LaterItemRow = typeof laterItems.$inferSelect
export type LaterItem = Omit<LaterItemRow,
  'readerContent' | 'readerAttempts' | 'estMinutesExplicit' | 'labelsAssigned' | 'labelAttempts' | 'labelRetryAt'>

export const widgetQuotes = pgTable('widget_quotes', {
  id: integer('id').primaryKey().generatedAlwaysAsIdentity(),
  text: text('text').notNull(),
  author: text('author').notNull(),
  updatedAt: ts('updated_at').notNull(),
  deletedAt: ts('deleted_at'),
}, (table) => [uniqueIndex('widget_quotes_live_text_author_idx').on(table.text, table.author).where(sql`${table.deletedAt} is null`)])

export const scheduleChanges = pgTable('schedule_changes', {
  id: text('id').primaryKey(),
  taskId: text('task_id').notNull(),
  before: jsonb('before').$type<{ start: string; end: string; pinned: boolean; lane: number | null }[]>().notNull(),
  after: jsonb('after').$type<{ start: string; end: string; pinned: boolean; lane: number | null }[]>().notNull(),
  reason: text('reason').notNull(),
  changeType: text('change_type').$type<'created' | 'moved' | 'removed' | 'unscheduled'>().notNull(),
  beforeUnscheduled: jsonb('before_unscheduled').$type<{ reason: UnscheduledReason; unplacedMinutes: number }>(),
  afterUnscheduled: jsonb('after_unscheduled').$type<{ reason: UnscheduledReason; unplacedMinutes: number }>(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
}, (table) => [index('schedule_changes_updated_idx').on(table.updatedAt, table.id)])

export type CategoryArea = 'work' | 'personal'

/** The user's one row of preferences; the routine's time zone lives here. Seeded, never deleted. */
export const settings = pgTable('settings', {
  id: text('id').primaryKey(),
  timeZone: text('time_zone').notNull(),
  catchUp: jsonb('catch_up').$type<CatchUpSettings>().notNull().default(DEFAULT_CATCH_UP),
  updatedAt: ts('updated_at').notNull().defaultNow(),
})

/**
 * The weekly routine: when each kind of task may be worked on, as wall-clock windows in the
 * settings time zone. Time outside every block (sleep, family, gym) is never scheduled, except
 * that a task which cannot otherwise make its hard deadline may spill into the scheduler's
 * overflow window (07:00–23:00) so the deadline is met rather than silently missed.
 *
 * An `optional` block is time the user might work but does not count on (a weekday evening).
 * The plan never uses it; the scheduler only suggests what to do there (`optionalPlacements`).
 *
 * A block that allows nothing is a commitment (the gym): nothing is planned over its occurrences,
 * which the scheduler returns as `routineOccurrences`. Its `alternates` add one more occurrence
 * a week, in the first of those slots the calendar leaves free.
 */
export const routineBlocks = pgTable('routine_blocks', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  days: jsonb('days').$type<number[]>().notNull(),
  start: text('start_time').notNull(),
  end: text('end_time').notNull(),
  allows: jsonb('allows').$type<TaskContext[]>().notNull(),
  optional: boolean('optional').notNull().default(false),
  alternates: jsonb('alternates').$type<RoutineSlot[]>(),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

/**
 * One date that departs from the weekly routine: worked from home, at the office, or not at all.
 * Keyed by its local date in the settings time zone, "YYYY-MM-DD".
 */
export const dayOverrides = pgTable('day_overrides', {
  date: text('date').primaryKey(),
  kind: text('kind').$type<DayKind>().notNull(),
  note: text('note'),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

/** A legacy schedule window: weekdays (0 = Sunday) and "HH:MM" bounds in the schedule's zone. */
export interface ScheduleWindow {
  days: number[]
  start: string
  end: string
}

/** Superseded by `routineBlocks`; kept while shipped clients still require it in `/api/sync`. */
export const schedules = pgTable('schedules', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  timeZone: text('time_zone').notNull(),
  windows: jsonb('windows').$type<ScheduleWindow[]>().notNull(),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

export const categories = pgTable('categories', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  color: text('color'),
  /** Null for the inbox, whose tasks are unfiled. */
  area: text('area').$type<CategoryArea>(),
  scheduleId: text('schedule_id')
    .notNull()
    .references(() => schedules.id),
  sortOrder: integer('sort_order').notNull().default(0),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

export type ProjectStatus = 'thinking' | 'active' | 'on_hold' | 'done'

/**
 * Ongoing work that is more than one task: an app being built, a migration. Only `active`
 * projects are scheduled: tasks of any other status wait, unplaced. A `parallel` project mostly
 * runs itself (an agent does the work), so its tasks default to shared attention and may sit
 * beside other projects' in the plan. `weeklyMinutes` is time to reserve each week even when
 * the project has no tasks; the scheduler fills what its tasks do not cover with project time.
 */
export const projects = pgTable('projects', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  status: text('status').$type<ProjectStatus>().notNull().default('active'),
  categoryId: text('category_id').references(() => categories.id),
  notes: text('notes'),
  nextStep: text('next_step'),
  parallel: boolean('parallel').notNull().default(false),
  weeklyMinutes: integer('weekly_minutes'),
  sortOrder: integer('sort_order').notNull().default(0),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

/** Templates survive completed occurrences. Only actual occurrences are synced as tasks. */
export const taskRecurrences = pgTable('task_recurrences', {
  id: text('id').primaryKey(),
  revision: text('revision').notNull().default(sql`gen_random_uuid()::text`),
  rule: jsonb('rule').$type<RecurrenceRule>().notNull(),
  template: jsonb('template').$type<RecurringTaskTemplate>().notNull(),
  fromDate: text('from_date').notNull(),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
  deletedAt: ts('deleted_at'),
})

export const tasks = pgTable(
  'tasks',
  {
    id: text('id').primaryKey(),
    categoryId: text('category_id')
      .notNull()
      .references(() => categories.id),
    title: text('title').notNull(),
    notes: text('notes'),
    source: jsonb('source').$type<TaskSource>(),
    tags: jsonb('tags').$type<string[]>().notNull().default(sql`'[]'::jsonb`),
    waitingOn: text('waiting_on'),
    waitingUntil: ts('waiting_until'),
    durationMinutes: integer('duration_minutes').notNull(),
    minChunkMinutes: integer('min_chunk_minutes'),
    priority: text('priority').$type<Priority>().notNull(),
    deadlineType: text('deadline_type').$type<DeadlineType>().notNull(),
    dueAt: ts('due_at'),
    someday: boolean('someday').notNull().default(false),
    startAt: ts('start_at'),
    scheduleId: text('schedule_id').references(() => schedules.id),
    mustHappenOnDay: boolean('must_happen_on_day').notNull().default(false),
    context: text('context').$type<TaskContext>().notNull().default('computer'),
    projectId: text('project_id').references(() => projects.id),
    /** Null follows the project: shared when it is `parallel`, otherwise full. */
    attention: text('attention').$type<Attention>(),
    pinnedStart: ts('pinned_start'),
    recurrence: jsonb('recurrence').$type<RecurrenceRule>(),
    recurrenceSeriesId: text('recurrence_series_id').references(() => taskRecurrences.id),
    recurrenceDate: text('recurrence_date'),
    // Retained after detaching from a stopped series, so stale snapshots cannot enable it again.
    recurrenceRevision: text('recurrence_revision'),
    completedMinutes: integer('completed_minutes').notNull().default(0),
    completedAt: ts('completed_at'),
    createdAt: ts('created_at').notNull().defaultNow(),
    updatedAt: ts('updated_at').notNull().defaultNow(),
    deletedAt: ts('deleted_at'),
  },
  (t) => [
    index('tasks_updated_at_idx').on(t.updatedAt),
    uniqueIndex('tasks_recurrence_date_idx').on(t.recurrenceSeriesId, t.recurrenceDate),
  ],
)

/** Scheduler output. Derived data: replaced wholesale on every run. */
export const placements = pgTable('placements', {
  id: text('id').primaryKey(),
  taskId: text('task_id')
    .notNull()
    .references(() => tasks.id, { onDelete: 'cascade' }),
  startAt: ts('start_at').notNull(),
  endAt: ts('end_at').notNull(),
  pinned: boolean('pinned').notNull(),
  /** Shared-attention work only: which side-by-side lane the block is in, from 0. */
  lane: integer('lane'),
  computedAt: ts('computed_at').notNull(),
})

/**
 * Scheduler output: time reserved for a project beyond its tasks, from its weekly budget. Blocks
 * that have not ended are replaced on every run. Ended blocks stay for two weeks: there is no
 * task behind project time to mark done, so a past block is what counts as time spent.
 */
export const projectPlacements = pgTable('project_placements', {
  id: text('id').primaryKey(),
  projectId: text('project_id')
    .notNull()
    .references(() => projects.id, { onDelete: 'cascade' }),
  /** Local date of the Sunday starting the week whose budget this block draws on. */
  weekOf: text('week_of').notNull(),
  startAt: ts('start_at').notNull(),
  endAt: ts('end_at').notNull(),
  lane: integer('lane'),
  computedAt: ts('computed_at').notNull(),
})

/** Scheduler output: occurrences of commitments (the gym). Derived data, replaced with `placements`. */
export const routineOccurrences = pgTable('routine_occurrences', {
  id: text('id').primaryKey(),
  /** The commitment's routine block; not a foreign key, since the rows are replaced on every run. */
  blockId: text('block_id').notNull(),
  startAt: ts('start_at').notNull(),
  endAt: ts('end_at').notNull(),
  computedAt: ts('computed_at').notNull(),
})

/** Scheduler output that is one value, not rows: one row, replaced on every run. */
export const planSummary = pgTable('plan_summary', {
  id: text('id').primaryKey(),
  missed: jsonb('missed').$type<MissedCommitment[]>().notNull(),
  capacity: jsonb('capacity').$type<DayCapacity[]>().notNull(),
  catchUpBlocks: jsonb('catch_up_blocks').$type<CatchUpBlock[]>().notNull().default([]),
  computedAt: ts('computed_at').notNull(),
})

export type BriefKind = 'daily' | 'weekly'

/**
 * What Claude wrote about a day (the morning brief) or a week (the Sunday review). One row per
 * kind and local date; regenerating replaces it. Never on the path of a keystroke or a placement.
 */
export const briefs = pgTable(
  'briefs',
  {
    id: text('id').primaryKey(),
    kind: text('kind').$type<BriefKind>().notNull(),
    /** The local day a daily brief is for; the Sunday starting the week a weekly review covers. */
    date: text('date').notNull(),
    headline: text('headline').notNull(),
    body: text('body').notNull(),
    createdAt: ts('created_at').notNull().defaultNow(),
    updatedAt: ts('updated_at').notNull().defaultNow(),
  },
  (t) => [uniqueIndex('briefs_kind_date_idx').on(t.kind, t.date)],
)

/**
 * Scheduler output: what to do in an optional routine block if the user chooses to work then.
 * Suggestions, not the plan: a task listed here keeps its `placements`. Derived data, replaced
 * with `placements`. Kept apart from them so nothing that reads the plan has to filter.
 */
export const optionalPlacements = pgTable('optional_placements', {
  id: text('id').primaryKey(),
  taskId: text('task_id')
    .notNull()
    .references(() => tasks.id, { onDelete: 'cascade' }),
  /** The optional routine block; not a foreign key, since the rows are replaced on every run. */
  blockId: text('block_id').notNull(),
  startAt: ts('start_at').notNull(),
  endAt: ts('end_at').notNull(),
  computedAt: ts('computed_at').notNull(),
})

/** Scheduler output: tasks it could not (fully) place. Derived data, replaced with `placements`. */
export const unscheduled = pgTable('unscheduled', {
  taskId: text('task_id')
    .primaryKey()
    .references(() => tasks.id, { onDelete: 'cascade' }),
  reason: text('reason').$type<UnscheduledReason>().notNull(),
  unplacedMinutes: integer('unplaced_minutes').notNull(),
  computedAt: ts('computed_at').notNull(),
})

export const googleAccounts = pgTable('google_accounts', {
  id: text('id').primaryKey(),
  email: text('email').notNull().unique(),
  label: text('label').notNull(),
  displayName: text('display_name'),
  refreshTokenEnc: text('refresh_token_enc').notNull(),
  accessToken: text('access_token'),
  accessTokenExpiresAt: ts('access_token_expires_at'),
  createdAt: ts('created_at').notNull().defaultNow(),
  updatedAt: ts('updated_at').notNull().defaultNow(),
})

export const calendars = pgTable(
  'calendars',
  {
    id: text('id').primaryKey(),
    accountId: text('account_id')
      .notNull()
      .references(() => googleAccounts.id),
    googleId: text('google_id').notNull(),
    summary: text('summary').notNull(),
    color: text('color'),
    accessRole: text('access_role').notNull(),
    selected: boolean('selected').notNull().default(true),
    blocksScheduling: boolean('blocks_scheduling').notNull().default(true),
    syncToken: text('sync_token'),
    channelId: text('channel_id'),
    channelResourceId: text('channel_resource_id'),
    channelToken: text('channel_token'),
    channelExpiresAt: ts('channel_expires_at'),
    lastSyncedAt: ts('last_synced_at'),
    createdAt: ts('created_at').notNull().defaultNow(),
    updatedAt: ts('updated_at').notNull().defaultNow(),
  },
  (t) => [uniqueIndex('calendars_account_google_idx').on(t.accountId, t.googleId)],
)

export type AttendeeResponseStatus = 'needsAction' | 'declined' | 'tentative' | 'accepted'

export interface EventAttendee {
  email: string
  displayName: string | null
  responseStatus: AttendeeResponseStatus
  organizer: boolean
  self: boolean
  optional: boolean
}

export interface EventOrganizer {
  email: string
  displayName: string | null
  self: boolean
}

export const events = pgTable(
  'events',
  {
    id: text('id').primaryKey(),
    calendarId: text('calendar_id')
      .notNull()
      .references(() => calendars.id, { onDelete: 'cascade' }),
    googleId: text('google_id').notNull(),
    status: text('status').notNull(),
    summary: text('summary'),
    location: text('location'),
    startAt: ts('start_at'),
    endAt: ts('end_at'),
    allDay: boolean('all_day').notNull(),
    blocksDay: boolean('blocks_day'),
    autoBlocksDay: boolean('auto_blocks_day'),
    blockingReason: text('blocking_reason'),
    transparency: text('transparency'),
    responseStatus: text('response_status'),
    htmlLink: text('html_link'),
    description: text('description'),
    conferenceUrl: text('conference_url'),
    attendees: jsonb('attendees').$type<EventAttendee[]>(),
    organizer: jsonb('organizer').$type<EventOrganizer>(),
    eventType: text('event_type'),
    recurringEventId: text('recurring_event_id'),
    icalUid: text('ical_uid'),
    updatedAt: ts('updated_at').notNull().defaultNow(),
    deletedAt: ts('deleted_at'),
  },
  (t) => [
    uniqueIndex('events_calendar_google_idx').on(t.calendarId, t.googleId),
    index('events_updated_at_idx').on(t.updatedAt),
  ],
)

export type SettingsRow = typeof settings.$inferSelect
export type RoutineBlockRow = typeof routineBlocks.$inferSelect
export type DayOverrideRow = typeof dayOverrides.$inferSelect
export type ProjectRow = typeof projects.$inferSelect
export type ProjectPlacementRow = typeof projectPlacements.$inferSelect
export type BriefRow = typeof briefs.$inferSelect
export type ScheduleRow = typeof schedules.$inferSelect
export type CategoryRow = typeof categories.$inferSelect
export type TaskRow = typeof tasks.$inferSelect
export type PlacementRow = typeof placements.$inferSelect
export type OptionalPlacementRow = typeof optionalPlacements.$inferSelect
export type UnscheduledRow = typeof unscheduled.$inferSelect
export type GoogleAccountRow = typeof googleAccounts.$inferSelect
export type CalendarRow = typeof calendars.$inferSelect
export type EventRow = typeof events.$inferSelect
export type NewEventRow = typeof events.$inferInsert

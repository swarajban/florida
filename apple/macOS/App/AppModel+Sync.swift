import AppKit
import FloridaKit

// Sync never blocks the UI: every entry point here returns at once and the work runs in a Task.
// Syncs start on launch, after every local write, on `changed` server events, every 60 s while
// the app is active, and on ⌘R / "Sync now".

extension AppModel {
    static let periodicSyncInterval: Duration = .seconds(60)

    /// Replaces the sync client and change stream for `config` (nil disconnects) and syncs.
    func applyConfig(_ config: ServerConfig?) {
        if let syncClient { Task { await syncClient.cancelLaterContentPrefetch() } }
        self.config = config
        rejectedWriteCount = 0
        changeStream?.cancel()
        changeStream = nil
        for task in backgroundTasks {
            task.cancel()
        }
        backgroundTasks = []
        suggestionWorker?.cancel()
        suggestionWorker = nil
        suggestionRequests = [:]
        isAIUnavailable = false
        guard let config, let database else {
            syncClient = nil
            aiClient = nil
            return
        }
        syncClient = SyncClient(database: database, config: config)
        aiClient = AIClient(config: config)
        lastSyncError = nil
        scheduleSync()
        startChangeStream(config)
        startPeriodicSync()
        refreshSuggestions()
    }

    /// Saves the server settings to the keychain and reconnects.
    func saveServerConfig(_ config: ServerConfig) throws {
        try tokenStore.save(config)
        applyConfig(config)
    }

    /// Starts a push-then-pull in the background. Overlapping calls queue on the client actor.
    func scheduleSync() {
        #if DEBUG
        refreshEditorDiagnostics()
        #endif
        guard let client = syncClient else { return }
        Task { [weak self] in
            await self?.runSync(client)
        }
    }

    /// Flips and queues a calendar flag locally before asking for sync.
    func setCalendarSelected(id: String, selected: Bool) {
        guard let database else { return }
        let calendar: CalendarInfo
        do {
            guard let current = try database.calendars().first(where: { $0.id == id }) else { return }
            calendar = current
            try database.setCalendarSelected(id: id, selected: selected)
        } catch {
            DiagnosticsRecorder.shared.error("mac.calendar", "setSelected", error)
            statusMessage = "Could not update the calendar: \(error.localizedDescription)"
            return
        }
        DiagnosticsRecorder.shared.record("mac.calendar", selected ? "activated" : "deactivated")
        calendarActivation.setSelected(selected, calendar: calendar) { [weak self] in
            guard NSApplication.shared.isActive else { return }
            DiagnosticsRecorder.shared.record("mac.calendar", "activationPull")
            self?.scheduleSync()
        }
        scheduleSync()
    }

    func setCalendarBlocksScheduling(id: String, blocksScheduling: Bool) {
        guard let database else { return }
        do {
            try database.setCalendarBlocksScheduling(id: id, blocksScheduling: blocksScheduling)
        } catch {
            DiagnosticsRecorder.shared.error("mac.calendar", "setBlocksScheduling", error)
            statusMessage = "Could not update the calendar: \(error.localizedDescription)"
            return
        }
        scheduleSync()
    }

    private func runSync(_ client: SyncClient) async {
        syncsInFlight += 1
        defer { syncsInFlight -= 1 }
        do {
            try await client.sync()
            if client === syncClient { await client.prefetchLaterContent() }
            lastSyncAt = Date()
            let rejected = await client.lastRejectedWrites.count
            if client === syncClient { rejectedWriteCount = rejected }
            lastSyncError = rejected == 0 ? nil : "The server rejected \(rejected) change\(rejected == 1 ? "" : "s")"
        } catch {
            lastSyncError = Self.describe(error)
            let rejected = await client.lastRejectedWrites.count
            if client === syncClient { rejectedWriteCount = rejected }
        }
        do {
            if let calendars = try database?.calendars() { calendarActivation.reconcile(calendars) }
        } catch {
            DiagnosticsRecorder.shared.error("mac.calendar", "reconcileActivation", error)
        }
    }

    private func startChangeStream(_ config: ServerConfig) {
        let stream = ChangeStream(config: config)
        changeStream = stream
        backgroundTasks.append(Task { [weak self] in
            for await event in stream.events {
                guard let self else { return }
                // `connected` also syncs: a reconnect may have missed a notice.
                if event.event == "changed" || event.event == "connected" {
                    self.scheduleSync()
                }
            }
        })
    }

    private func startPeriodicSync() {
        backgroundTasks.append(Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.periodicSyncInterval)
                } catch {
                    return
                }
                guard let self else { return }
                if NSApplication.shared.isActive {
                    self.scheduleSync()
                }
            }
        })
    }

    static func describe(_ error: any Error) -> String {
        guard let syncError = error as? SyncError else {
            return error.localizedDescription
        }
        switch syncError {
        case .unauthorized:
            return "The server rejected the API token — check Settings"
        case .http(let status, _):
            return "Server error \(status)"
        case .transport(let underlying):
            return "Offline: \(underlying.localizedDescription)"
        case .decoding:
            return "Unexpected response from the server"
        }
    }
}

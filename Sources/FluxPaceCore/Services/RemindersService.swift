import EventKit
import Foundation

public struct RemindersSyncResult: Sendable, Hashable {
    public let pulledCompletedTaskIDs: [UUID]
    public let importedTasks: [FlowTask]
    public let pushedCount: Int
    public let updatedReminderIDs: [UUID: String]
    public let scannedListCount: Int
    public let scannedReminderCount: Int

    public init(
        pulledCompletedTaskIDs: [UUID] = [],
        importedTasks: [FlowTask] = [],
        pushedCount: Int = 0,
        updatedReminderIDs: [UUID: String] = [:],
        scannedListCount: Int = 0,
        scannedReminderCount: Int = 0
    ) {
        self.pulledCompletedTaskIDs = pulledCompletedTaskIDs
        self.importedTasks = importedTasks
        self.pushedCount = pushedCount
        self.updatedReminderIDs = updatedReminderIDs
        self.scannedListCount = scannedListCount
        self.scannedReminderCount = scannedReminderCount
    }
}

public enum RemindersServiceError: LocalizedError, Sendable {
    case permissionDenied
    case noWritableSource

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "还没开启系统提醒事项权限，请到「系统设置 > 隐私与安全性 > 提醒事项」允许 FluxPace。"
        case .noWritableSource:
            return "没有找到可写入的提醒事项账户（iCloud 或本地列表）。"
        }
    }
}

public struct ReminderItemSnapshot: Sendable, Hashable {
    public let identifier: String
    public let calendarIdentifier: String
    public let calendarTitle: String
    public let isCalendarWritable: Bool
    public let title: String
    public let notes: String
    public let isCompleted: Bool
    public let dueDate: Date?
    public let priority: Int

    public init(
        identifier: String,
        calendarIdentifier: String,
        calendarTitle: String,
        isCalendarWritable: Bool,
        title: String,
        notes: String,
        isCompleted: Bool,
        dueDate: Date? = nil,
        priority: Int = 0
    ) {
        self.identifier = identifier
        self.calendarIdentifier = calendarIdentifier
        self.calendarTitle = calendarTitle
        self.isCalendarWritable = isCalendarWritable
        self.title = title
        self.notes = notes
        self.isCompleted = isCompleted
        self.dueDate = dueDate
        self.priority = priority
    }
}

/// Pure, deterministic planning & tagging helpers for Reminders sync so logic can be verified offline.
public enum RemindersSyncPlanner {
    public static let tagPrefix = "[FluxPace:"

    public struct PullPlan: Sendable, Hashable {
        public let pulledCompletedTaskIDs: [UUID]
        public let importedTasks: [FlowTask]
        public let matchedSnapshotByTaskID: [UUID: ReminderItemSnapshot]

        public init(
            pulledCompletedTaskIDs: [UUID] = [],
            importedTasks: [FlowTask] = [],
            matchedSnapshotByTaskID: [UUID: ReminderItemSnapshot] = [:]
        ) {
            self.pulledCompletedTaskIDs = pulledCompletedTaskIDs
            self.importedTasks = importedTasks
            self.matchedSnapshotByTaskID = matchedSnapshotByTaskID
        }
    }

    public static func parseTaskID(from notes: String) -> UUID? {
        guard let startRange = notes.range(of: tagPrefix) else { return nil }
        let afterPrefix = notes[startRange.upperBound...]
        guard let endBracket = afterPrefix.firstIndex(of: "]") else { return nil }
        return UUID(uuidString: String(afterPrefix[..<endBracket]))
    }

    public static func stripTag(from notes: String) -> String {
        let lines = notes.components(separatedBy: .newlines)
        let kept = lines.filter { line in
            !line.trimmingCharacters(in: .whitespaces).hasPrefix(tagPrefix)
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func appendTag(taskID: UUID, to notes: String?) -> String {
        let tag = "\(tagPrefix)\(taskID.uuidString)]"
        let cleaned = stripTag(from: notes ?? "")
        return cleaned.isEmpty ? tag : "\(tag)\n\(cleaned)"
    }

    public static func buildNotes(for task: FlowTask) -> String {
        let tag = "\(tagPrefix)\(task.id.uuidString)]"
        let cleaned = stripTag(from: task.notes)
        return cleaned.isEmpty ? tag : "\(tag)\n\(cleaned)"
    }

    public static func mapTaskPriority(_ priority: TaskPriority) -> Int {
        switch priority {
        case .urgent: return 1
        case .high: return 3
        case .normal: return 5
        case .low: return 9
        }
    }

    public static func mapReminderPriority(_ value: Int) -> TaskPriority {
        switch value {
        case 1...2: return .urgent
        case 3...4: return .high
        case 6...9: return .low
        default: return .normal
        }
    }

    public static func filterIncludedListIDs(allListIDs: [String], ignoredListIDs: Set<String>) -> [String] {
        allListIDs.filter { !ignoredListIDs.contains($0) }
    }

    public static func planPull(tasks: [FlowTask], snapshots: [ReminderItemSnapshot]) -> PullPlan {
        var snapshotByTaskID: [UUID: ReminderItemSnapshot] = [:]
        var snapshotByReminderID: [String: ReminderItemSnapshot] = [:]

        for snap in snapshots {
            snapshotByReminderID[snap.identifier] = snap
            if let taskID = parseTaskID(from: snap.notes) {
                snapshotByTaskID[taskID] = snap
            }
        }

        let linkedReminderIDs = Set(tasks.compactMap(\.reminderID))
        var matchedSnapshotByTaskID: [UUID: ReminderItemSnapshot] = [:]
        var pulledCompletedIDs: [UUID] = []

        for task in tasks {
            let match = task.reminderID.flatMap { snapshotByReminderID[$0] } ?? snapshotByTaskID[task.id]
            guard let snap = match else { continue }
            matchedSnapshotByTaskID[task.id] = snap

            if task.status != .completed && task.status != .archived && snap.isCompleted {
                pulledCompletedIDs.append(task.id)
            }
        }

        var importedTasks: [FlowTask] = []
        for snap in snapshots {
            let trimmedTitle = snap.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !snap.isCompleted,
                  !trimmedTitle.isEmpty,
                  parseTaskID(from: snap.notes) == nil,
                  !linkedReminderIDs.contains(snap.identifier) else {
                continue
            }

            let newID = UUID()
            let newTask = FlowTask(
                id: newID,
                title: trimmedTitle,
                notes: stripTag(from: snap.notes),
                category: .admin,
                priority: mapReminderPriority(snap.priority),
                energyLevel: .medium,
                rawEstimatedMinutes: 30,
                status: .inbox,
                deadline: snap.dueDate,
                reminderID: snap.identifier
            )
            importedTasks.append(newTask)
        }

        return PullPlan(
            pulledCompletedTaskIDs: pulledCompletedIDs,
            importedTasks: importedTasks,
            matchedSnapshotByTaskID: matchedSnapshotByTaskID
        )
    }
}

@MainActor
public protocol RemindersServiceProtocol: AnyObject {
    var authorizationState: CalendarAuthorizationState { get }
    func requestAccess() async -> Bool
    func listReminderLists() -> [CalendarSummary]
    func syncBidirectional(
        tasks: [FlowTask],
        writeListName: String,
        ignoredListIDs: Set<String>
    ) async throws -> RemindersSyncResult
}

@MainActor
public final class EventKitRemindersService: RemindersServiceProtocol {
    private var store = EKEventStore()
    private var hasConfirmedSessionAccess = false

    public init() {}

    public var authorizationState: CalendarAuthorizationState {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .fullAccess || hasConfirmedSessionAccess {
            return .fullAccess
        }
        switch status {
        case .notDetermined:
            return .notDetermined
        case .fullAccess:
            return .fullAccess
        case .writeOnly:
            return .writeOnly
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }

    public func requestAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToReminders()
            hasConfirmedSessionAccess = granted
            if granted {
                store.reset()
                store = EKEventStore()
                store.refreshSourcesIfNecessary()
            }
            return granted
        } catch {
            hasConfirmedSessionAccess = false
            return false
        }
    }

    public func listReminderLists() -> [CalendarSummary] {
        guard authorizationState.canReadAndWrite else { return [] }
        return fetchReminderCalendars().map { cal in
            CalendarSummary(
                id: cal.calendarIdentifier,
                title: cal.title,
                sourceTitle: cal.source?.title ?? "本地",
                isWritable: cal.allowsContentModifications
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func syncBidirectional(
        tasks: [FlowTask],
        writeListName: String,
        ignoredListIDs: Set<String>
    ) async throws -> RemindersSyncResult {
        guard authorizationState.canReadAndWrite else {
            throw RemindersServiceError.permissionDenied
        }

        store.refreshSourcesIfNecessary()
        let allCalendars = fetchReminderCalendars()
        let readCalendars = allCalendars.filter { !ignoredListIDs.contains($0.calendarIdentifier) }
        let normalizedWriteName = normalizedListName(writeListName)
        var writeTargetCalendar: EKCalendar? = allCalendars.first {
            $0.allowsContentModifications &&
                ($0.title == normalizedWriteName || $0.title.localizedCaseInsensitiveCompare(normalizedWriteName) == .orderedSame)
        }

        let snapshots = await fetchReminders(in: readCalendars)
        let pullPlan = RemindersSyncPlanner.planPull(tasks: tasks, snapshots: snapshots)

        var hasPendingChanges = false
        var pushedCount = 0
        var updatedReminderIDs: [UUID: String] = [:]

        // 1. Tag newly imported reminders in Apple Reminders when their list is writable
        for imported in pullPlan.importedTasks {
            if let remID = imported.reminderID {
                updatedReminderIDs[imported.id] = remID
                if let ekReminder = store.calendarItem(withIdentifier: remID) as? EKReminder,
                   ekReminder.calendar?.allowsContentModifications == true {
                    ekReminder.notes = RemindersSyncPlanner.appendTag(taskID: imported.id, to: ekReminder.notes)
                    if (try? store.save(ekReminder, commit: false)) != nil {
                        hasPendingChanges = true
                    }
                }
            }
        }

        // 2. Push active FluxPace tasks & completed statuses -> Reminders
        let pulledCompletedSet = Set(pullPlan.pulledCompletedTaskIDs)
        for task in tasks where task.status != .archived {
            let existingSnap = pullPlan.matchedSnapshotByTaskID[task.id]

            if task.status == .completed || pulledCompletedSet.contains(task.id) {
                if let snap = existingSnap,
                   !snap.isCompleted,
                   snap.isCalendarWritable,
                   let ekReminder = store.calendarItem(withIdentifier: snap.identifier) as? EKReminder {
                    ekReminder.isCompleted = true
                    ekReminder.completionDate = task.completedAt ?? Date()
                    if (try? store.save(ekReminder, commit: false)) != nil {
                        hasPendingChanges = true
                        pushedCount += 1
                    }
                }
                continue
            }

            if let snap = existingSnap {
                updatedReminderIDs[task.id] = snap.identifier
                if snap.isCalendarWritable,
                   let ekReminder = store.calendarItem(withIdentifier: snap.identifier) as? EKReminder {
                    apply(task: task, to: ekReminder)
                    if (try? store.save(ekReminder, commit: false)) != nil {
                        hasPendingChanges = true
                        pushedCount += 1
                    }
                }
            } else {
                let target: EKCalendar
                if let existingTarget = writeTargetCalendar {
                    target = existingTarget
                } else {
                    let created = try ensureReminderCalendar(named: normalizedWriteName)
                    writeTargetCalendar = created
                    target = created
                }

                let ekReminder = EKReminder(eventStore: store)
                ekReminder.calendar = target
                apply(task: task, to: ekReminder)
                if (try? store.save(ekReminder, commit: false)) != nil {
                    hasPendingChanges = true
                    updatedReminderIDs[task.id] = ekReminder.calendarItemIdentifier
                    pushedCount += 1
                }
            }
        }

        if hasPendingChanges {
            try store.commit()
        }

        return RemindersSyncResult(
            pulledCompletedTaskIDs: pullPlan.pulledCompletedTaskIDs,
            importedTasks: pullPlan.importedTasks,
            pushedCount: pushedCount,
            updatedReminderIDs: updatedReminderIDs,
            scannedListCount: readCalendars.count,
            scannedReminderCount: snapshots.count
        )
    }

    // MARK: - Private EventKit Helpers

    private func fetchReminderCalendars() -> [EKCalendar] {
        let initial = store.calendars(for: .reminder)
        if initial.isEmpty && authorizationState.canReadAndWrite {
            store.reset()
            store = EKEventStore()
            store.refreshSourcesIfNecessary()
            return store.calendars(for: .reminder)
        }
        return initial
    }

    private func fetchReminders(in calendars: [EKCalendar]) async -> [ReminderItemSnapshot] {
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForReminders(in: calendars)
        nonisolated(unsafe) let eventStore = store
        nonisolated(unsafe) let sendablePredicate = predicate
        return await withCheckedContinuation { continuation in
            Self.startFetchReminders(
                store: eventStore,
                predicate: sendablePredicate,
                continuation: continuation
            )
        }
    }

    /// Runs `EKEventStore.fetchReminders` from a `nonisolated` context so EventKit's completion
    /// handler (which fires on `com.apple.eventkit.reminders.search`) does not inherit `@MainActor`
    /// isolation and trigger a Swift 6 `_swift_task_checkIsolatedSwift` trap.
    private nonisolated static func startFetchReminders(
        store: EKEventStore,
        predicate: NSPredicate,
        continuation: CheckedContinuation<[ReminderItemSnapshot], Never>
    ) {
        store.fetchReminders(matching: predicate) { reminders in
            let items = Self.snapshotReminders(reminders)
            continuation.resume(returning: items)
        }
    }

    internal nonisolated static func bridgeBackgroundFetch(
        _ starter: @Sendable (@escaping @Sendable ([EKReminder]?) -> Void) -> Void
    ) async -> [ReminderItemSnapshot] {
        await withCheckedContinuation { continuation in
            starter { reminders in
                continuation.resume(returning: snapshotReminders(reminders))
            }
        }
    }

    private nonisolated static func snapshotReminders(_ reminders: [EKReminder]?) -> [ReminderItemSnapshot] {
        let cal = Calendar.current
        return (reminders ?? []).map { rem in
            let due = rem.dueDateComponents.flatMap { cal.date(from: $0) }
            return ReminderItemSnapshot(
                identifier: rem.calendarItemIdentifier,
                calendarIdentifier: rem.calendar?.calendarIdentifier ?? "",
                calendarTitle: rem.calendar?.title ?? "提醒事项",
                isCalendarWritable: rem.calendar?.allowsContentModifications ?? false,
                title: rem.title ?? "",
                notes: rem.notes ?? "",
                isCompleted: rem.isCompleted,
                dueDate: due,
                priority: rem.priority
            )
        }
    }

    private func normalizedListName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "FluxPace" : trimmed
    }

    private func ensureReminderCalendar(named title: String) throws -> EKCalendar {
        let targetTitle = normalizedListName(title)
        let existingCalendars = fetchReminderCalendars()
        if let existing = existingCalendars.first(where: {
            $0.allowsContentModifications &&
                ($0.title == targetTitle || $0.title.localizedCaseInsensitiveCompare(targetTitle) == .orderedSame)
        }) {
            return existing
        }

        let newCal = EKCalendar(for: .reminder, eventStore: store)
        newCal.title = targetTitle

        let chosenSource = store.defaultCalendarForNewReminders()?.source
            ?? existingCalendars.first(where: { $0.allowsContentModifications })?.source
            ?? store.sources.first(where: { $0.sourceType == .calDAV && !$0.calendars(for: .reminder).isEmpty })
            ?? store.sources.first(where: { $0.sourceType == .local && !$0.calendars(for: .reminder).isEmpty })
            ?? store.sources.first(where: { $0.sourceType == .calDAV || $0.sourceType == .local || $0.sourceType == .exchange })

        guard let chosenSource else {
            throw RemindersServiceError.noWritableSource
        }

        newCal.source = chosenSource
        do {
            try store.saveCalendar(newCal, commit: true)
            return newCal
        } catch {
            if let fallback = store.defaultCalendarForNewReminders(), fallback.allowsContentModifications {
                return fallback
            }
            if let fallback = store.calendars(for: .reminder).first(where: \.allowsContentModifications) {
                return fallback
            }
            throw error
        }
    }

    private func apply(task: FlowTask, to reminder: EKReminder) {
        reminder.title = task.title
        reminder.priority = RemindersSyncPlanner.mapTaskPriority(task.priority)
        if let due = task.deadline ?? task.scheduledStart {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        } else {
            reminder.dueDateComponents = nil
        }
        reminder.notes = RemindersSyncPlanner.buildNotes(for: task)
    }
}

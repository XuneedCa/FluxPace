import EventKit
import Foundation

public struct RemindersSyncResult: Sendable, Hashable {
    public let pulledCompletedTaskIDs: [UUID]
    public let importedTasks: [FlowTask]
    public let pushedCount: Int
    public let updatedReminderIDs: [UUID: String]

    public init(
        pulledCompletedTaskIDs: [UUID] = [],
        importedTasks: [FlowTask] = [],
        pushedCount: Int = 0,
        updatedReminderIDs: [UUID: String] = [:]
    ) {
        self.pulledCompletedTaskIDs = pulledCompletedTaskIDs
        self.importedTasks = importedTasks
        self.pushedCount = pushedCount
        self.updatedReminderIDs = updatedReminderIDs
    }
}

public enum RemindersServiceError: LocalizedError, Sendable {
    case permissionDenied
    case noWritableSource

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未获得系统提醒事项权限，请在“系统设置 > 隐私与安全性 > 提醒事项”中允许 FluxPace。"
        case .noWritableSource:
            return "未找到可写入的提醒事项账户（iCloud 或本地列表）。"
        }
    }
}

@MainActor
public protocol RemindersServiceProtocol: AnyObject {
    var authorizationState: CalendarAuthorizationState { get }
    func requestAccess() async -> Bool
    func syncBidirectional(tasks: [FlowTask], listName: String) async throws -> RemindersSyncResult
}

private struct ReminderSnapshot: Sendable {
    let identifier: String
    let title: String
    let notes: String
    let isCompleted: Bool
    let dueDate: Date?
    let priority: Int
}

@MainActor
public final class EventKitRemindersService: RemindersServiceProtocol {
    private let store = EKEventStore()
    private static let tagPrefix = "[FluxPace:"

    public init() {}

    public var authorizationState: CalendarAuthorizationState {
        switch EKEventStore.authorizationStatus(for: .reminder) {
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
            return try await store.requestFullAccessToReminders()
        } catch {
            return false
        }
    }

    public func syncBidirectional(tasks: [FlowTask], listName: String) async throws -> RemindersSyncResult {
        guard authorizationState.canReadAndWrite else {
            throw RemindersServiceError.permissionDenied
        }

        let targetCalendar = try ensureReminderCalendar(named: listName)
        let snapshots = await fetchReminders(in: targetCalendar)

        var snapshotByTaskID: [UUID: ReminderSnapshot] = [:]
        var snapshotByReminderID: [String: ReminderSnapshot] = [:]
        var untaggedIncomplete: [ReminderSnapshot] = []

        for snap in snapshots {
            snapshotByReminderID[snap.identifier] = snap
            if let taskID = parseTaskID(from: snap.notes) {
                snapshotByTaskID[taskID] = snap
            } else if !snap.isCompleted && !snap.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                untaggedIncomplete.append(snap)
            }
        }

        let taskByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        var pulledCompletedIDs: [UUID] = []
        var importedTasks: [FlowTask] = []
        var pushedCount = 0
        var updatedReminderIDs: [UUID: String] = [:]

        // 1. Pull completion state from Reminders -> FluxPace
        for (taskID, snap) in snapshotByTaskID {
            if let task = taskByID[taskID],
               task.status != .completed && task.status != .archived,
               snap.isCompleted {
                pulledCompletedIDs.append(taskID)
            }
        }

        // 2. Import new reminders created directly in Apple Reminders
        for snap in untaggedIncomplete {
            let newID = UUID()
            let priority = mapReminderPriority(snap.priority)
            let newTask = FlowTask(
                id: newID,
                title: snap.title,
                notes: snap.notes,
                category: .admin,
                priority: priority,
                energyLevel: .medium,
                rawEstimatedMinutes: 30,
                status: .inbox,
                deadline: snap.dueDate,
                reminderID: snap.identifier
            )
            importedTasks.append(newTask)
            updatedReminderIDs[newID] = snap.identifier

            if let ekReminder = store.calendarItem(withIdentifier: snap.identifier) as? EKReminder {
                ekReminder.notes = appendTag(taskID: newID, to: ekReminder.notes)
                try? store.save(ekReminder, commit: false)
            }
        }

        // 3. Push active FluxPace tasks & completed statuses -> Reminders
        let pulledCompletedSet = Set(pulledCompletedIDs)
        for task in tasks where task.status != .archived {
            let existingSnap = task.reminderID.flatMap { snapshotByReminderID[$0] } ?? snapshotByTaskID[task.id]

            if task.status == .completed || pulledCompletedSet.contains(task.id) {
                if let snap = existingSnap, !snap.isCompleted,
                   let ekReminder = store.calendarItem(withIdentifier: snap.identifier) as? EKReminder {
                    ekReminder.isCompleted = true
                    ekReminder.completionDate = task.completedAt ?? Date()
                    try? store.save(ekReminder, commit: false)
                    pushedCount += 1
                }
                continue
            }

            if let snap = existingSnap,
               let ekReminder = store.calendarItem(withIdentifier: snap.identifier) as? EKReminder {
                apply(task: task, to: ekReminder)
                try? store.save(ekReminder, commit: false)
                updatedReminderIDs[task.id] = ekReminder.calendarItemIdentifier
                pushedCount += 1
            } else {
                let ekReminder = EKReminder(eventStore: store)
                ekReminder.calendar = targetCalendar
                apply(task: task, to: ekReminder)
                try? store.save(ekReminder, commit: false)
                updatedReminderIDs[task.id] = ekReminder.calendarItemIdentifier
                pushedCount += 1
            }
        }

        try store.commit()

        return RemindersSyncResult(
            pulledCompletedTaskIDs: pulledCompletedIDs,
            importedTasks: importedTasks,
            pushedCount: pushedCount,
            updatedReminderIDs: updatedReminderIDs
        )
    }

    private func fetchReminders(in calendar: EKCalendar) async -> [ReminderSnapshot] {
        let predicate = store.predicateForReminders(in: [calendar])
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let cal = Calendar.current
                let items: [ReminderSnapshot] = (reminders ?? []).map { rem in
                    let due = rem.dueDateComponents.flatMap { cal.date(from: $0) }
                    return ReminderSnapshot(
                        identifier: rem.calendarItemIdentifier,
                        title: rem.title ?? "",
                        notes: rem.notes ?? "",
                        isCompleted: rem.isCompleted,
                        dueDate: due,
                        priority: rem.priority
                    )
                }
                continuation.resume(returning: items)
            }
        }
    }

    private func ensureReminderCalendar(named title: String) throws -> EKCalendar {
        let targetTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "FluxPace" : title
        if let existing = store.calendars(for: .reminder).first(where: {
            $0.title == targetTitle && $0.allowsContentModifications
        }) {
            return existing
        }

        let newCal = EKCalendar(for: .reminder, eventStore: store)
        newCal.title = targetTitle

        let writableSources = store.sources.filter { source in
            source.sourceType == .calDAV || source.sourceType == .local || source.sourceType == .exchange
        }
        guard let chosenSource = writableSources.first(where: { $0.sourceType == .calDAV })
            ?? writableSources.first(where: { $0.sourceType == .local })
            ?? store.defaultCalendarForNewEvents?.source
            ?? store.sources.first else {
            throw RemindersServiceError.noWritableSource
        }

        newCal.source = chosenSource
        try store.saveCalendar(newCal, commit: true)
        return newCal
    }

    private func apply(task: FlowTask, to reminder: EKReminder) {
        reminder.title = task.title
        reminder.priority = mapTaskPriority(task.priority)
        if let due = task.deadline ?? task.scheduledStart {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        } else {
            reminder.dueDateComponents = nil
        }
        reminder.notes = buildNotes(for: task)
    }

    private func buildNotes(for task: FlowTask) -> String {
        var lines: [String] = ["\(Self.tagPrefix)\(task.id.uuidString)]"]
        if !task.notes.isEmpty {
            lines.append(task.notes)
        }
        return lines.joined(separator: "\n")
    }

    private func appendTag(taskID: UUID, to notes: String?) -> String {
        let tag = "\(Self.tagPrefix)\(taskID.uuidString)]"
        let trimmed = (notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? tag : "\(tag)\n\(trimmed)"
    }

    private func parseTaskID(from notes: String) -> UUID? {
        guard let startRange = notes.range(of: Self.tagPrefix) else { return nil }
        let afterPrefix = notes[startRange.upperBound...]
        guard let endBracket = afterPrefix.firstIndex(of: "]") else { return nil }
        return UUID(uuidString: String(afterPrefix[..<endBracket]))
    }

    private func mapTaskPriority(_ priority: TaskPriority) -> Int {
        switch priority {
        case .urgent: return 1
        case .high: return 3
        case .normal: return 5
        case .low: return 9
        }
    }

    private func mapReminderPriority(_ value: Int) -> TaskPriority {
        switch value {
        case 1...2: return .urgent
        case 3...4: return .high
        case 6...9: return .low
        default: return .normal
        }
    }
}

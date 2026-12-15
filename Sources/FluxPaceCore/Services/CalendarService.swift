import EventKit
import Foundation

public enum CalendarAuthorizationState: String, Sendable {
    case notDetermined
    case fullAccess
    case writeOnly
    case denied
    case restricted

    public var displayName: String {
        switch self {
        case .notDetermined: return "未授权"
        case .fullAccess: return "已授权完整读写"
        case .writeOnly: return "仅写入权限"
        case .denied: return "已拒绝访问"
        case .restricted: return "系统受限"
        }
    }

    public var canReadAndWrite: Bool {
        self == .fullAccess
    }
}

@MainActor
public protocol CalendarServiceProtocol: AnyObject {
    var authorizationState: CalendarAuthorizationState { get }
    func requestAccess() async -> Bool
    func listCalendars() -> [CalendarSummary]
    func fetchBusyBlocks(from start: Date, to end: Date, ignoredCalendarIDs: Set<String>) -> [CalendarBusyBlock]
    func syncScheduledTasks(_ tasks: [FlowTask], calendarName: String) throws -> [UUID: String]
    func syncTimetable(_ courses: [CourseSlot], horizonDays: Int, calendarName: String) throws -> Int
    func clearAllFluxPaceEvents(calendarName: String) throws -> Int
    func removeEvent(identifier: String)
}

public enum CalendarServiceError: LocalizedError, Sendable {
    case permissionDenied
    case noWritableSource

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未获得系统日历读写权限，请在“系统设置 > 隐私与安全性 > 日历”中允许 FluxPace。"
        case .noWritableSource:
            return "未找到可写入的日历账户（iCloud 或本地日历）。"
        }
    }
}

@MainActor
public final class EventKitCalendarService: CalendarServiceProtocol {
    private var store = EKEventStore()
    private var hasConfirmedSessionAccess = false
    private static let managedTagPrefix = "[FluxPace:"
    private static let timetableTagPrefix = "[FluxPaceCourse:"
    private static let legacyTagPrefix = "[FlowBlock:"

    public init() {}

    public var authorizationState: CalendarAuthorizationState {
        let status = EKEventStore.authorizationStatus(for: .event)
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
            let granted = try await store.requestFullAccessToEvents()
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

    public func listCalendars() -> [CalendarSummary] {
        guard authorizationState.canReadAndWrite else { return [] }
        store.refreshSourcesIfNecessary()
        return fetchEventCalendars().map { cal in
            CalendarSummary(
                id: cal.calendarIdentifier,
                title: cal.title,
                sourceTitle: cal.source?.title ?? "本地",
                isWritable: cal.allowsContentModifications
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func fetchBusyBlocks(from start: Date, to end: Date, ignoredCalendarIDs: Set<String>) -> [CalendarBusyBlock] {
        guard authorizationState.canReadAndWrite else { return [] }

        store.refreshSourcesIfNecessary()
        let calendars = fetchEventCalendars().filter { !ignoredCalendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let events = store.events(matching: predicate)

        return events.map { event in
            let notes = event.notes ?? ""
            let isManaged = notes.contains(Self.managedTagPrefix)
                || notes.contains(Self.timetableTagPrefix)
                || notes.contains(Self.legacyTagPrefix)
            return CalendarBusyBlock(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title ?? "日程",
                start: event.startDate,
                end: event.endDate,
                calendarTitle: event.calendar?.title ?? "日历",
                isAllDay: event.isAllDay,
                isFluxPaceManaged: isManaged
            )
        }
    }

    public func syncScheduledTasks(_ tasks: [FlowTask], calendarName: String) throws -> [UUID: String] {
        guard authorizationState.canReadAndWrite else {
            throw CalendarServiceError.permissionDenied
        }

        let targetCalendar = try ensureFluxPaceCalendar(named: calendarName)
        let activeScheduled = tasks.filter {
            ($0.status == .scheduled || $0.status == .inProgress) && $0.scheduledStart != nil && $0.scheduledEnd != nil
        }
        let activeIDs = Set(activeScheduled.map { $0.id })

        // Remove stale FlowBlock-managed events whose tasks are completed/unscheduled/deleted.
        let windowStart = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        let windowEnd = Calendar.current.date(byAdding: .day, value: 21, to: Date()) ?? Date()
        let predicate = store.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: [targetCalendar])
        let existingEvents = store.events(matching: predicate)

        var existingByTaskID: [UUID: EKEvent] = [:]
        for event in existingEvents {
            guard let taskID = parseTaskID(from: event.notes) else { continue }
            if !activeIDs.contains(taskID) {
                try? store.remove(event, span: .thisEvent, commit: false)
            } else {
                existingByTaskID[taskID] = event
            }
        }

        var updatedMap: [UUID: String] = [:]
        for task in activeScheduled {
            guard let start = task.scheduledStart, let end = task.scheduledEnd, end > start else { continue }

            let event: EKEvent
            if let existing = existingByTaskID[task.id] {
                event = existing
            } else if let eventID = task.calendarEventID, let byID = store.event(withIdentifier: eventID) {
                event = byID
            } else {
                event = EKEvent(eventStore: store)
                event.calendar = targetCalendar
            }

            event.title = "[\(task.category.displayName)] \(task.title)"
            event.startDate = start
            event.endDate = end
            event.notes = buildEventNotes(for: task)

            try store.save(event, span: .thisEvent, commit: false)
            if let id = event.eventIdentifier {
                updatedMap[task.id] = id
            }
        }

        try store.commit()

        // Re-resolve identifiers after commit in case newly created events got permanent IDs.
        let postPredicate = store.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: [targetCalendar])
        for event in store.events(matching: postPredicate) {
            if let taskID = parseTaskID(from: event.notes), let identifier = event.eventIdentifier {
                updatedMap[taskID] = identifier
            }
        }

        return updatedMap
    }

    public func syncTimetable(_ courses: [CourseSlot], horizonDays: Int, calendarName: String) throws -> Int {
        guard authorizationState.canReadAndWrite else {
            throw CalendarServiceError.permissionDenied
        }

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let spanDays = max(14, horizonDays)
        let cleanupStart = cal.date(byAdding: .day, value: -2, to: todayStart) ?? todayStart
        let cleanupEnd = cal.date(byAdding: .day, value: spanDays + 2, to: todayStart) ?? todayStart

        // Clear previously synced timetable blocks across writable calendars (even if calendar name changed).
        let writableCalendars = fetchEventCalendars().filter(\.allowsContentModifications)
        var removedAny = false
        if !writableCalendars.isEmpty {
            let cleanupPredicate = store.predicateForEvents(withStart: cleanupStart, end: cleanupEnd, calendars: writableCalendars)
            for event in store.events(matching: cleanupPredicate) {
                if (event.notes ?? "").contains(Self.timetableTagPrefix) {
                    if (try? store.remove(event, span: .thisEvent, commit: false)) != nil {
                        removedAny = true
                    }
                }
            }
        }

        guard !courses.isEmpty else {
            if removedAny {
                try store.commit()
            }
            return 0
        }

        let targetCalendar = try ensureFluxPaceCalendar(named: calendarName)
        var createdCount = 0

        for dayOffset in 0..<spanDays {
            guard let dayDate = cal.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
            let isoWeekday = CourseSlot.isoWeekday(for: dayDate, calendar: cal)
            let weekOfYear = cal.component(.weekOfYear, from: dayDate)

            let dayCourses = courses.filter { course in
                guard course.weekday == isoWeekday else { return false }
                switch course.weekParity {
                case .all: return true
                case .odd: return weekOfYear % 2 == 1
                case .even: return weekOfYear % 2 == 0
                }
            }

            for course in dayCourses {
                guard let start = cal.date(bySettingHour: course.startHour, minute: course.startMinute, second: 0, of: dayDate),
                      let end = cal.date(bySettingHour: course.endHour, minute: course.endMinute, second: 0, of: dayDate),
                      end > start else {
                    continue
                }

                let event = EKEvent(eventStore: store)
                event.calendar = targetCalendar
                event.title = course.isStudyPeriod ? "[自习] \(course.name)" : "[课表] \(course.name)"
                event.startDate = start
                event.endDate = end
                event.location = course.location.isEmpty ? nil : course.location
                event.notes = buildTimetableEventNotes(for: course)

                try store.save(event, span: .thisEvent, commit: false)
                createdCount += 1
            }
        }

        if removedAny || createdCount > 0 {
            try store.commit()
        }
        return createdCount
    }

    public func clearAllFluxPaceEvents(calendarName: String) throws -> Int {
        guard authorizationState.canReadAndWrite else {
            throw CalendarServiceError.permissionDenied
        }

        let cal = Calendar.current
        let now = Date()
        let windowStart = cal.date(byAdding: .day, value: -365, to: now) ?? now
        let windowEnd = cal.date(byAdding: .day, value: 365, to: now) ?? now

        let writableCalendars = fetchEventCalendars().filter(\.allowsContentModifications)
        guard !writableCalendars.isEmpty else { return 0 }

        let predicate = store.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: writableCalendars)
        var removedCount = 0

        for event in store.events(matching: predicate) {
            let notes = event.notes ?? ""
            let isManaged = notes.contains(Self.managedTagPrefix)
                || notes.contains(Self.timetableTagPrefix)
                || notes.contains(Self.legacyTagPrefix)
            if isManaged {
                if (try? store.remove(event, span: .thisEvent, commit: false)) != nil {
                    removedCount += 1
                }
            }
        }

        if removedCount > 0 {
            try store.commit()
        }
        return removedCount
    }

    public func removeEvent(identifier: String) {
        guard authorizationState.canReadAndWrite else { return }
        guard let event = store.event(withIdentifier: identifier) else { return }
        try? store.remove(event, span: .thisEvent, commit: true)
    }

    // MARK: - Private Helpers

    private func fetchEventCalendars() -> [EKCalendar] {
        let initial = store.calendars(for: .event)
        if initial.isEmpty && authorizationState.canReadAndWrite {
            store.reset()
            store = EKEventStore()
            store.refreshSourcesIfNecessary()
            return store.calendars(for: .event)
        }
        return initial
    }

    private func ensureFluxPaceCalendar(named name: String) throws -> EKCalendar {
        if let existing = fetchEventCalendars().first(where: { $0.title == name && $0.allowsContentModifications }) {
            return existing
        }

        let newCal = EKCalendar(for: .event, eventStore: store)
        newCal.title = name

        let writableSources = store.sources.filter { source in
            source.sourceType == .calDAV || source.sourceType == .local || source.sourceType == .exchange
        }
        guard let chosenSource = writableSources.first(where: { $0.sourceType == .calDAV })
            ?? writableSources.first(where: { $0.sourceType == .local })
            ?? store.defaultCalendarForNewEvents?.source
            ?? store.sources.first else {
            throw CalendarServiceError.noWritableSource
        }

        newCal.source = chosenSource
        try store.saveCalendar(newCal, commit: true)
        return newCal
    }

    private func buildTimetableEventNotes(for course: CourseSlot) -> String {
        var lines: [String] = []
        lines.append("\(Self.timetableTagPrefix)\(course.id.uuidString)]")
        lines.append(course.isStudyPeriod ? "自习/晚自习时段（FluxPace 可排作业）" : "学校周课表课程")
        if !course.teacher.isEmpty {
            lines.append("教师: \(course.teacher)")
        }
        if !course.location.isEmpty {
            lines.append("地点: \(course.location)")
        }
        return lines.joined(separator: "\n")
    }

    private func buildEventNotes(for task: FlowTask) -> String {
        var lines: [String] = []
        lines.append("\(Self.managedTagPrefix)\(task.id.uuidString)]")
        lines.append("预估: \(task.rawEstimatedMinutes)m · 校准: \(task.calibratedMinutes)m")
        if !task.microSteps.isEmpty {
            lines.append("步骤:")
            for step in task.microSteps {
                lines.append("- [\(step.isDone ? "x" : " ")] \(step.title)")
            }
        }
        if !task.notes.isEmpty {
            lines.append("\n\(task.notes)")
        }
        return lines.joined(separator: "\n")
    }

    private func parseTaskID(from notes: String?) -> UUID? {
        guard let notes else { return nil }
        for prefix in [Self.managedTagPrefix, Self.legacyTagPrefix] {
            if let startRange = notes.range(of: prefix) {
                let afterPrefix = notes[startRange.upperBound...]
                if let endBracket = afterPrefix.firstIndex(of: "]") {
                    if let uuid = UUID(uuidString: String(afterPrefix[..<endBracket])) {
                        return uuid
                    }
                }
            }
        }
        return nil
    }
}

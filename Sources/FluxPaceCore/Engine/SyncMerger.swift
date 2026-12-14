import Foundation

/// Pure, deterministic LWW + union conflict merger for cross-edition / cross-device workspace sync.
public enum SyncMerger {

    public static func mergeTasks(local: [FlowTask], remote: [FlowTask]) -> [FlowTask] {
        var map: [UUID: FlowTask] = [:]
        for t in remote {
            map[t.id] = t
        }
        for t in local {
            if let existing = map[t.id] {
                map[t.id] = pickPreferredTask(local: t, remote: existing)
            } else {
                map[t.id] = t
            }
        }
        return map.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func pickPreferredTask(local: FlowTask, remote: FlowTask) -> FlowTask {
        if local.updatedAt != remote.updatedAt {
            var winner = local.updatedAt > remote.updatedAt ? local : remote
            let loser = local.updatedAt > remote.updatedAt ? remote : local
            // Never lose a completed state or reminder/calendar linkage if the newer record lacks it.
            if loser.status == .completed && winner.status != .completed && (loser.completedAt ?? .distantPast) >= winner.updatedAt {
                winner = loser
            }
            if winner.reminderID == nil { winner.reminderID = loser.reminderID }
            if winner.calendarEventID == nil { winner.calendarEventID = loser.calendarEventID }
            return winner
        }
        if (local.status == .completed) != (remote.status == .completed) {
            return local.status == .completed ? local : remote
        }
        if local.actualFocusedSeconds != remote.actualFocusedSeconds {
            return local.actualFocusedSeconds > remote.actualFocusedSeconds ? local : remote
        }
        return local
    }

    public static func mergeNotes(local: [MemoNote], remote: [MemoNote]) -> [MemoNote] {
        var map: [UUID: MemoNote] = [:]
        for n in remote {
            map[n.id] = n
        }
        for n in local {
            if let existing = map[n.id] {
                map[n.id] = n.updatedAt >= existing.updatedAt ? n : existing
            } else {
                map[n.id] = n
            }
        }
        return map.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func mergeCompletions(local: [CompletionRecord], remote: [CompletionRecord]) -> [CompletionRecord] {
        var map: [UUID: CompletionRecord] = [:]
        for r in remote {
            map[r.id] = r
        }
        for r in local {
            map[r.id] = r
        }
        return map.values.sorted { lhs, rhs in
            if lhs.completedAt != rhs.completedAt {
                return lhs.completedAt < rhs.completedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func mergeManageBacItems(local: [ManageBacItem], remote: [ManageBacItem]) -> [ManageBacItem] {
        var map: [String: ManageBacItem] = [:]
        for item in remote {
            map[item.externalUID] = item
        }
        for item in local {
            if let existing = map[item.externalUID] {
                var winner = item.lastSyncedAt >= existing.lastSyncedAt ? item : existing
                winner.isPlanned = item.isPlanned || existing.isPlanned
                winner.plannedGroupID = winner.plannedGroupID ?? existing.plannedGroupID ?? item.plannedGroupID
                map[item.externalUID] = winner
            } else {
                map[item.externalUID] = item
            }
        }
        return map.values.sorted { lhs, rhs in
            if lhs.dueDate != rhs.dueDate {
                return lhs.dueDate < rhs.dueDate
            }
            return lhs.externalUID < rhs.externalUID
        }
    }

    public static func mergeTimetable(local: [CourseSlot], remote: [CourseSlot]) -> [CourseSlot] {
        var map: [UUID: CourseSlot] = [:]
        for slot in remote {
            map[slot.id] = slot
        }
        for slot in local {
            if let existing = map[slot.id] {
                map[slot.id] = slot.updatedAt >= existing.updatedAt ? slot : existing
            } else {
                map[slot.id] = slot
            }
        }
        return map.values.sorted { lhs, rhs in
            if lhs.weekday != rhs.weekday { return lhs.weekday < rhs.weekday }
            if lhs.startMinutesFromMidnight != rhs.startMinutesFromMidnight {
                return lhs.startMinutesFromMidnight < rhs.startMinutesFromMidnight
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func mergePreferences(local: AppPreferences, remote: AppPreferences) -> AppPreferences {
        if remote.updatedAt > local.updatedAt {
            return remote
        }
        return local
    }

    public static func mergeWorkspace(local: PersistedWorkspace, remote: PersistedWorkspace) -> PersistedWorkspace {
        PersistedWorkspace(
            tasks: mergeTasks(local: local.tasks, remote: remote.tasks),
            notes: mergeNotes(local: local.notes, remote: remote.notes),
            completions: mergeCompletions(local: local.completions, remote: remote.completions),
            preferences: mergePreferences(local: local.preferences, remote: remote.preferences),
            manageBacItems: mergeManageBacItems(local: local.manageBacItems, remote: remote.manageBacItems),
            timetable: mergeTimetable(local: local.timetable, remote: remote.timetable)
        )
    }
}

import Foundation

public struct SampleDataCleanupResult: Sendable, Hashable {
    public let remainingTasks: [FlowTask]
    public let remainingNotes: [MemoNote]
    public let remainingCompletions: [CompletionRecord]
    public let remainingManageBacItems: [ManageBacItem]
    public let remainingTimetable: [CourseSlot]
    public let removedTaskIDs: Set<UUID>
    public let removedTasks: Int
    public let removedNotes: Int
    public let removedCompletions: Int
    public let removedManageBacItems: Int
    public let removedTimetableSlots: Int

    public var totalRemoved: Int {
        removedTasks + removedNotes + removedCompletions + removedManageBacItems + removedTimetableSlots
    }
}

/// Identifies and cleanly removes demo/sample records (both newly tagged and legacy v1.5.0 fixtures)
/// without disturbing any user-created tasks, notes, completions, deadlines, or timetable entries.
public enum SampleDataCatalog {
    public static let legacySampleTaskTitles: Set<String> = [
        "完成 FluxPace 核心界面走查",
        "输出 v1.0 上线说明文档",
        "回复微信工作群消息 & 清理收件箱"
    ]

    public static let legacySampleNoteTitles: Set<String> = [
        "任务拆解灵感：先用子步骤启动"
    ]

    public static let legacySampleCompletionTitles: Set<String> = [
        "优化菜单栏状态同步",
        "实现 EventKit 日历读写",
        "撰写本周项目周报",
        "同步客户端发布节奏",
        "重构自适应算法测试",
        "整理报销发票与快递"
    ]

    public static let legacySampleTimetablePairs: Set<String> = [
        "IB Math AA HL|A302",
        "IB Physics HL|Lab 2",
        "自习课 Study Hall|图书馆",
        "IB English A|B204",
        "IB Chemistry / Economics|A405",
        "体育 / 社团活动|体育馆",
        "晚自习|教室"
    ]

    public static func isSampleManageBacItem(_ item: ManageBacItem) -> Bool {
        item.source == .sample || item.externalUID.hasPrefix("sample-")
    }

    public static func isSampleTask(_ task: FlowTask, sampleManageBacGroupIDs: Set<UUID> = []) -> Bool {
        if task.isSampleData { return true }
        if legacySampleTaskTitles.contains(task.title) { return true }
        if let ext = task.externalSourceID, ext.hasPrefix("sample-") { return true }
        if let groupID = task.parentGroupID, sampleManageBacGroupIDs.contains(groupID) { return true }
        return false
    }

    public static func isSampleNote(_ note: MemoNote) -> Bool {
        note.isSampleData || legacySampleNoteTitles.contains(note.title)
    }

    public static func isSampleCompletion(_ record: CompletionRecord) -> Bool {
        record.isSampleData || legacySampleCompletionTitles.contains(record.title)
    }

    public static func isSampleTimetableSlot(_ slot: CourseSlot) -> Bool {
        if slot.isSampleData { return true }
        return legacySampleTimetablePairs.contains("\(slot.name)|\(slot.location)")
    }

    public static func hasAnySampleData(
        tasks: [FlowTask],
        notes: [MemoNote],
        completions: [CompletionRecord],
        manageBacItems: [ManageBacItem],
        timetable: [CourseSlot]
    ) -> Bool {
        let sampleGroupIDs = Set(manageBacItems.filter(isSampleManageBacItem).compactMap(\.plannedGroupID))
        return manageBacItems.contains(where: isSampleManageBacItem)
            || tasks.contains(where: { isSampleTask($0, sampleManageBacGroupIDs: sampleGroupIDs) })
            || notes.contains(where: isSampleNote)
            || completions.contains(where: isSampleCompletion)
            || timetable.contains(where: isSampleTimetableSlot)
    }

    public static func removeSampleData(
        tasks: [FlowTask],
        notes: [MemoNote],
        completions: [CompletionRecord],
        manageBacItems: [ManageBacItem],
        timetable: [CourseSlot]
    ) -> SampleDataCleanupResult {
        let sampleGroupIDs = Set(manageBacItems.filter(isSampleManageBacItem).compactMap(\.plannedGroupID))

        var removedTaskIDs: Set<UUID> = []
        var keptTasks: [FlowTask] = []
        for task in tasks {
            if isSampleTask(task, sampleManageBacGroupIDs: sampleGroupIDs) {
                removedTaskIDs.insert(task.id)
            } else {
                keptTasks.append(task)
            }
        }

        // Prune removed sample task IDs from any remaining task's dependency list.
        if !removedTaskIDs.isEmpty {
            for idx in keptTasks.indices where !keptTasks[idx].dependsOnTaskIDs.isEmpty {
                keptTasks[idx].dependsOnTaskIDs.removeAll { removedTaskIDs.contains($0) }
            }
        }

        let keptNotes = notes.filter { !isSampleNote($0) }
        let keptCompletions = completions.filter { !isSampleCompletion($0) }
        let keptManageBac = manageBacItems.filter { !isSampleManageBacItem($0) }
        let keptTimetable = timetable.filter { !isSampleTimetableSlot($0) }

        return SampleDataCleanupResult(
            remainingTasks: keptTasks,
            remainingNotes: keptNotes,
            remainingCompletions: keptCompletions,
            remainingManageBacItems: keptManageBac,
            remainingTimetable: keptTimetable,
            removedTaskIDs: removedTaskIDs,
            removedTasks: tasks.count - keptTasks.count,
            removedNotes: notes.count - keptNotes.count,
            removedCompletions: completions.count - keptCompletions.count,
            removedManageBacItems: manageBacItems.count - keptManageBac.count,
            removedTimetableSlots: timetable.count - keptTimetable.count
        )
    }
}

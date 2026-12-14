import Foundation
import Testing
@testable import FluxPaceCore

@Suite("V1.4 Capabilities Tests")
struct V14FeaturesTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int, hour: Int, minute: Int) -> Date {
        let comps = DateComponents(
            calendar: fixedCalendar,
            timeZone: fixedCalendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        )
        return fixedCalendar.date(from: comps)!
    }

    @Test("evaluateEarlyFinish triggers when >= 10m remain and shifts anchor by rest buffer while preserving multi-day spread")
    func earlyFinishEvaluationAndPullForward() {
        let now = makeDate(day: 13, hour: 19, minute: 30)
        let active = FlowTask(
            title: "数学作业",
            rawEstimatedMinutes: 60,
            calibratedMinutes: 60,
            status: .inProgress,
            scheduledStart: makeDate(day: 13, hour: 19, minute: 0),
            scheduledEnd: makeDate(day: 13, hour: 20, minute: 0)
        )
        let groupID = UUID()
        let nextTask = FlowTask(
            title: "Physics Essay 第 1 阶段",
            rawEstimatedMinutes: 30,
            calibratedMinutes: 30,
            status: .scheduled,
            scheduledStart: makeDate(day: 13, hour: 20, minute: 10),
            scheduledEnd: makeDate(day: 13, hour: 20, minute: 40),
            parentGroupID: groupID,
            sessionIndex: 1,
            totalSessions: 2,
            mustSpreadAcrossDistinctDays: true
        )
        let stage2 = FlowTask(
            title: "Physics Essay 第 2 阶段",
            rawEstimatedMinutes: 30,
            calibratedMinutes: 30,
            status: .scheduled,
            scheduledStart: makeDate(day: 14, hour: 19, minute: 0),
            scheduledEnd: makeDate(day: 14, hour: 19, minute: 30),
            parentGroupID: groupID,
            sessionIndex: 2,
            totalSessions: 2,
            mustSpreadAcrossDistinctDays: true
        )

        let eval = SchedulingEngine.evaluateEarlyFinish(
            completedTask: active,
            now: now,
            remainingTasks: [nextTask, stage2],
            restBufferMinutes: 10
        )
        #expect(eval != nil)
        #expect(eval?.savedMinutes == 30)
        #expect(eval?.suggestedAnchor == makeDate(day: 13, hour: 19, minute: 40))
        #expect(eval?.nextTaskTitle == "Physics Essay 第 1 阶段")

        // When < 10m saved, no prompt is generated.
        let nearlyDone = makeDate(day: 13, hour: 19, minute: 53)
        let tooSmall = SchedulingEngine.evaluateEarlyFinish(
            completedTask: active,
            now: nearlyDone,
            remainingTasks: [nextTask],
            restBufferMinutes: 5
        )
        #expect(tooSmall == nil)

        // Pull-forward reschedule from suggestedAnchor keeps Stage 1 and Stage 2 on distinct days.
        let prefs = AppPreferences(
            useCustomStudyWindows: true,
            studyWindows: [
                StudyWindow(label: "晚自习", weekdays: [1, 2, 3, 4, 5, 6, 7], startHour: 19, startMinute: 0, endHour: 22, endMinute: 0)
            ]
        )
        let pulled = SchedulingEngine.schedule(
            tasks: [nextTask, stage2],
            busyBlocks: [],
            timetable: [],
            calibration: .empty,
            preferences: prefs,
            now: eval!.suggestedAnchor,
            calendar: fixedCalendar
        )
        #expect(pulled.assignments.count == 2)
        let a1 = pulled.assignments.first { $0.taskID == nextTask.id }!
        let a2 = pulled.assignments.first { $0.taskID == stage2.id }!
        #expect(a1.start < nextTask.scheduledStart!)
        #expect(!fixedCalendar.isDate(a1.start, inSameDayAs: a2.start))
    }

    @Test("SyncMerger merges tasks, ManageBac planned flags, notes, timetable, and preferences deterministically")
    func syncMergerConflictResolution() {
        let t1ID = UUID()
        let older = makeDate(day: 13, hour: 10, minute: 0)
        let newer = makeDate(day: 13, hour: 11, minute: 0)

        let localTask = FlowTask(id: t1ID, title: "旧标题", status: .scheduled, createdAt: older, updatedAt: older, reminderID: "rem-1")
        let remoteTask = FlowTask(id: t1ID, title: "新标题", status: .completed, createdAt: older, completedAt: newer, updatedAt: newer)
        let localOnly = FlowTask(title: "本地新建", createdAt: newer, updatedAt: newer)

        let mergedTasks = SyncMerger.mergeTasks(local: [localTask, localOnly], remote: [remoteTask])
        #expect(mergedTasks.count == 2)
        let mergedT1 = mergedTasks.first { $0.id == t1ID }!
        #expect(mergedT1.title == "新标题")
        #expect(mergedT1.status == .completed)
        #expect(mergedT1.reminderID == "rem-1")

        let groupID = UUID()
        let mbLocal = ManageBacItem(externalUID: "mb-1", title: "Lab", dueDate: newer, workType: .majorDeliverable, isPlanned: true, plannedGroupID: groupID, lastSyncedAt: older)
        let mbRemote = ManageBacItem(externalUID: "mb-1", title: "Lab Updated", dueDate: newer, workType: .majorDeliverable, isPlanned: false, lastSyncedAt: newer)
        let mergedMB = SyncMerger.mergeManageBacItems(local: [mbLocal], remote: [mbRemote])
        #expect(mergedMB.count == 1)
        #expect(mergedMB.first?.title == "Lab Updated")
        #expect(mergedMB.first?.isPlanned == true)
        #expect(mergedMB.first?.plannedGroupID == groupID)

        let prefLocal = AppPreferences(bufferMinutes: 10, updatedAt: older)
        let prefRemote = AppPreferences(bufferMinutes: 15, updatedAt: newer, autoPullForwardOnEarlyFinish: true)
        let mergedPrefs = SyncMerger.mergePreferences(local: prefLocal, remote: prefRemote)
        #expect(mergedPrefs.bufferMinutes == 15)
        #expect(mergedPrefs.autoPullForwardOnEarlyFinish == true)
    }

    @Test("PersistenceStore coordinated read/write and loadMergedWorkspace work safely")
    func persistenceCoordinatedMerge() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FluxPaceSyncMergeTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = PersistenceStore(baseDirectory: tempDir)
        let diskTask = FlowTask(title: "磁盘任务")
        store.saveTasks([diskTask])

        let memoryTask = FlowTask(title: "内存新任务")
        let merged = store.loadMergedWorkspace(with: PersistedWorkspace(tasks: [memoryTask]))
        #expect(merged.tasks.count == 2)
        #expect(merged.tasks.contains { $0.id == diskTask.id })
        #expect(merged.tasks.contains { $0.id == memoryTask.id })
    }

    @Test("MarkdownTaskSyncService exports tasks and scans checked Obsidian checkboxes")
    func markdownTaskSyncRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FluxPaceMarkdownTasks-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let taskA = FlowTask(title: "完成 IB TOK Essay 大纲", category: .writing, rawEstimatedMinutes: 40)
        let taskB = FlowTask(title: "背诵物理公式", category: .learning, rawEstimatedMinutes: 20)

        let fileURL = try MarkdownTaskSyncService.exportTasks([taskA, taskB], toDirectory: tempDir.path)
        let exported = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(exported.contains("- [ ] **完成 IB TOK Essay 大纲**"))
        #expect(exported.contains("<!-- fluxpace:\(taskA.id.uuidString) -->"))

        // Simulate user checking off taskA in Obsidian (lowercase or uppercase X)
        let edited = exported.replacingOccurrences(
            of: "- [ ] **完成 IB TOK Essay 大纲**",
            with: "- [x] **完成 IB TOK Essay 大纲**"
        )
        try edited.write(to: fileURL, atomically: true, encoding: .utf8)

        let checkedIDs = MarkdownTaskSyncService.scanCompletedTaskIDs(inDirectory: tempDir.path)
        #expect(checkedIDs.contains(taskA.id))
        #expect(!checkedIDs.contains(taskB.id))
    }

    @Test("DailyBriefingGenerator aggregates courses, 72h DDLs, tasks, and yesterday calibration")
    func dailyBriefingGeneration() {
        let now = makeDate(day: 13, hour: 8, minute: 30) // Sunday = ISO 7
        let isoWeekday = CourseSlot.isoWeekday(for: now, calendar: fixedCalendar)

        let regularCourse = CourseSlot(name: "IB Math HL", weekday: isoWeekday, startHour: 9, startMinute: 0, endHour: 9, endMinute: 45, isStudyPeriod: false)
        let studyCourse = CourseSlot(name: "晚自习", weekday: isoWeekday, startHour: 19, startMinute: 0, endHour: 21, endMinute: 30, isStudyPeriod: true)

        let urgentDDL = ManageBacItem(externalUID: "ddl-1", title: "Chemistry IA Draft", subject: "Chemistry", dueDate: makeDate(day: 14, hour: 23, minute: 59), workType: .majorDeliverable)
        let filteredScore = ManageBacItem(externalUID: "score-1", title: "Class Performance", subject: "English", dueDate: makeDate(day: 14, hour: 23, minute: 59), workType: .nonTaskScore)

        let scheduledTask = FlowTask(
            title: "写 Chemistry IA 数据分析",
            calibratedMinutes: 45,
            status: .scheduled,
            scheduledStart: makeDate(day: 13, hour: 19, minute: 0),
            scheduledEnd: makeDate(day: 13, hour: 19, minute: 45)
        )
        let yesterdayRecord = CompletionRecord(
            taskID: UUID(),
            title: "物理刷题",
            category: .learning,
            energyLevel: .deep,
            timeBucket: .evening,
            rawEstimatedMinutes: 40,
            calibratedEstimatedMinutes: 40,
            actualMinutes: 30,
            completedAt: makeDate(day: 12, hour: 20, minute: 0)
        )

        let briefing = DailyBriefingGenerator.generate(
            now: now,
            tasks: [scheduledTask],
            timetable: [regularCourse, studyCourse],
            manageBacItems: [urgentDDL, filteredScore],
            completions: [yesterdayRecord],
            calibration: AdaptiveEstimator.analyze(records: [yesterdayRecord]),
            calendar: fixedCalendar
        )

        #expect(briefing.todayRegularCourses.count == 1)
        #expect(briefing.todayStudyPeriods.count == 1)
        #expect(briefing.urgentDDLs72h.count == 1)
        #expect(briefing.urgentDDLs72h.first?.title == "Chemistry IA Draft")
        #expect(briefing.todayScheduledTasks.count == 1)
        #expect(briefing.totalPlannedMinutes == 45)
        #expect(briefing.yesterdayCompletedCount == 1)
        #expect(briefing.markdownText.contains("提前 10m"))
    }

    @Test("Legacy JSON decodes cleanly into updated FlowTask, MemoNote, CourseSlot, and AppPreferences")
    func legacyJSONCompatibility() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let legacyNoteJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "旧版笔记",
          "content": "测试内容",
          "category": "idea",
          "tags": ["测试"],
          "createdAt": "2026-12-01T10:00:00Z"
        }
        """
        let note = try decoder.decode(MemoNote.self, from: Data(legacyNoteJSON.utf8))
        #expect(note.updatedAt == note.createdAt)

        let legacyCourseJSON = """
        {
          "name": "晚自习",
          "weekday": 3,
          "startHour": 19,
          "startMinute": 0,
          "endHour": 21,
          "endMinute": 30
        }
        """
        let course = try decoder.decode(CourseSlot.self, from: Data(legacyCourseJSON.utf8))
        #expect(course.isStudyPeriod == true)
        #expect(course.weekParity == .all)

        let legacyPrefs = try decoder.decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(legacyPrefs.autoPullForwardOnEarlyFinish == false)
        #expect(legacyPrefs.earlyFinishRestBufferMinutes == 5)
        #expect(legacyPrefs.remindersSyncEnabled == false)
        #expect(legacyPrefs.remindersListName == "FluxPace")
        #expect(legacyPrefs.ignoredReminderListIDs.isEmpty)
        #expect(legacyPrefs.markdownTaskSyncEnabled == false)

        let customPrefs = AppPreferences(ignoredReminderListIDs: ["list-ignored-1", "list-ignored-2"])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encodedPrefs = try encoder.encode(customPrefs)
        let decodedPrefs = try decoder.decode(AppPreferences.self, from: encodedPrefs)
        #expect(decodedPrefs.ignoredReminderListIDs == ["list-ignored-1", "list-ignored-2"])
    }

    @Test("RemindersSyncPlanner imports across multiple lists, prevents read-only duplicates, strips tags, and pulls completions")
    func remindersSyncPlannerMultiListAndDedup() {
        let existingTaskID = UUID()
        let readOnlyTaskID = UUID()

        let existingTask = FlowTask(
            id: existingTaskID,
            title: "交实验报告",
            status: .scheduled,
            reminderID: "rem-existing"
        )
        let readOnlyLinkedTask = FlowTask(
            id: readOnlyTaskID,
            title: "只读列表待办",
            notes: "原备注",
            status: .inbox,
            reminderID: "rem-readonly-linked"
        )

        let due = makeDate(day: 15, hour: 18, minute: 0)
        let snapshots: [ReminderItemSnapshot] = [
            // Tagged task completed in Apple Reminders -> should pull completion
            ReminderItemSnapshot(
                identifier: "rem-existing",
                calendarIdentifier: "list-default",
                calendarTitle: "提醒事项",
                isCalendarWritable: true,
                title: "交实验报告",
                notes: "[FluxPace:\(existingTaskID.uuidString)]\n提交 PDF",
                isCompleted: true,
                dueDate: due,
                priority: 1
            ),
            // Already imported from a read-only list (cannot write [FluxPace:] tag back) -> must NOT duplicate, and stays incomplete
            ReminderItemSnapshot(
                identifier: "rem-readonly-linked",
                calendarIdentifier: "list-readonly",
                calendarTitle: "订阅清单",
                isCalendarWritable: false,
                title: "只读列表待办",
                notes: "原备注",
                isCompleted: false,
                dueDate: nil,
                priority: 5
            ),
            // Untagged incomplete reminder in another list with accidental stale tag formatting -> imports cleanly
            ReminderItemSnapshot(
                identifier: "rem-new-school",
                calendarIdentifier: "list-school",
                calendarTitle: "学校",
                isCalendarWritable: true,
                title: "  准备数学测验  ",
                notes: "重点看第三章",
                isCompleted: false,
                dueDate: due,
                priority: 3
            ),
            // Untagged completed reminder -> skipped
            ReminderItemSnapshot(
                identifier: "rem-done-old",
                calendarIdentifier: "list-default",
                calendarTitle: "提醒事项",
                isCalendarWritable: true,
                title: "已完成的历史事项",
                notes: "",
                isCompleted: true,
                dueDate: nil,
                priority: 0
            ),
            // Blank title -> skipped
            ReminderItemSnapshot(
                identifier: "rem-blank",
                calendarIdentifier: "list-default",
                calendarTitle: "提醒事项",
                isCalendarWritable: true,
                title: "   ",
                notes: "",
                isCompleted: false,
                dueDate: nil,
                priority: 0
            )
        ]

        let plan = RemindersSyncPlanner.planPull(
            tasks: [existingTask, readOnlyLinkedTask],
            snapshots: snapshots
        )

        #expect(plan.pulledCompletedTaskIDs == [existingTaskID])
        #expect(plan.importedTasks.count == 1)
        let imported = plan.importedTasks.first!
        #expect(imported.title == "准备数学测验")
        #expect(imported.notes == "重点看第三章")
        #expect(imported.priority == .high)
        #expect(imported.deadline == due)
        #expect(imported.reminderID == "rem-new-school")
        #expect(plan.matchedSnapshotByTaskID[readOnlyTaskID]?.identifier == "rem-readonly-linked")

        // Completing the read-only linked reminder pulls completion even without [FluxPace:] tag
        let completedReadOnly = ReminderItemSnapshot(
            identifier: "rem-readonly-linked",
            calendarIdentifier: "list-readonly",
            calendarTitle: "订阅清单",
            isCalendarWritable: false,
            title: "只读列表待办",
            notes: "原备注",
            isCompleted: true
        )
        let plan2 = RemindersSyncPlanner.planPull(
            tasks: [readOnlyLinkedTask],
            snapshots: [completedReadOnly]
        )
        #expect(plan2.pulledCompletedTaskIDs == [readOnlyTaskID])
        #expect(plan2.importedTasks.isEmpty)

        // List inclusion filtering
        let included = RemindersSyncPlanner.filterIncludedListIDs(
            allListIDs: ["list-default", "list-school", "list-readonly"],
            ignoredListIDs: ["list-readonly"]
        )
        #expect(included == ["list-default", "list-school"])

        // Tag stripping & non-duplicating appendTag / buildNotes
        let someID = UUID()
        let taggedOnce = RemindersSyncPlanner.appendTag(taskID: someID, to: "买牛奶")
        let taggedTwice = RemindersSyncPlanner.appendTag(taskID: someID, to: taggedOnce)
        #expect(taggedOnce == "[FluxPace:\(someID.uuidString)]\n买牛奶")
        #expect(taggedTwice == taggedOnce)
        #expect(RemindersSyncPlanner.stripTag(from: taggedTwice) == "买牛奶")

        let taskWithOldTag = FlowTask(id: someID, title: "写周记", notes: "[FluxPace:\(UUID().uuidString)]\n正文内容")
        #expect(RemindersSyncPlanner.buildNotes(for: taskWithOldTag) == "[FluxPace:\(someID.uuidString)]\n正文内容")
    }
}

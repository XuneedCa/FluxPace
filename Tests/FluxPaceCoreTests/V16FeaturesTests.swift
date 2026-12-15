import EventKit
import Foundation
import Testing
@testable import FluxPaceCore

private final class V16MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: @Sendable (URLRequest) throws -> (Int, Data)] = [:]
    private static let lock = NSLock()

    static func register(host: String, handler: @escaping @Sendable (URLRequest) throws -> (Int, Data)) {
        lock.lock()
        routes[host] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        routes.removeValue(forKey: host)
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.lock.lock()
        let handler = Self.routes[host]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }

        do {
            let (statusCode, data) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func readV16RequestBody(from request: URLRequest) -> Data {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else {
        return Data()
    }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 4096
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let read = stream.read(buffer, maxLength: bufferSize)
        if read > 0 {
            data.append(buffer, count: read)
        } else {
            break
        }
    }
    return data
}

@Suite("V1.6 Capabilities Tests")
struct V16FeaturesTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int = 15, hour: Int, minute: Int) -> Date {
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

    // MARK: - 1. SampleDataCatalog Cleanup

    @Test("SampleDataCatalog removes both tagged and legacy sample data while preserving user items")
    func sampleDataCleanupPreservesUserRecords() {
        let sampleTask = FlowTask(title: "完成 FluxPace 核心界面走查", isSampleData: false)
        let sampleGeneratedTask = FlowTask(title: "[IB Math] Sample", externalSourceID: "sample-math-exam")
        let userPrereqTask = FlowTask(
            title: "我的真实论文",
            dependsOnTaskIDs: [sampleTask.id],
            isSampleData: false
        )

        let sampleNote = MemoNote(title: "任务拆解灵感：先用子步骤启动", content: "demo")
        let userNote = MemoNote(title: "课堂笔记", content: "真实内容")

        let sampleCompletion = CompletionRecord(
            taskID: UUID(),
            title: "优化菜单栏状态同步",
            category: .coding,
            energyLevel: .deep,
            timeBucket: .morning,
            rawEstimatedMinutes: 30,
            calibratedEstimatedMinutes: 30,
            actualMinutes: 35
        )
        let userCompletion = CompletionRecord(
            taskID: userPrereqTask.id,
            title: "完成我的小测",
            category: .learning,
            energyLevel: .deep,
            timeBucket: .afternoon,
            rawEstimatedMinutes: 30,
            calibratedEstimatedMinutes: 30,
            actualMinutes: 32
        )

        let sampleMB = ManageBacItem(
            externalUID: "sample-phys-lab",
            title: "Lab Report",
            dueDate: Date(),
            workType: .majorDeliverable,
            source: .sample
        )
        let userMB = ManageBacItem(
            externalUID: "ics-real-123",
            title: "Real Assignment",
            dueDate: Date(),
            workType: .homework,
            source: .icsFeed
        )

        let sampleSlot = CourseSlot(name: "IB Math AA HL", weekday: 1, startHour: 8, startMinute: 0, endHour: 8, endMinute: 45, location: "A302")
        let userSlot = CourseSlot(name: "AP Chemistry", weekday: 1, startHour: 10, startMinute: 0, endHour: 11, endMinute: 0, location: "C101")

        #expect(SampleDataCatalog.hasAnySampleData(
            tasks: [sampleTask, userPrereqTask],
            notes: [userNote],
            completions: [userCompletion],
            manageBacItems: [userMB],
            timetable: [userSlot]
        ) == true)

        let result = SampleDataCatalog.removeSampleData(
            tasks: [sampleTask, sampleGeneratedTask, userPrereqTask],
            notes: [sampleNote, userNote],
            completions: [sampleCompletion, userCompletion],
            manageBacItems: [sampleMB, userMB],
            timetable: [sampleSlot, userSlot]
        )

        #expect(result.removedTasks == 2)
        #expect(result.removedNotes == 1)
        #expect(result.removedCompletions == 1)
        #expect(result.removedManageBacItems == 1)
        #expect(result.removedTimetableSlots == 1)
        #expect(result.totalRemoved == 6)

        #expect(result.remainingTasks.count == 1)
        #expect(result.remainingTasks.first?.id == userPrereqTask.id)
        #expect(result.remainingTasks.first?.dependsOnTaskIDs.isEmpty == true)
        #expect(result.remainingNotes.map(\.title) == ["课堂笔记"])
        #expect(result.remainingCompletions.map(\.title) == ["完成我的小测"])
        #expect(result.remainingManageBacItems.map(\.externalUID) == ["ics-real-123"])
        #expect(result.remainingTimetable.map(\.name) == ["AP Chemistry"])

        #expect(SampleDataCatalog.hasAnySampleData(
            tasks: result.remainingTasks,
            notes: result.remainingNotes,
            completions: result.remainingCompletions,
            manageBacItems: result.remainingManageBacItems,
            timetable: result.remainingTimetable
        ) == false)
    }

    // MARK: - 2. DeepSeek Fast-Path for Timetable & ManageBac

    @Test("AIService skips image_url upfront for DeepSeek on timetable & ManageBac extraction")
    func aiServiceDeepSeekTimetableAndManageBacFastPath() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [V16MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let aiService = AIService(session: session)
        let dummyPNG = Data([0x89, 0x50, 0x4E, 0x47])

        let dsHost = "api.deepseek.com"
        nonisolated(unsafe) var dsRequests = 0
        nonisolated(unsafe) var dsSawImage = false

        MockRouterURLProtocolHelper.clearAndRegister(
            protocolType: V16MockURLProtocol.self,
            host: dsHost
        ) { req in
            dsRequests += 1
            let body = String(data: readV16RequestBody(from: req), encoding: .utf8) ?? ""
            if body.contains("image_url") { dsSawImage = true }

            if body.contains("课表解析专家") {
                let timetableJSON = """
                {"choices":[{"message":{"content":"{\\"courses\\":[{\\"name\\":\\"晚自习\\",\\"weekday\\":1,\\"startTime\\":\\"19:00\\",\\"endTime\\":\\"21:00\\",\\"location\\":\\"教室\\",\\"teacher\\":\\"\\",\\"isStudyPeriod\\":true,\\"weekParity\\":\\"all\\"}]}"}}]}
                """
                return (200, Data(timetableJSON.utf8))
            } else {
                let mbJSON = """
                {"choices":[{"message":{"content":"{\\"items\\":[{\\"title\\":\\"IA Draft\\",\\"subject\\":\\"IB Physics HL\\",\\"dueDateISO\\":\\"2026-12-20\\",\\"workType\\":\\"majorDeliverable\\",\\"details\\":\\"1200 words\\",\\"url\\":null}]}"}}]}
                """
                return (200, Data(mbJSON.utf8))
            }
        }
        defer { V16MockURLProtocol.unregister(host: dsHost) }

        let dsPrefs = AppPreferences(
            aiProvider: .openAICompatible,
            aiBaseURL: "https://api.deepseek.com/v1",
            aiModel: "deepseek-chat"
        )

        let ttResult = await aiService.extractTimetableFromWebpage(
            pageText: "周一 19:00-21:00 晚自习",
            pageURL: "https://school.example/timetable",
            pageScreenshotPNG: dummyPNG,
            preferences: dsPrefs,
            apiKey: "sk-test"
        )
        #expect(ttResult.usedAI == true)
        #expect(ttResult.slots.count == 1)
        #expect(ttResult.slots.first?.isStudyPeriod == true)

        let mbResult = await aiService.extractManageBacDDLs(
            pageText: "IB Physics HL IA Draft due 2026-12-20",
            pageURL: "https://school.managebac.cn/student/tasks",
            pageScreenshotPNG: dummyPNG,
            preferences: dsPrefs,
            apiKey: "sk-test",
            now: makeDate(hour: 10, minute: 0)
        )
        #expect(mbResult.usedAI == true)
        #expect(mbResult.items.count == 1)
        #expect(mbResult.items.first?.title == "IA Draft")
        #expect(dsRequests == 2)
        #expect(dsSawImage == false)
    }

    // MARK: - 3. Task Prerequisite Dependencies

    @Test("SchedulingEngine schedules prerequisite before higher-priority dependent and handles cycles/inProgress")
    func schedulingEnginePrerequisiteDependencies() {
        let prefs = AppPreferences(
            workStartHour: 9,
            workStartMinute: 0,
            workEndHour: 18,
            workEndMinute: 0,
            breakEnabled: false,
            bufferMinutes: 10,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 2,
            useCustomStudyWindows: false
        )
        let now = makeDate(hour: 9, minute: 0)

        let prereqA = FlowTask(
            title: "步骤 A：收集资料",
            category: .learning,
            priority: .low,
            rawEstimatedMinutes: 30,
            status: .inbox
        )
        let dependentB = FlowTask(
            title: "步骤 B：撰写正文",
            category: .writing,
            priority: .urgent,
            rawEstimatedMinutes: 40,
            status: .inbox,
            deadline: makeDate(hour: 17, minute: 0),
            dependsOnTaskIDs: [prereqA.id]
        )

        let plan = SchedulingEngine.schedule(
            tasks: [dependentB, prereqA],
            busyBlocks: [],
            calibration: .empty,
            preferences: prefs,
            now: now,
            calendar: fixedCalendar
        )

        #expect(plan.unscheduledTaskIDs.isEmpty)
        let aAssign = plan.assignments.first { $0.taskID == prereqA.id }!
        let bAssign = plan.assignments.first { $0.taskID == dependentB.id }!
        #expect(bAssign.start >= aAssign.end.addingTimeInterval(10 * 60))
        #expect(bAssign.reason.contains("前置顺序"))

        // Cycle detection: A <- B <- C, proposing A dependsOn C must report cycle
        let taskC = FlowTask(title: "步骤 C", dependsOnTaskIDs: [dependentB.id])
        let allThree = [prereqA, dependentB, taskC]
        #expect(SchedulingEngine.wouldCreateDependencyCycle(taskID: prereqA.id, proposedPrerequisiteID: prereqA.id, in: allThree) == true)
        #expect(SchedulingEngine.wouldCreateDependencyCycle(taskID: prereqA.id, proposedPrerequisiteID: taskC.id, in: allThree) == true)
        #expect(SchedulingEngine.wouldCreateDependencyCycle(taskID: dependentB.id, proposedPrerequisiteID: prereqA.id, in: allThree) == false)

        // Completed prerequisite unblocks immediately even at start of day
        var doneA = prereqA
        doneA.status = .completed
        let unblockedPlan = SchedulingEngine.schedule(
            tasks: [doneA, dependentB],
            busyBlocks: [],
            calibration: .empty,
            preferences: prefs,
            now: now,
            calendar: fixedCalendar
        )
        let unblockedB = unblockedPlan.assignments.first { $0.taskID == dependentB.id }!
        #expect(unblockedB.start == makeDate(hour: 9, minute: 0))

        // Unscheduled prerequisite keeps dependent unscheduled (even though dependent itself fits)
        let impossiblePrereq = FlowTask(
            title: "需要 80 分钟的前置任务",
            rawEstimatedMinutes: 80,
            status: .inbox
        )
        let smallDependent = FlowTask(
            title: "后续小任务",
            rawEstimatedMinutes: 20,
            status: .inbox,
            dependsOnTaskIDs: [impossiblePrereq.id]
        )
        let tightPrefs = AppPreferences(
            workStartHour: 16,
            workStartMinute: 0,
            workEndHour: 17,
            workEndMinute: 0,
            breakEnabled: false,
            bufferMinutes: 10,
            minimumSlotMinutes: 15,
            schedulingHorizonDays: 1,
            useCustomStudyWindows: false
        )
        let blockedPlan = SchedulingEngine.schedule(
            tasks: [impossiblePrereq, smallDependent],
            busyBlocks: [],
            calibration: .empty,
            preferences: tightPrefs,
            now: makeDate(hour: 16, minute: 0),
            calendar: fixedCalendar
        )
        #expect(blockedPlan.unscheduledTaskIDs.contains(impossiblePrereq.id))
        #expect(blockedPlan.unscheduledTaskIDs.contains(smallDependent.id))

        // In-progress prerequisite pushes dependent past prereq end + buffer while leaving leading gap usable
        let runningPrereq = FlowTask(
            title: "正在进行的前置任务",
            rawEstimatedMinutes: 40,
            status: .inProgress,
            scheduledStart: makeDate(hour: 10, minute: 0),
            scheduledEnd: makeDate(hour: 10, minute: 40)
        )
        let waitingDependent = FlowTask(
            title: "前置完成后立即开始的任务",
            rawEstimatedMinutes: 30,
            status: .inbox,
            dependsOnTaskIDs: [runningPrereq.id]
        )
        let earlyIndependent = FlowTask(
            title: "上午空白时段独立任务",
            priority: .low,
            rawEstimatedMinutes: 30,
            status: .inbox
        )
        let inProgressPlan = SchedulingEngine.schedule(
            tasks: [runningPrereq, waitingDependent, earlyIndependent],
            busyBlocks: [],
            calibration: .empty,
            preferences: prefs,
            now: now,
            calendar: fixedCalendar
        )
        let waitAssign = inProgressPlan.assignments.first { $0.taskID == waitingDependent.id }!
        let indepAssign = inProgressPlan.assignments.first { $0.taskID == earlyIndependent.id }!
        #expect(waitAssign.start >= makeDate(hour: 10, minute: 50))
        #expect(indepAssign.start == makeDate(hour: 9, minute: 0))
    }

    // MARK: - 4. Pomodoro Focus / Rest Rhythm & Backwards-Compatible Codable

    @Test("PomodoroRhythmState triggers rest once at threshold and counts down break cleanly")
    func pomodoroRhythmLifecycle() {
        var rhythm = PomodoroRhythmState()

        // Disabled mode ignores elapsed time
        let disabledEv = rhythm.advanceFocus(by: 2000, enabled: false, focusMinutes: 25, breakMinutes: 5)
        #expect(disabledEv == .none)
        #expect(rhythm.continuousFocusSeconds == 0)
        #expect(rhythm.pendingBreakPrompt == false)

        // Accumulate under 25m -> no trigger
        #expect(rhythm.advanceFocus(by: 1499, enabled: true, focusMinutes: 25, breakMinutes: 5) == .none)
        #expect(rhythm.pendingBreakPrompt == false)

        // Crossing 25m (1500s) triggers once
        let triggerEv = rhythm.advanceFocus(by: 1, enabled: true, focusMinutes: 25, breakMinutes: 5)
        #expect(triggerEv == .restRecommended(focusedMinutes: 25, suggestedBreakMinutes: 5))
        #expect(rhythm.pendingBreakPrompt == true)

        // Continuing past threshold does not spam repeatedly
        #expect(rhythm.advanceFocus(by: 30, enabled: true, focusMinutes: 25, breakMinutes: 5) == .none)

        // Start 5m break
        rhythm.startBreak(breakMinutes: 5)
        #expect(rhythm.isOnBreak == true)
        #expect(rhythm.pendingBreakPrompt == false)
        #expect(rhythm.breakRemainingSeconds == 300)
        #expect(rhythm.completedFocusCycles == 1)

        #expect(rhythm.advanceBreak(by: 299) == .none)
        #expect(rhythm.isOnBreak == true)
        #expect(rhythm.advanceBreak(by: 1) == .breakFinished)
        #expect(rhythm.isOnBreak == false)
        #expect(rhythm.breakRemainingSeconds == 0)

        // Snooze resets continuous focus timer
        _ = rhythm.advanceFocus(by: 1500, enabled: true, focusMinutes: 25, breakMinutes: 5)
        #expect(rhythm.pendingBreakPrompt == true)
        rhythm.snoozeBreakPrompt()
        #expect(rhythm.pendingBreakPrompt == false)
        #expect(rhythm.continuousFocusSeconds == 0)
    }

    @Test("Models decode backwards-compatibly without new V1.6 JSON keys")
    func backwardsCompatibleModelDecoding() throws {
        let legacyTaskJSON = """
        {"id":"11111111-1111-1111-1111-111111111111","title":"旧版任务"}
        """
        let task = try JSONDecoder().decode(FlowTask.self, from: Data(legacyTaskJSON.utf8))
        #expect(task.dependsOnTaskIDs.isEmpty)
        #expect(task.isSampleData == false)

        let legacyNoteJSON = """
        {"title":"旧版笔记"}
        """
        let note = try JSONDecoder().decode(MemoNote.self, from: Data(legacyNoteJSON.utf8))
        #expect(note.isSampleData == false)

        let legacyCompletionJSON = """
        {"taskID":"11111111-1111-1111-1111-111111111111","title":"旧完成记录"}
        """
        let completion = try JSONDecoder().decode(CompletionRecord.self, from: Data(legacyCompletionJSON.utf8))
        #expect(completion.isSampleData == false)

        let legacySlotJSON = """
        {"name":"Math","weekday":1,"startHour":8,"startMinute":0,"endHour":8,"endMinute":45}
        """
        let slot = try JSONDecoder().decode(CourseSlot.self, from: Data(legacySlotJSON.utf8))
        #expect(slot.isSampleData == false)

        let prefs = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(prefs.pomodoroBreakEnabled == false)
        #expect(prefs.pomodoroFocusMinutes == 25)
        #expect(prefs.pomodoroBreakMinutes == 5)
    }

    @MainActor
    @Test("EventKitRemindersService background callback pattern resumes @MainActor safely in Swift 6")
    func remindersBackgroundCallbackResumesSafelyOnMainActor() async {
        let store = EKEventStore()
        let reminder = EKReminder(eventStore: store)
        reminder.title = "后台队列回调测试"
        reminder.notes = "备注正文"
        reminder.isCompleted = true
        nonisolated(unsafe) let box = [reminder]

        let snapshots = await EventKitRemindersService.bridgeBackgroundFetch { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                completion(box)
            }
        }

        #expect(snapshots.count == 1)
        #expect(snapshots.first?.title == "后台队列回调测试")
        #expect(snapshots.first?.notes == "备注正文")
        #expect(snapshots.first?.isCompleted == true)
    }
}

private enum MockRouterURLProtocolHelper {
    static func clearAndRegister(
        protocolType: V16MockURLProtocol.Type,
        host: String,
        handler: @escaping @Sendable (URLRequest) throws -> (Int, Data)
    ) {
        protocolType.register(host: host, handler: handler)
    }
}

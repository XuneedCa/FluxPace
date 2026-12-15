import AppKit
import FluxPaceCore
import Foundation
import Observation

@MainActor
@Observable
public final class AppState {
    public var tasks: [FlowTask] = []
    public var notes: [MemoNote] = []
    public var completions: [CompletionRecord] = []
    public var busyBlocks: [CalendarBusyBlock] = []
    public var availableCalendars: [CalendarSummary] = []
    public var availableReminderLists: [CalendarSummary] = []
    public var preferences: AppPreferences = AppPreferences()
    public var calibration: CalibrationSnapshot = .empty
    public var manageBacItems: [ManageBacItem] = []
    public var timetable: [CourseSlot] = []

    public var activeTaskID: UUID?
    public var isTimerRunning: Bool = false
    public var sessionElapsedSeconds: Int = 0

    public var calendarAuthState: CalendarAuthorizationState = .notDetermined
    public var remindersAuthState: CalendarAuthorizationState = .notDetermined
    public var statusBanner: StatusBanner?
    public var pendingEarlyFinishPrompt: EarlyFinishPrompt?
    public var pomodoroState: PomodoroRhythmState = PomodoroRhythmState()
    public var isAnalyzingCapture: Bool = false
    public var isSyncingManageBac: Bool = false
    public var isSyncingTimetable: Bool = false
    public var isSyncingReminders: Bool = false
    public var manageBacSyncError: String?
    public var isICloudSyncEnabled: Bool = false
    public var storageDirectoryPath: String = ""
    public var fetchedModels: [String] = []
    public var isFetchingModels: Bool = false

    public var showOnboardingSheet: Bool = false
    public var availableUpdate: AvailableUpdate?
    public var showUpdateSheet: Bool = false
    public var isCheckingForUpdates: Bool = false
    public var isDownloadingUpdate: Bool = false
    public var updateDownloadProgress: Double = 0
    public var updateErrorMessage: String?

    public let persistence: PersistenceStore
    public let keychain: KeychainStore
    public let calendarService: any CalendarServiceProtocol
    public let remindersService: any RemindersServiceProtocol
    public let aiService: AIService
    public let manageBacService: ManageBacService
    public let updaterService: GitHubUpdaterService
    public let notifications: NotificationService
    public let hotKeyManager: GlobalHotKeyManager

    private var timer: Timer?
    private var lastTickDate: Date?
    private var taskIDBeforeBreak: UUID?
    private var manageBacSyncTimer: Timer?
    private var updateDownloadTask: Task<Void, Never>?

    public var onToggleQuickCapture: (@MainActor () -> Void)?

    public init(
        persistence: PersistenceStore = PersistenceStore(),
        keychain: KeychainStore? = nil,
        calendarService: (any CalendarServiceProtocol)? = nil,
        remindersService: (any RemindersServiceProtocol)? = nil,
        aiService: AIService = AIService(),
        manageBacService: ManageBacService = ManageBacService(),
        updaterService: GitHubUpdaterService = GitHubUpdaterService(),
        notifications: NotificationService = NotificationService(),
        hotKeyManager: GlobalHotKeyManager = GlobalHotKeyManager()
    ) {
        self.persistence = persistence
        let fallbackKeysURL = persistence.baseDirectory.appendingPathComponent("apikeys.fallback.json")
        self.keychain = keychain ?? KeychainStore(fallbackFileURL: fallbackKeysURL)
        self.calendarService = calendarService ?? EventKitCalendarService()
        self.remindersService = remindersService ?? EventKitRemindersService()
        self.aiService = aiService
        self.manageBacService = manageBacService
        self.updaterService = updaterService
        self.notifications = notifications
        self.hotKeyManager = hotKeyManager

        loadInitialState()
    }

    // MARK: - Derived Properties

    public var activeTask: FlowTask? {
        guard let activeTaskID else { return nil }
        return tasks.first { $0.id == activeTaskID }
    }

    public var focusCandidateTask: FlowTask? {
        if let active = activeTask, active.status != .completed && active.status != .archived {
            return active
        }
        return scheduledTodayTasks.first ?? unscheduledTasks.first
    }

    public var scheduledTodayTasks: [FlowTask] {
        let cal = Calendar.current
        return tasks
            .filter {
                ($0.status == .scheduled || $0.status == .inProgress)
                    && ($0.scheduledStart.map { cal.isDateInToday($0) } ?? false)
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    public var scheduledAllUpcomingTasks: [FlowTask] {
        tasks
            .filter { $0.status == .scheduled || $0.status == .inProgress }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
    }

    public var unscheduledTasks: [FlowTask] {
        tasks
            .filter { $0.status == .inbox }
            .sorted {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return $0.createdAt < $1.createdAt
            }
    }

    public var completedTasks: [FlowTask] {
        tasks
            .filter { $0.status == .completed }
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    public var activeRemainingSeconds: Int {
        guard let task = activeTask else { return 0 }
        let plannedSec = task.activePlannedMinutes * 60
        let totalSpent = task.actualFocusedSeconds
        return plannedSec - totalSpent
    }

    public var menuBarSymbol: String {
        if pomodoroState.isOnBreak {
            return "cup.and.saucer.fill"
        }
        if let _ = activeTask, isTimerRunning {
            return activeRemainingSeconds < 0 ? "timer.circle.fill" : "play.circle.fill"
        }
        if activeTask != nil {
            return "pause.circle.fill"
        }
        return scheduledTodayTasks.isEmpty ? "square.stack.3d.up" : "calendar.badge.clock"
    }

    public var menuBarTitle: String {
        if pomodoroState.isOnBreak {
            let clock = FlowFormatters.countdownString(remainingSeconds: pomodoroState.breakRemainingSeconds)
            return " 休息 · \(clock)"
        }
        if let task = activeTask {
            let shortTitle = String(task.title.prefix(10))
            let clock = FlowFormatters.countdownString(remainingSeconds: activeRemainingSeconds)
            return " \(shortTitle) · \(clock)"
        }
        let todayCount = scheduledTodayTasks.count
        let inboxCount = unscheduledTasks.count
        if todayCount > 0 {
            return " \(todayCount) 块"
        } else if inboxCount > 0 {
            return " \(inboxCount) 待排"
        }
        return ""
    }

    // MARK: - Lifecycle & Persistence

    public func loadInitialState() {
        let workspace = persistence.loadWorkspace()
        self.tasks = workspace.tasks
        self.notes = workspace.notes
        self.completions = workspace.completions
        var loadedPrefs = workspace.preferences
        // If running Campus edition and URLs are empty, fill campus defaults (still freely editable by user).
        if AppFlavor.edition == .campus {
            if loadedPrefs.manageBacSchoolURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                loadedPrefs.manageBacSchoolURL = AppFlavor.defaultManageBacSchoolURL
            }
            if loadedPrefs.academicPortalURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                loadedPrefs.academicPortalURL = AppFlavor.defaultAcademicPortalURL
            }
        }
        self.preferences = loadedPrefs
        self.calibration = AdaptiveEstimator.analyze(records: completions)
        self.manageBacItems = workspace.manageBacItems.sorted { $0.dueDate < $1.dueDate }
        self.timetable = workspace.timetable.sorted {
            if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
            return $0.startMinutesFromMidnight < $1.startMinutesFromMidnight
        }
        self.isICloudSyncEnabled = persistence.isICloudSyncActive
        self.storageDirectoryPath = persistence.activeDirectory.path
        self.fetchedModels = loadedPrefs.cachedModels

        if let running = tasks.first(where: { $0.status == .inProgress }) {
            self.activeTaskID = running.id
            self.isTimerRunning = false
        }

        refreshCalendarState()
        refreshRemindersState()
        configureManageBacAutoSync()

        if !preferences.hasCompletedOnboarding {
            let hasExistingSetup = !tasks.isEmpty || !timetable.isEmpty || !manageBacItems.isEmpty || hasConfiguredAIKey
            if hasExistingSetup {
                preferences.hasCompletedOnboarding = true
                persistence.savePreferences(preferences)
            } else if Bundle.main.bundleURL.pathExtension == "app" {
                showOnboardingSheet = true
            }
        }
    }

    public var currentAppVersionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.6.1"
    }

    public var hasConfiguredAIKey: Bool {
        guard preferences.aiProvider.requiresAPIKey else { return true }
        let key = keychain.loadAPIKey(for: preferences.aiProvider)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !key.isEmpty
    }

    public func registerGlobalHotKey() {
        hotKeyManager.register(preset: preferences.hotKeyPreset) { [weak self] in
            self?.onToggleQuickCapture?()
        }
    }

    public func updatePreferences(_ updated: AppPreferences) {
        let hotKeyChanged = updated.hotKeyPreset != preferences.hotKeyPreset
        let syncConfigChanged = updated.manageBacAutoSyncEnabled != preferences.manageBacAutoSyncEnabled
            || updated.manageBacICSURL != preferences.manageBacICSURL
            || updated.manageBacSyncIntervalMinutes != preferences.manageBacSyncIntervalMinutes
        var stamped = updated
        stamped.updatedAt = Date()
        preferences = stamped
        persistence.savePreferences(stamped)
        if hotKeyChanged {
            registerGlobalHotKey()
        }
        if syncConfigChanged {
            configureManageBacAutoSync()
        }
        refreshCalendarState()
        refreshRemindersState()
    }

    // MARK: - AI Capture & Commit

    public func analyzeCapture(text: String, imageData: Data?, modeHint: CaptureModeHint = .auto) async -> CaptureResult {
        isAnalyzingCapture = true
        defer { isAnalyzingCapture = false }

        let apiKey = keychain.loadAPIKey(for: preferences.aiProvider)
        return await aiService.analyzeCapture(
            text: text,
            imageData: imageData,
            modeHint: modeHint,
            calibration: calibration,
            preferences: preferences,
            apiKey: apiKey
        )
    }

    public func commitTask(
        from result: CaptureResult,
        imageData: Data?,
        autoSchedule: Bool
    ) {
        let imagePath = saveAttachmentIfPresent(imageData)
        let deadlineDate = result.deadlineISO.flatMap { ISO8601DateFormatter().date(from: $0) }
        let microSteps = result.microSteps.enumerated().map { idx, stepTitle in
            let approx = max(5, result.estimatedMinutes / max(1, result.microSteps.count))
            return MicroStep(title: stepTitle, isDone: false, estimatedMinutes: idx == 0 ? min(10, approx) : approx)
        }
        let calibrated = AdaptiveEstimator.calibratedDuration(
            rawMinutes: result.estimatedMinutes,
            category: result.category,
            bucket: nil,
            snapshot: calibration
        )

        let task = FlowTask(
            title: result.title,
            notes: result.notes,
            category: result.category,
            priority: result.priority,
            energyLevel: result.energyLevel,
            rawEstimatedMinutes: result.estimatedMinutes,
            calibratedMinutes: calibrated,
            microSteps: microSteps,
            status: .inbox,
            deadline: deadlineDate,
            sourceImagePath: imagePath
        )

        tasks.insert(task, at: 0)
        persistence.saveTasks(tasks)

        if autoSchedule {
            rescheduleAll(fromNow: true, showFeedback: true)
        } else {
            showBanner("已加入待办池：\(task.title)（校准预估 \(calibrated) 分钟）", style: .info)
        }
    }

    public func commitNote(from result: CaptureResult, imageData: Data?) {
        let imagePath = saveAttachmentIfPresent(imageData)
        let bodyText = !result.notes.isEmpty ? result.notes : result.summary
        var note = MemoNote(
            title: result.title,
            content: bodyText,
            category: result.noteCategory,
            tags: result.tags,
            amount: result.amount,
            sourceImagePath: imagePath
        )

        do {
            let exportedURL = try MarkdownNoteExporter.export(note: note, toDirectory: preferences.notesDirectoryPath)
            note.markdownFilePath = exportedURL.path
            showBanner("笔记已归档至 Markdown：\(exportedURL.lastPathComponent)", style: .success)
        } catch {
            showBanner("已保存笔记，但 Markdown 导出失败：\(error.localizedDescription)", style: .warning)
        }

        notes.insert(note, at: 0)
        persistence.saveNotes(notes)
    }

    public func addQuickTask(
        title: String,
        category: TaskCategory = .coding,
        priority: TaskPriority = .normal,
        rawMinutes: Int = 30,
        autoSchedule: Bool = true
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let calibrated = AdaptiveEstimator.calibratedDuration(
            rawMinutes: rawMinutes,
            category: category,
            bucket: nil,
            snapshot: calibration
        )
        let steps = LocalFallbackParser.defaultMicroSteps(for: trimmed, category: category)
            .map { MicroStep(title: $0, estimatedMinutes: max(5, calibrated / 3)) }
        let task = FlowTask(
            title: trimmed,
            category: category,
            priority: priority,
            energyLevel: category.defaultEnergyLevel,
            rawEstimatedMinutes: rawMinutes,
            calibratedMinutes: calibrated,
            microSteps: steps
        )
        tasks.insert(task, at: 0)
        persistence.saveTasks(tasks)
        if autoSchedule {
            rescheduleAll(fromNow: true, showFeedback: true)
        }
    }

    // MARK: - Scheduling & EventKit Sync

    public func refreshCalendarState() {
        calendarAuthState = calendarService.authorizationState
        guard calendarAuthState.canReadAndWrite else {
            availableCalendars = []
            busyBlocks = []
            return
        }

        availableCalendars = calendarService.listCalendars()
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: preferences.schedulingHorizonDays + 1, to: start) ?? start.addingTimeInterval(86400 * 7)
        busyBlocks = calendarService.fetchBusyBlocks(
            from: start,
            to: end,
            ignoredCalendarIDs: Set(preferences.ignoredCalendarIDs)
        )
    }

    public func requestCalendarPermission() async {
        let granted = await calendarService.requestAccess()
        refreshCalendarState()
        if granted {
            showBanner("已开启系统日历，排期会自动避开日程并同步写入", style: .success)
            rescheduleAll(fromNow: true, showFeedback: false)
        } else {
            showBanner("未开启日历权限，排期暂只保存在本地", style: .warning)
        }
    }

    public func requestCalendarPermissionOnFirstLaunchIfNeeded() async {
        guard !preferences.hasRequestedCalendarPermissionOnLaunch,
              calendarService.authorizationState == .notDetermined,
              Bundle.main.bundleURL.pathExtension == "app" else {
            return
        }
        preferences.hasRequestedCalendarPermissionOnLaunch = true
        persistence.savePreferences(preferences)
        await requestCalendarPermission()
    }

    public func rescheduleAll(fromNow: Bool = true, anchorOverride: Date? = nil, showFeedback: Bool = true) {
        refreshCalendarState()
        let anchor = anchorOverride ?? (fromNow ? Date() : Calendar.current.startOfDay(for: Date()))

        let plan = SchedulingEngine.schedule(
            tasks: tasks,
            busyBlocks: busyBlocks,
            timetable: timetable,
            calibration: calibration,
            preferences: preferences,
            now: anchor
        )

        let assignMap = Dictionary(uniqueKeysWithValues: plan.assignments.map { ($0.taskID, $0) })
        let stamp = Date()

        for idx in tasks.indices {
            if tasks[idx].status == .completed || tasks[idx].status == .archived || tasks[idx].status == .inProgress {
                continue
            }
            if let assignment = assignMap[tasks[idx].id] {
                tasks[idx].status = .scheduled
                tasks[idx].scheduledStart = assignment.start
                tasks[idx].scheduledEnd = assignment.end
                tasks[idx].calibratedMinutes = assignment.calibratedMinutes
                tasks[idx].scheduleReason = assignment.reason
                tasks[idx].updatedAt = stamp
            } else if tasks[idx].status == .scheduled {
                tasks[idx].status = .inbox
                tasks[idx].scheduledStart = nil
                tasks[idx].scheduledEnd = nil
                tasks[idx].scheduleReason = nil
                tasks[idx].updatedAt = stamp
            }
        }

        syncTasksToCalendarIfEnabled()
        persistence.saveTasks(tasks)
        persistence.exportReadableScheduleSnapshot(tasks: tasks, timetable: timetable)
        if preferences.markdownTaskSyncEnabled {
            _ = try? MarkdownTaskSyncService.exportTasks(tasks, toDirectory: preferences.notesDirectoryPath)
        }
        if preferences.remindersSyncEnabled && remindersAuthState.canReadAndWrite && !isSyncingReminders {
            Task { await self.syncRemindersBidirectional(silent: true) }
        }
        notifications.scheduleUpcomingReminders(for: tasks, enabled: preferences.notificationsEnabled)

        if showFeedback {
            showBanner(plan.summary, style: .success)
        }
    }

    private func syncTasksToCalendarIfEnabled() {
        guard preferences.calendarSyncEnabled, calendarService.authorizationState.canReadAndWrite else { return }
        do {
            let map = try calendarService.syncScheduledTasks(tasks, calendarName: preferences.fluxPaceCalendarName)
            for idx in tasks.indices {
                if let eventID = map[tasks[idx].id] {
                    tasks[idx].calendarEventID = eventID
                } else if tasks[idx].status == .completed || tasks[idx].status == .inbox {
                    tasks[idx].calendarEventID = nil
                }
            }
            let timetableToSync = preferences.syncTimetableToCalendar ? timetable : []
            _ = try calendarService.syncTimetable(
                timetableToSync,
                horizonDays: max(14, preferences.schedulingHorizonDays),
                calendarName: preferences.fluxPaceCalendarName
            )
            refreshCalendarState()
        } catch {
            showBanner("日历写回失败：\(error.localizedDescription)", style: .warning)
        }
    }

    public func setSyncTimetableToCalendar(_ enabled: Bool) {
        preferences.syncTimetableToCalendar = enabled
        persistence.savePreferences(preferences)

        if enabled && !calendarService.authorizationState.canReadAndWrite {
            Task { await requestCalendarPermission() }
            return
        }
        guard calendarService.authorizationState.canReadAndWrite else {
            refreshCalendarState()
            showBanner(enabled ? "已开启课表写入日历（授权日历权限后生效）。" : "已关闭课表写入系统日历。", style: .info)
            return
        }

        do {
            let count = try calendarService.syncTimetable(
                enabled ? timetable : [],
                horizonDays: max(14, preferences.schedulingHorizonDays),
                calendarName: preferences.fluxPaceCalendarName
            )
            refreshCalendarState()
            if enabled {
                showBanner("已将未来 14 天课表写入系统日历（共 \(count) 节）。", style: .success)
            } else {
                showBanner("已关闭课表写入日历，并移除已同步的课表日程。", style: .info)
            }
        } catch {
            showBanner("课表日历同步失败：\(error.localizedDescription)", style: .warning)
        }
    }

    public func clearAllCalendarWrites() {
        refreshCalendarState()
        guard calendarService.authorizationState.canReadAndWrite else {
            showBanner("还没开启日历权限，请到「系统设置 > 隐私与安全性 > 日历」允许 FluxPace", style: .warning)
            return
        }

        do {
            let removed = try calendarService.clearAllFluxPaceEvents(calendarName: preferences.fluxPaceCalendarName)
            for idx in tasks.indices {
                tasks[idx].calendarEventID = nil
            }
            persistence.saveTasks(tasks)
            refreshCalendarState()
            if removed > 0 {
                showBanner("已清空 \(removed) 条日历日程", style: .success)
            } else {
                showBanner("系统日历里没有 FluxPace 写入的日程", style: .info)
            }
        } catch {
            showBanner("清空日历写入失败：\(error.localizedDescription)", style: .warning)
        }
    }

    // MARK: - Focus Execution & Anti-Procrastination Controls

    public func startFocus(taskID: UUID) {
        pomodoroState.endBreakEarly()
        taskIDBeforeBreak = nil
        if let currentID = activeTaskID, currentID != taskID {
            pauseFocus()
            if let oldIdx = tasks.firstIndex(where: { $0.id == currentID }), tasks[oldIdx].status == .inProgress {
                tasks[oldIdx].status = .scheduled
            }
        }

        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let now = Date()
        tasks[idx].status = .inProgress
        tasks[idx].updatedAt = now
        if tasks[idx].scheduledStart == nil {
            tasks[idx].scheduledStart = now
            tasks[idx].scheduledEnd = now.addingTimeInterval(TimeInterval(tasks[idx].calibratedMinutes * 60))
        }
        activeTaskID = taskID
        isTimerRunning = true
        lastTickDate = now
        startTimerLoop()

        persistence.saveTasks(tasks)
        syncTasksToCalendarIfEnabled()
    }

    public func pauseFocus() {
        flushElapsedTime()
        if let activeTaskID, let idx = tasks.firstIndex(where: { $0.id == activeTaskID }) {
            tasks[idx].updatedAt = Date()
        }
        isTimerRunning = false
        stopTimerLoop()
        persistence.saveTasks(tasks)
    }

    public func resumeFocus() {
        pomodoroState.endBreakEarly()
        taskIDBeforeBreak = nil
        guard activeTaskID != nil else {
            if let next = focusCandidateTask {
                startFocus(taskID: next.id)
            }
            return
        }
        isTimerRunning = true
        lastTickDate = Date()
        startTimerLoop()
    }

    public func startPomodoroBreak() {
        let resumeTarget = activeTaskID
        if isTimerRunning {
            pauseFocus()
        }
        taskIDBeforeBreak = resumeTarget
        pomodoroState.startBreak(breakMinutes: preferences.pomodoroBreakMinutes)
        lastTickDate = Date()
        startTimerLoop()
    }

    public func skipPomodoroBreak() {
        pomodoroState.snoozeBreakPrompt()
    }

    public func endPomodoroBreak(resumePreviousTask: Bool = true) {
        pomodoroState.endBreakEarly()
        let resumeTarget = taskIDBeforeBreak ?? activeTaskID
        taskIDBeforeBreak = nil
        if !isTimerRunning {
            stopTimerLoop()
        }
        if resumePreviousTask, let resumeTarget,
           tasks.contains(where: { $0.id == resumeTarget && $0.status != .completed && $0.status != .archived }) {
            startFocus(taskID: resumeTarget)
        }
    }

    public func extendTask(taskID: UUID, byMinutes minutes: Int = 15) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].calibratedMinutes += minutes
        tasks[idx].updatedAt = Date()
        if let end = tasks[idx].scheduledEnd {
            tasks[idx].scheduledEnd = end.addingTimeInterval(TimeInterval(minutes * 60))
        } else if let start = tasks[idx].scheduledStart {
            tasks[idx].scheduledEnd = start.addingTimeInterval(TimeInterval(tasks[idx].calibratedMinutes * 60))
        }
        persistence.saveTasks(tasks)
        syncTasksToCalendarIfEnabled()
        showBanner("已为「\(tasks[idx].title)」延长 \(minutes) 分钟", style: .info)
    }

    public func snoozeAndReschedule(taskID: UUID) {
        if activeTaskID == taskID {
            pauseFocus()
            activeTaskID = nil
        }
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].rescheduleCount += 1
        tasks[idx].status = .inbox
        tasks[idx].scheduledStart = nil
        tasks[idx].scheduledEnd = nil
        tasks[idx].updatedAt = Date()
        persistence.saveTasks(tasks)
        rescheduleAll(fromNow: true, showFeedback: false)
        showBanner("已将「\(tasks[idx].title)」推迟到后续空闲时段", style: .info)
    }

    public func completeTask(taskID: UUID, overrideActualMinutes: Int? = nil) {
        if activeTaskID == taskID {
            flushElapsedTime()
            isTimerRunning = false
            stopTimerLoop()
            activeTaskID = nil
        }

        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let now = Date()
        let task = tasks[idx]
        let computedActual: Int
        if let overrideActualMinutes {
            computedActual = max(1, overrideActualMinutes)
        } else if task.actualFocusedSeconds >= 60 {
            computedActual = max(1, Int((Double(task.actualFocusedSeconds) / 60.0).rounded()))
        } else {
            computedActual = max(1, task.calibratedMinutes)
        }

        tasks[idx].status = .completed
        tasks[idx].completedAt = now
        tasks[idx].updatedAt = now
        for stepIdx in tasks[idx].microSteps.indices {
            tasks[idx].microSteps[stepIdx].isDone = true
        }

        let bucket = TimeBucket.from(date: task.scheduledStart ?? now)
        let record = CompletionRecord(
            taskID: task.id,
            title: task.title,
            category: task.category,
            energyLevel: task.energyLevel,
            timeBucket: bucket,
            rawEstimatedMinutes: task.rawEstimatedMinutes,
            calibratedEstimatedMinutes: task.calibratedMinutes,
            actualMinutes: computedActual,
            rescheduleCount: task.rescheduleCount,
            completedAt: now
        )

        completions.append(record)
        calibration = AdaptiveEstimator.analyze(records: completions)

        // Re-calibrate remaining uncompleted tasks using updated multiplier!
        for j in tasks.indices where tasks[j].status == .inbox || tasks[j].status == .scheduled {
            let targetBucket = tasks[j].scheduledStart.map { TimeBucket.from(date: $0) }
            tasks[j].calibratedMinutes = AdaptiveEstimator.calibratedDuration(
                rawMinutes: tasks[j].rawEstimatedMinutes,
                category: tasks[j].category,
                bucket: targetBucket,
                snapshot: calibration
            )
            tasks[j].updatedAt = now
        }

        if let eventID = task.calendarEventID {
            calendarService.removeEvent(identifier: eventID)
            tasks[idx].calendarEventID = nil
        }

        persistence.saveTasks(tasks)
        persistence.saveCompletions(completions)
        syncTasksToCalendarIfEnabled()
        if preferences.markdownTaskSyncEnabled {
            _ = try? MarkdownTaskSyncService.exportTasks(tasks, toDirectory: preferences.notesDirectoryPath)
        }
        if preferences.remindersSyncEnabled && remindersAuthState.canReadAndWrite && !isSyncingReminders {
            Task { await self.syncRemindersBidirectional(silent: true) }
        }

        if let earlyEval = SchedulingEngine.evaluateEarlyFinish(
            completedTask: task,
            now: now,
            remainingTasks: tasks,
            restBufferMinutes: preferences.earlyFinishRestBufferMinutes
        ) {
            if preferences.autoPullForwardOnEarlyFinish {
                pullForwardAfterEarlyFinish(anchor: earlyEval.suggestedAnchor, savedMinutes: earlyEval.savedMinutes)
                return
            }
            pendingEarlyFinishPrompt = EarlyFinishPrompt(
                completedTitle: task.title,
                savedMinutes: earlyEval.savedMinutes,
                suggestedAnchor: earlyEval.suggestedAnchor,
                nextTaskTitle: earlyEval.nextTaskTitle
            )
        }

        let toast = String(
            format: "已完成「%@」（实际 %d 分钟，原预估 %d 分钟）",
            String(task.title.prefix(12)),
            computedActual,
            task.rawEstimatedMinutes
        )
        showBanner(toast, style: .success)
        notifications.sendImmediateNotification(title: "任务已完成", body: toast, enabled: preferences.notificationsEnabled)
    }

    public func pullForwardAfterEarlyFinish(anchor: Date? = nil, savedMinutes: Int? = nil) {
        let prompt = pendingEarlyFinishPrompt
        let effectiveAnchor = anchor
            ?? prompt?.suggestedAnchor
            ?? Date().addingTimeInterval(TimeInterval(preferences.earlyFinishRestBufferMinutes * 60))
        _ = savedMinutes ?? prompt?.savedMinutes ?? 10
        pendingEarlyFinishPrompt = nil

        rescheduleAll(fromNow: true, anchorOverride: effectiveAnchor, showFeedback: false)
        showBanner(
            "已前移后续任务，留出 \(preferences.earlyFinishRestBufferMinutes) 分钟休息",
            style: .success
        )
    }

    public func dismissEarlyFinishPrompt() {
        pendingEarlyFinishPrompt = nil
    }

    public func toggleMicroStep(taskID: UUID, stepID: UUID) {
        guard let tIdx = tasks.firstIndex(where: { $0.id == taskID }),
              let sIdx = tasks[tIdx].microSteps.firstIndex(where: { $0.id == stepID }) else { return }
        tasks[tIdx].microSteps[sIdx].isDone.toggle()
        tasks[tIdx].updatedAt = Date()
        persistence.saveTasks(tasks)
    }

    public func updateTask(_ updated: FlowTask) {
        guard let idx = tasks.firstIndex(where: { $0.id == updated.id }) else { return }
        var stamped = updated
        stamped.updatedAt = Date()
        tasks[idx] = stamped
        persistence.saveTasks(tasks)
        syncTasksToCalendarIfEnabled()
    }

    public func toggleTaskDependency(taskID: UUID, prerequisiteID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        if tasks[idx].dependsOnTaskIDs.contains(prerequisiteID) {
            tasks[idx].dependsOnTaskIDs.removeAll { $0 == prerequisiteID }
        } else {
            if SchedulingEngine.wouldCreateDependencyCycle(taskID: taskID, proposedPrerequisiteID: prerequisiteID, in: tasks) {
                showBanner("不能循环设为前置任务，请改选其他任务", style: .warning)
                return
            }
            tasks[idx].dependsOnTaskIDs.append(prerequisiteID)
        }
        tasks[idx].updatedAt = Date()
        persistence.saveTasks(tasks)
        rescheduleAll(fromNow: true, showFeedback: false)
    }

    public func deleteTask(id: UUID) {
        if activeTaskID == id {
            pauseFocus()
            activeTaskID = nil
        }
        if taskIDBeforeBreak == id {
            taskIDBeforeBreak = nil
        }
        if let task = tasks.first(where: { $0.id == id }), let eventID = task.calendarEventID {
            calendarService.removeEvent(identifier: eventID)
        }
        tasks.removeAll { $0.id == id }
        for idx in tasks.indices where tasks[idx].dependsOnTaskIDs.contains(id) {
            tasks[idx].dependsOnTaskIDs.removeAll { $0 == id }
        }
        persistence.saveTasks(tasks)
        syncTasksToCalendarIfEnabled()
    }

    public func deleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
        persistence.saveNotes(notes)
    }

    public func deleteCompletionRecord(id: UUID) {
        completions.removeAll { $0.id == id }
        calibration = AdaptiveEstimator.analyze(records: completions)
        persistence.saveCompletions(completions)
        showBanner("已移除该条记录，耗时倍率已更新", style: .info)
    }

    public func resetAllCalibration() {
        completions.removeAll()
        calibration = .empty
        persistence.saveCompletions([])
        showBanner("已重置时间校准记录", style: .info)
    }

    public var hasSampleData: Bool {
        SampleDataCatalog.hasAnySampleData(
            tasks: tasks,
            notes: notes,
            completions: completions,
            manageBacItems: manageBacItems,
            timetable: timetable
        )
    }

    public func clearSampleData() {
        let result = SampleDataCatalog.removeSampleData(
            tasks: tasks,
            notes: notes,
            completions: completions,
            manageBacItems: manageBacItems,
            timetable: timetable
        )
        guard result.totalRemoved > 0 else {
            showBanner("当前没有示例数据", style: .info)
            return
        }

        if let activeID = activeTaskID, result.removedTaskIDs.contains(activeID) {
            pauseFocus()
            activeTaskID = nil
        }
        if let beforeBreakID = taskIDBeforeBreak, result.removedTaskIDs.contains(beforeBreakID) {
            taskIDBeforeBreak = nil
        }
        for task in tasks where result.removedTaskIDs.contains(task.id) {
            if let eventID = task.calendarEventID {
                calendarService.removeEvent(identifier: eventID)
            }
        }

        tasks = result.remainingTasks
        notes = result.remainingNotes
        completions = result.remainingCompletions
        manageBacItems = result.remainingManageBacItems
        timetable = result.remainingTimetable
        calibration = AdaptiveEstimator.analyze(records: completions)

        persistence.saveTasks(tasks)
        persistence.saveNotes(notes)
        persistence.saveCompletions(completions)
        persistence.saveManageBacItems(manageBacItems)
        persistence.saveTimetable(timetable)

        rescheduleAll(fromNow: true, showFeedback: false)
        showBanner("已清除 \(result.totalRemoved) 条示例数据，个人任务与笔记保留", style: .success)
    }

    public func loadSampleDemoData() {
        let now = Date()
        let cal = Calendar.current

        let sampleCompletions: [CompletionRecord] = [
            CompletionRecord(taskID: UUID(), title: "优化菜单栏状态同步", category: .coding, energyLevel: .deep, timeBucket: .morning, rawEstimatedMinutes: 30, calibratedEstimatedMinutes: 30, actualMinutes: 35, rescheduleCount: 0, completedAt: now.addingTimeInterval(-86400 * 3), isSampleData: true),
            CompletionRecord(taskID: UUID(), title: "实现 EventKit 日历读写", category: .coding, energyLevel: .deep, timeBucket: .morning, rawEstimatedMinutes: 45, calibratedEstimatedMinutes: 45, actualMinutes: 60, rescheduleCount: 0, completedAt: now.addingTimeInterval(-86400 * 2), isSampleData: true),
            CompletionRecord(taskID: UUID(), title: "撰写本周项目周报", category: .writing, energyLevel: .deep, timeBucket: .afternoon, rawEstimatedMinutes: 30, calibratedEstimatedMinutes: 35, actualMinutes: 50, rescheduleCount: 1, completedAt: now.addingTimeInterval(-86400 * 2 + 14400), isSampleData: true),
            CompletionRecord(taskID: UUID(), title: "同步客户端发布节奏", category: .communication, energyLevel: .medium, timeBucket: .afternoon, rawEstimatedMinutes: 20, calibratedEstimatedMinutes: 20, actualMinutes: 25, rescheduleCount: 1, completedAt: now.addingTimeInterval(-86400 * 1), isSampleData: true),
            CompletionRecord(taskID: UUID(), title: "重构自适应算法测试", category: .coding, energyLevel: .deep, timeBucket: .evening, rawEstimatedMinutes: 40, calibratedEstimatedMinutes: 45, actualMinutes: 45, rescheduleCount: 0, completedAt: now.addingTimeInterval(-3600 * 16), isSampleData: true),
            CompletionRecord(taskID: UUID(), title: "整理报销发票与快递", category: .admin, energyLevel: .light, timeBucket: .afternoon, rawEstimatedMinutes: 15, calibratedEstimatedMinutes: 15, actualMinutes: 20, rescheduleCount: 0, completedAt: now.addingTimeInterval(-3600 * 6), isSampleData: true)
        ]

        completions.removeAll { SampleDataCatalog.isSampleCompletion($0) }
        completions.append(contentsOf: sampleCompletions)
        calibration = AdaptiveEstimator.analyze(records: completions)

        let demoTasks: [FlowTask] = [
            FlowTask(
                title: "完成 FluxPace 核心界面走查",
                notes: "检查暗色模式对比度与快捷键响应",
                category: .coding,
                priority: .high,
                energyLevel: .deep,
                rawEstimatedMinutes: 45,
                microSteps: [
                    MicroStep(title: "检查菜单栏倒计时与字体对齐", estimatedMinutes: 10),
                    MicroStep(title: "测试 ⌥Space 悬浮速记窗粘贴图片", estimatedMinutes: 15),
                    MicroStep(title: "验证重排剩余任务写入系统日历", estimatedMinutes: 20)
                ],
                deadline: cal.date(bySettingHour: 21, minute: 0, second: 0, of: now),
                isSampleData: true
            ),
            FlowTask(
                title: "输出 v1.0 上线说明文档",
                notes: "总结核心卖点与快捷键说明",
                category: .writing,
                priority: .normal,
                energyLevel: .deep,
                rawEstimatedMinutes: 30,
                microSteps: [
                    MicroStep(title: "写好 3 句核心定位", estimatedMinutes: 10),
                    MicroStep(title: "补充构建与权限说明", estimatedMinutes: 20)
                ],
                isSampleData: true
            ),
            FlowTask(
                title: "回复微信工作群消息 & 清理收件箱",
                category: .communication,
                priority: .normal,
                energyLevel: .light,
                rawEstimatedMinutes: 20,
                microSteps: [
                    MicroStep(title: "处理带 @ 我的未读消息", estimatedMinutes: 10),
                    MicroStep(title: "归档已处理邮件", estimatedMinutes: 10)
                ],
                isSampleData: true
            )
        ]

        tasks.removeAll { SampleDataCatalog.legacySampleTaskTitles.contains($0.title) && $0.isSampleData }
        tasks.append(contentsOf: demoTasks)

        let demoNote = MemoNote(
            title: "任务拆解灵感：先用子步骤启动",
            content: "把大任务拆成 5 分钟能开始的动作后，心理阻力明显降低。下午容易犯困，适合排杂务和沟通。",
            category: .idea,
            tags: ["效率", "FluxPace"],
            isSampleData: true
        )
        notes.removeAll { SampleDataCatalog.isSampleNote($0) }
        notes.insert(demoNote, at: 0)

        persistence.saveCompletions(completions)
        persistence.saveNotes(notes)
        persistence.saveTasks(tasks)
        rescheduleAll(fromNow: true, showFeedback: false)
        showBanner("已加载示例数据并排好今日日程", style: .success)
    }

    // MARK: - ManageBac DDL Sync & Multi-Day Academic Planning

    public var upcomingManageBacItems: [ManageBacItem] {
        let cutoff = Calendar.current.startOfDay(for: Date())
        return manageBacItems
            .filter { $0.dueDate >= cutoff }
            .sorted { $0.dueDate < $1.dueDate }
    }

    public func configureManageBacAutoSync() {
        manageBacSyncTimer?.invalidate()
        manageBacSyncTimer = nil

        guard preferences.manageBacAutoSyncEnabled,
              !preferences.manageBacICSURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let interval = TimeInterval(max(5, preferences.manageBacSyncIntervalMinutes) * 60)
        manageBacSyncTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.syncManageBacFromICS(silent: true)
            }
        }

        Task { @MainActor [weak self] in
            await self?.syncManageBacFromICS(silent: true)
        }
    }

    public func extractManageBacDDLsWithAI(
        pageText: String,
        pageURL: String?,
        screenshotPNG: Data?
    ) async -> ManageBacAIExtractionResult {
        isSyncingManageBac = true
        defer { isSyncingManageBac = false }

        let apiKey = keychain.loadAPIKey(for: preferences.aiProvider)
        return await aiService.extractManageBacDDLs(
            pageText: pageText,
            pageURL: pageURL,
            pageScreenshotPNG: screenshotPNG,
            preferences: preferences,
            apiKey: apiKey
        )
    }

    public func syncManageBacFromICS(silent: Bool = false) async {
        let urlString = preferences.manageBacICSURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty else {
            if !silent {
                showBanner("请先填写 iCal 链接，或点「从网页导入」登录获取", style: .warning)
            }
            return
        }

        isSyncingManageBac = true
        manageBacSyncError = nil
        defer { isSyncingManageBac = false }

        do {
            let fetched = try await manageBacService.fetchFromICSURL(urlString)
            preferences.manageBacLastSyncAt = Date()
            persistence.savePreferences(preferences)
            mergeManageBacItems(fetched, autoPlan: preferences.manageBacAutoPlanNewItems, sourceLabel: "ManageBac iCal")
        } catch {
            manageBacSyncError = error.localizedDescription
            if !silent {
                showBanner(error.localizedDescription, style: .warning)
            }
        }
    }

    public func importManageBacFromLocalICS(url: URL) {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let parsed = manageBacService.parseICSContent(content, source: .icsFeed)
            preferences.manageBacLastSyncAt = Date()
            persistence.savePreferences(preferences)
            mergeManageBacItems(parsed, autoPlan: preferences.manageBacAutoPlanNewItems, sourceLabel: "本地 .ics 文件")
        } catch {
            showBanner("读取 .ics 文件失败：\(error.localizedDescription)", style: .warning)
        }
    }

    public func mergeManageBacItems(
        _ incoming: [ManageBacItem],
        autoPlan: Bool,
        sourceLabel: String
    ) {
        var newOrUnplannedIDs: [UUID] = []

        for item in incoming {
            if let existingIdx = manageBacItems.firstIndex(where: { $0.externalUID == item.externalUID }) {
                manageBacItems[existingIdx].title = item.title
                manageBacItems[existingIdx].subject = item.subject
                manageBacItems[existingIdx].details = item.details
                manageBacItems[existingIdx].dueDate = item.dueDate
                manageBacItems[existingIdx].url = item.url ?? manageBacItems[existingIdx].url
                manageBacItems[existingIdx].lastSyncedAt = Date()
                if !manageBacItems[existingIdx].isPlanned && manageBacItems[existingIdx].workType != .generalEvent {
                    newOrUnplannedIDs.append(manageBacItems[existingIdx].id)
                }
            } else {
                manageBacItems.append(item)
                if item.workType != .generalEvent {
                    newOrUnplannedIDs.append(item.id)
                }
            }
        }

        manageBacItems.sort { $0.dueDate < $1.dueDate }
        persistence.saveManageBacItems(manageBacItems)

        if autoPlan && !newOrUnplannedIDs.isEmpty {
            var generatedCount = 0
            for id in newOrUnplannedIDs {
                generatedCount += generateTasksForManageBacItem(id: id)
            }
            if generatedCount > 0 {
                rescheduleAll(fromNow: true, showFeedback: false)
                showBanner("\(sourceLabel)同步完成：发现 \(incoming.count) 项 DDL，已生成 \(generatedCount) 个任务块", style: .success)
                return
            }
        }

        showBanner("\(sourceLabel)同步完成：共 \(incoming.count) 项 DDL", style: .success)
    }

    @discardableResult
    private func generateTasksForManageBacItem(id: UUID) -> Int {
        guard let idx = manageBacItems.firstIndex(where: { $0.id == id }) else { return 0 }
        let item = manageBacItems[idx]

        // Remove previous uncompleted tasks belonging to this ManageBac item if re-planning.
        if let oldGroup = item.plannedGroupID {
            for t in tasks where t.parentGroupID == oldGroup && t.status != .completed {
                if activeTaskID == t.id {
                    pauseFocus()
                    activeTaskID = nil
                }
                if let eventID = t.calendarEventID {
                    calendarService.removeEvent(identifier: eventID)
                }
            }
            tasks.removeAll { $0.parentGroupID == oldGroup && $0.status != .completed }
        }

        let generated = AcademicPlanner.generateTasks(for: item, calibration: calibration)
        guard !generated.isEmpty else {
            manageBacItems[idx].isPlanned = false
            manageBacItems[idx].plannedGroupID = nil
            persistence.saveManageBacItems(manageBacItems)
            return 0
        }

        let groupID = generated.first?.parentGroupID ?? UUID()
        manageBacItems[idx].isPlanned = true
        manageBacItems[idx].plannedGroupID = groupID
        tasks.append(contentsOf: generated)
        persistence.saveTasks(tasks)
        persistence.saveManageBacItems(manageBacItems)
        return generated.count
    }

    public func planManageBacItem(id: UUID) {
        let count = generateTasksForManageBacItem(id: id)
        if count > 0 {
            rescheduleAll(fromNow: true, showFeedback: false)
            showBanner("已生成 \(count) 个任务块", style: .success)
        } else {
            showBanner("该项类型为「日程」，未生成任务", style: .info)
        }
    }

    public func planAllUnplannedManageBacItems() {
        var total = 0
        for item in upcomingManageBacItems where !item.isPlanned && item.workType != .generalEvent {
            total += generateTasksForManageBacItem(id: item.id)
        }
        if total > 0 {
            rescheduleAll(fromNow: true, showFeedback: false)
            showBanner("已为待规划 DDL 生成 \(total) 个任务块", style: .success)
        } else {
            showBanner("所有有效 DDL 都已生成计划", style: .info)
        }
    }

    public func updateManageBacItemWorkType(id: UUID, workType: AcademicWorkType) {
        guard let idx = manageBacItems.firstIndex(where: { $0.id == id }) else { return }
        manageBacItems[idx].workType = workType
        persistence.saveManageBacItems(manageBacItems)
        if manageBacItems[idx].isPlanned {
            planManageBacItem(id: id)
        }
    }

    public func deleteManageBacItem(id: UUID) {
        guard let idx = manageBacItems.firstIndex(where: { $0.id == id }) else { return }
        if let groupID = manageBacItems[idx].plannedGroupID {
            tasks.removeAll { $0.parentGroupID == groupID && $0.status != .completed }
            persistence.saveTasks(tasks)
        }
        manageBacItems.remove(at: idx)
        persistence.saveManageBacItems(manageBacItems)
        rescheduleAll(fromNow: true, showFeedback: false)
    }

    public func loadSampleManageBacData() {
        let samples = ManageBacService.sampleIBItems()
        mergeManageBacItems(samples, autoPlan: true, sourceLabel: "ManageBac IB 示例")
    }

    public func scheduledTasks(forGroupID groupID: UUID?) -> [FlowTask] {
        guard let groupID else { return [] }
        return tasks
            .filter { $0.parentGroupID == groupID }
            .sorted { ($0.sessionIndex ?? 0) < ($1.sessionIndex ?? 0) }
    }

    public func upcomingDaysSchedule(days: Int = 14) -> [(date: Date, tasks: [FlowTask], externalBlocks: [CalendarBusyBlock], courses: [CourseSlot])] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var result: [(date: Date, tasks: [FlowTask], externalBlocks: [CalendarBusyBlock], courses: [CourseSlot])] = []

        for offset in 0..<days {
            guard let dayDate = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let dayTasks = tasks
                .filter {
                    ($0.status == .scheduled || $0.status == .inProgress)
                        && ($0.scheduledStart.map { cal.isDate($0, inSameDayAs: dayDate) } ?? false)
                }
                .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }

            let dayBusy = busyBlocks
                .filter { !$0.isAllDay && !$0.isFluxPaceManaged && cal.isDate($0.start, inSameDayAs: dayDate) }
                .sorted { $0.start < $1.start }

            let dayCourses = courses(on: dayDate)

            if offset <= 1 || !dayTasks.isEmpty || !dayBusy.isEmpty {
                result.append((dayDate, dayTasks, dayBusy, dayCourses))
            }
        }
        return result
    }

    // MARK: - Timetable, Non-Task Score Restore, Model Fetch & iCloud Sync

    public func courses(on date: Date) -> [CourseSlot] {
        let iso = CourseSlot.isoWeekday(for: date)
        return timetable
            .filter { $0.weekday == iso }
            .sorted { $0.startMinutesFromMidnight < $1.startMinutesFromMidnight }
    }

    public func restoreNonTaskManageBacItem(id: UUID, as type: AcademicWorkType) {
        updateManageBacItemWorkType(id: id, workType: type)
        planManageBacItem(id: id)
    }

    public func fetchAvailableAIModels(for draftPrefs: AppPreferences, apiKey: String?) async throws -> [String] {
        isFetchingModels = true
        defer { isFetchingModels = false }
        let models = try await aiService.fetchAvailableModels(preferences: draftPrefs, apiKey: apiKey)
        fetchedModels = models
        var updated = draftPrefs
        updated.cachedModels = models
        updatePreferences(updated)
        return models
    }

    public func extractTimetableWithAI(
        pageText: String,
        pageURL: String?,
        screenshotPNG: Data?
    ) async -> TimetableAIExtractionResult {
        isSyncingTimetable = true
        defer { isSyncingTimetable = false }

        let apiKey = keychain.loadAPIKey(for: preferences.aiProvider)
        return await aiService.extractTimetableFromWebpage(
            pageText: pageText,
            pageURL: pageURL,
            pageScreenshotPNG: screenshotPNG,
            preferences: preferences,
            apiKey: apiKey
        )
    }

    public func replaceTimetable(_ slots: [CourseSlot]) {
        timetable = slots.sorted {
            if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
            return $0.startMinutesFromMidnight < $1.startMinutesFromMidnight
        }
        persistence.saveTimetable(timetable)
        rescheduleAll(fromNow: true, showFeedback: false)
        showBanner("已更新课表（共 \(timetable.count) 节，含 \(timetable.filter(\.isStudyPeriod).count) 节自习），并重排今日任务", style: .success)
    }

    public func upsertCourseSlot(_ slot: CourseSlot) {
        if let idx = timetable.firstIndex(where: { $0.id == slot.id }) {
            timetable[idx] = slot
        } else {
            timetable.append(slot)
        }
        replaceTimetable(timetable)
    }

    public func deleteCourseSlot(id: UUID) {
        timetable.removeAll { $0.id == id }
        persistence.saveTimetable(timetable)
        rescheduleAll(fromNow: true, showFeedback: false)
    }

    public func toggleCourseStudyPeriod(id: UUID) {
        guard let idx = timetable.firstIndex(where: { $0.id == id }) else { return }
        timetable[idx].isStudyPeriod.toggle()
        persistence.saveTimetable(timetable)
        rescheduleAll(fromNow: true, showFeedback: false)
        let msg = timetable[idx].isStudyPeriod
            ? "已将「\(timetable[idx].name)」设为自习课（可用于写作业）并重排。"
            : "已将「\(timetable[idx].name)」设为正式课程（排期将自动避开）。"
        showBanner(msg, style: .info)
    }

    public func loadSampleTimetableData() {
        var samples: [CourseSlot] = []
        for day in 1...5 {
            samples.append(CourseSlot(name: "IB Math AA HL", weekday: day, startHour: 8, startMinute: 0, endHour: 8, endMinute: 45, location: "A302", isStudyPeriod: false, isSampleData: true))
            samples.append(CourseSlot(name: "IB Physics HL", weekday: day, startHour: 9, startMinute: 0, endHour: 9, endMinute: 45, location: "Lab 2", isStudyPeriod: false, isSampleData: true))
            if day == 2 || day == 4 {
                samples.append(CourseSlot(name: "自习课 Study Hall", weekday: day, startHour: 10, startMinute: 15, endHour: 11, endMinute: 0, location: "图书馆", isStudyPeriod: true, isSampleData: true))
            } else {
                samples.append(CourseSlot(name: "IB English A", weekday: day, startHour: 10, startMinute: 15, endHour: 11, endMinute: 0, location: "B204", isStudyPeriod: false, isSampleData: true))
            }
            samples.append(CourseSlot(name: "IB Chemistry / Economics", weekday: day, startHour: 14, startMinute: 0, endHour: 15, endMinute: 30, location: "A405", isStudyPeriod: false, isSampleData: true))
            samples.append(CourseSlot(name: "体育 / 社团活动", weekday: day, startHour: 16, startMinute: 0, endHour: 17, endMinute: 0, location: "体育馆", isStudyPeriod: false, isSampleData: true))
            samples.append(CourseSlot(name: "晚自习", weekday: day, startHour: 19, startMinute: 0, endHour: 21, endMinute: 30, location: "教室", isStudyPeriod: true, isSampleData: true))
        }
        replaceTimetable(samples)
    }

    public func toggleICloudSync(_ enabled: Bool) {
        do {
            let newDir = try persistence.setICloudSyncEnabled(enabled)
            isICloudSyncEnabled = persistence.isICloudSyncActive
            storageDirectoryPath = newDir.path
            reloadFromDisk()
            persistence.exportReadableScheduleSnapshot(tasks: tasks, timetable: timetable)
            showBanner(
                enabled ? "已开启 iCloud Drive 跨设备同步（目录：\(newDir.lastPathComponent)）" : "已切回本机共享存储目录",
                style: .success
            )
        } catch {
            isICloudSyncEnabled = persistence.isICloudSyncActive
            showBanner(error.localizedDescription, style: .warning)
        }
    }

    // MARK: - Knowledge Integrations (Reminders, Markdown Tasks, Daily Briefing)

    public func refreshRemindersState() {
        remindersAuthState = remindersService.authorizationState
        availableReminderLists = remindersAuthState.canReadAndWrite
            ? remindersService.listReminderLists()
            : []
    }

    public func requestRemindersPermission() async {
        let granted = await remindersService.requestAccess()
        refreshRemindersState()
        if granted {
            if !preferences.remindersSyncEnabled {
                preferences.remindersSyncEnabled = true
                preferences.updatedAt = Date()
                persistence.savePreferences(preferences)
            }
            await syncRemindersBidirectional(silent: false)
        } else {
            showBanner("还没开启提醒事项权限，请到「系统设置 > 隐私与安全性 > 提醒事项」允许 FluxPace", style: .warning)
        }
    }

    public func syncRemindersOnLaunchIfEnabled() async {
        refreshRemindersState()
        guard preferences.remindersSyncEnabled, remindersAuthState.canReadAndWrite else { return }
        await syncRemindersBidirectional(silent: true)
    }

    public func syncRemindersBidirectional(silent: Bool = false) async {
        guard !isSyncingReminders else { return }
        refreshRemindersState()
        if !remindersAuthState.canReadAndWrite {
            let granted = await remindersService.requestAccess()
            refreshRemindersState()
            if !granted {
                if !silent {
                    showBanner("还没开启提醒事项权限，请到「系统设置 > 隐私与安全性 > 提醒事项」允许 FluxPace", style: .warning)
                }
                return
            }
        }

        isSyncingReminders = true
        defer { isSyncingReminders = false }

        do {
            let result = try await remindersService.syncBidirectional(
                tasks: tasks,
                writeListName: preferences.remindersListName,
                ignoredListIDs: Set(preferences.ignoredReminderListIDs)
            )
            let now = Date()
            for completedID in result.pulledCompletedTaskIDs {
                if let idx = tasks.firstIndex(where: { $0.id == completedID }),
                   tasks[idx].status != .completed {
                    tasks[idx].status = .completed
                    tasks[idx].completedAt = now
                    tasks[idx].updatedAt = now
                    if let eventID = tasks[idx].calendarEventID {
                        calendarService.removeEvent(identifier: eventID)
                        tasks[idx].calendarEventID = nil
                    }
                }
            }
            for (taskID, remID) in result.updatedReminderIDs {
                if let idx = tasks.firstIndex(where: { $0.id == taskID }) {
                    tasks[idx].reminderID = remID
                    tasks[idx].updatedAt = now
                }
            }
            var addedCount = 0
            for imported in result.importedTasks where !tasks.contains(where: { $0.id == imported.id }) {
                tasks.insert(imported, at: 0)
                addedCount += 1
            }

            persistence.saveTasks(tasks)
            refreshRemindersState()
            if !result.importedTasks.isEmpty || !result.pulledCompletedTaskIDs.isEmpty {
                rescheduleAll(fromNow: true, showFeedback: false)
            }
            if !silent {
                showBanner(
                    "已同步 \(result.scannedListCount) 个提醒事项列表：拉回完成 \(result.pulledCompletedTaskIDs.count) 项，导入 \(addedCount) 项，推送 \(result.pushedCount) 项",
                    style: .success
                )
            }
        } catch {
            if !silent {
                showBanner("提醒事项同步失败：\(error.localizedDescription)", style: .warning)
            }
        }
    }

    public func syncMarkdownTasks(silent: Bool = false) {
        let completedIDs = MarkdownTaskSyncService.scanCompletedTaskIDs(inDirectory: preferences.notesDirectoryPath)
        let now = Date()
        var newlyCompleted = 0

        for id in completedIDs {
            if let idx = tasks.firstIndex(where: { $0.id == id }),
               tasks[idx].status != .completed && tasks[idx].status != .archived {
                tasks[idx].status = .completed
                tasks[idx].completedAt = now
                tasks[idx].updatedAt = now
                if let eventID = tasks[idx].calendarEventID {
                    calendarService.removeEvent(identifier: eventID)
                    tasks[idx].calendarEventID = nil
                }
                newlyCompleted += 1
            }
        }

        do {
            let url = try MarkdownTaskSyncService.exportTasks(tasks, toDirectory: preferences.notesDirectoryPath, now: now)
            persistence.saveTasks(tasks)
            if newlyCompleted > 0 {
                rescheduleAll(fromNow: true, showFeedback: false)
            }
            if !silent {
                showBanner(
                    newlyCompleted > 0
                        ? "已从 Markdown 回读完成 \(newlyCompleted) 项，并更新 \(url.lastPathComponent)。"
                        : "已更新 \(url.lastPathComponent) 至笔记目录。",
                    style: .success
                )
            }
        } catch {
            if !silent {
                showBanner("Markdown 任务同步失败：\(error.localizedDescription)", style: .warning)
            }
        }
    }

    public func generateTodayBriefing() -> DailyBriefing {
        DailyBriefingGenerator.generate(
            now: Date(),
            tasks: tasks,
            timetable: timetable,
            manageBacItems: manageBacItems,
            completions: completions,
            calibration: calibration
        )
    }

    public func exportTodayBriefingToNotes() {
        let briefing = generateTodayBriefing()
        do {
            let url = try DailyBriefingGenerator.exportBriefing(briefing, toDirectory: preferences.notesDirectoryPath)
            showBanner("今日简报已归档：\(url.lastPathComponent)", style: .success)
        } catch {
            showBanner("归档简报失败：\(error.localizedDescription)", style: .warning)
        }
    }

    public func reloadFromDisk() {
        loadInitialState()
        showBanner("已从存储目录刷新最新数据。", style: .info)
    }

    // MARK: - Onboarding & GitHub Updates

    public func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
        preferences.updatedAt = Date()
        persistence.savePreferences(preferences)
        showOnboardingSheet = false
    }

    public func reopenOnboarding() {
        refreshCalendarState()
        refreshRemindersState()
        showOnboardingSheet = true
    }

    public func dismissGettingStartedCard() {
        preferences.dismissedGettingStartedCard = true
        preferences.updatedAt = Date()
        persistence.savePreferences(preferences)
    }

    public func checkForUpdatesOnLaunchIfNeeded() async {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        if let lastCheck = preferences.lastUpdateCheckAt,
           Date().timeIntervalSince(lastCheck) < 24 * 3600 {
            return
        }
        await checkForUpdates(manual: false)
    }

    public func checkForUpdates(manual: Bool) async {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        updateErrorMessage = nil
        defer { isCheckingForUpdates = false }

        do {
            let outcome = try await updaterService.checkLatestRelease(
                currentVersionString: currentAppVersionString,
                edition: AppFlavor.edition,
                skippedVersion: preferences.skippedUpdateVersion,
                ignoreSkipped: manual
            )
            preferences.lastUpdateCheckAt = Date()
            persistence.savePreferences(preferences)

            switch outcome {
            case .updateAvailable(let update):
                availableUpdate = update
                showUpdateSheet = true
            case .skipped:
                if manual {
                    showBanner("当前已是最新或已跳过的版本", style: .info)
                }
            case .upToDate:
                if manual {
                    showBanner("你正在使用的是最新版本（\(currentAppVersionString)）", style: .success)
                }
            }
        } catch {
            if manual {
                showBanner("检查更新失败：\(error.localizedDescription)", style: .warning)
            }
        }
    }

    public func skipAvailableUpdate() {
        guard let update = availableUpdate else {
            showUpdateSheet = false
            return
        }
        preferences.skippedUpdateVersion = update.version.normalizedString
        preferences.updatedAt = Date()
        persistence.savePreferences(preferences)
        showUpdateSheet = false
        showBanner("已跳过 \(update.tagName)，下次将提醒更高版本", style: .info)
    }

    public func remindUpdateLater() {
        showUpdateSheet = false
    }

    public func resetSkippedUpdateVersion() {
        preferences.skippedUpdateVersion = nil
        preferences.updatedAt = Date()
        persistence.savePreferences(preferences)
        showBanner("已恢复全部新版本更新提醒", style: .info)
    }

    public func startInstallingAvailableUpdate() {
        guard let update = availableUpdate, !isDownloadingUpdate else { return }
        isDownloadingUpdate = true
        updateDownloadProgress = 0
        updateErrorMessage = nil

        updateDownloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await AppUpdateInstaller.downloadAndInstall(update: update) { [weak self] progress in
                    self?.updateDownloadProgress = progress
                }
                guard !Task.isCancelled else { return }
                self.isDownloadingUpdate = false
                switch outcome {
                case .readyToRelaunch:
                    self.showUpdateSheet = false
                    NSApp.terminate(nil)
                case .openedManualInstaller(let message):
                    self.showUpdateSheet = false
                    self.showBanner(message, style: .info)
                }
            } catch is CancellationError {
                self.isDownloadingUpdate = false
                self.updateDownloadProgress = 0
            } catch {
                self.isDownloadingUpdate = false
                self.updateErrorMessage = error.localizedDescription
            }
        }
    }

    public func cancelUpdateDownload() {
        updateDownloadTask?.cancel()
        updateDownloadTask = nil
        isDownloadingUpdate = false
        updateDownloadProgress = 0
    }

    // MARK: - Timer Loop

    private func startTimerLoop() {
        stopTimerLoop()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickTimer()
            }
        }
    }

    private func stopTimerLoop() {
        timer?.invalidate()
        timer = nil
        lastTickDate = nil
    }

    private func tickTimer() {
        if pomodoroState.isOnBreak {
            let now = Date()
            let delta = max(1, Int((lastTickDate.map { now.timeIntervalSince($0) } ?? 1.0).rounded()))
            lastTickDate = now
            let event = pomodoroState.advanceBreak(by: delta)
            if event == .breakFinished {
                stopTimerLoop()
                showBanner("休息结束，可以继续专注", style: .info)
                notifications.sendImmediateNotification(
                    title: "休息结束",
                    body: "现在可以回到任务继续专注",
                    enabled: preferences.notificationsEnabled
                )
            }
            return
        }
        guard isTimerRunning else { return }
        flushElapsedTime()
    }

    private func flushElapsedTime() {
        guard isTimerRunning,
              let activeTaskID,
              let idx = tasks.firstIndex(where: { $0.id == activeTaskID }) else { return }
        let now = Date()
        let delta = Int((lastTickDate.map { now.timeIntervalSince($0) } ?? 1.0).rounded())
        lastTickDate = now
        if delta > 0 {
            tasks[idx].actualFocusedSeconds += delta
            sessionElapsedSeconds += delta
            if tasks[idx].actualFocusedSeconds % 15 == 0 {
                persistence.saveTasks(tasks)
            }
            let event = pomodoroState.advanceFocus(
                by: delta,
                enabled: preferences.pomodoroBreakEnabled,
                focusMinutes: preferences.pomodoroFocusMinutes,
                breakMinutes: preferences.pomodoroBreakMinutes
            )
            if case .restRecommended(let focusedMinutes, let suggestedBreakMinutes) = event {
                notifications.sendImmediateNotification(
                    title: "该休息了",
                    body: "你已连续专注 \(focusedMinutes) 分钟，建议休息 \(suggestedBreakMinutes) 分钟",
                    enabled: preferences.notificationsEnabled
                )
            }
        }
    }

    private func saveAttachmentIfPresent(_ imageData: Data?) -> String? {
        guard let imageData else { return nil }
        return try? persistence.saveAttachmentImage(imageData)
    }

    public func showBanner(_ message: String, style: StatusBanner.Style) {
        let banner = StatusBanner(message: message, style: style)
        statusBanner = banner
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if self.statusBanner?.id == banner.id {
                self.statusBanner = nil
            }
        }
    }
}

public struct EarlyFinishPrompt: Identifiable, Sendable {
    public let id = UUID()
    public let completedTitle: String
    public let savedMinutes: Int
    public let suggestedAnchor: Date
    public let nextTaskTitle: String?
}

public struct StatusBanner: Identifiable, Sendable {
    public enum Style: Sendable {
        case info, success, warning
    }

    public let id = UUID()
    public let message: String
    public let style: Style
}

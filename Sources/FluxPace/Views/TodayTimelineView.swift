import FluxPaceCore
import SwiftUI

struct TodayTimelineView: View {
    enum ScheduleViewMode: String, CaseIterable {
        case today = "今日时间轴"
        case multiDay = "多日排期总览"
    }

    @Bindable var appState: AppState
    var onSelectTab: (DashboardTab) -> Void = { _ in }
    var onOpenQuickCapture: () -> Void = {}
    var onOpenSettings: () -> Void = {}

    @State private var viewMode: ScheduleViewMode = .today
    @State private var selectedTaskID: UUID?
    @State private var quickTitle: String = ""
    @State private var quickMinutes: Int = 30
    @State private var quickCategory: TaskCategory = .coding
    @State private var showClearCalendarAlert: Bool = false
    @State private var showDailyBriefing: Bool = false

    private let hourHeight: CGFloat = 84

    var body: some View {
        HSplitView {
            Group {
                switch viewMode {
                case .today:
                    timelineCanvas
                case .multiDay:
                    multiDayCanvas
                }
            }
            .frame(minWidth: 480)

            rightInspector
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
        }
        .navigationTitle(viewMode == .today ? "今日排期" : "多日排期总览")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $viewMode) {
                    ForEach(ScheduleViewMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showDailyBriefing = true
                } label: {
                    Label("每日简报", systemImage: "sun.horizon")
                }
                .help("查看今日课表、72 小时 DDL 与昨日耗时反馈")

                Button {
                    appState.rescheduleAll(fromNow: true, showFeedback: true)
                } label: {
                    Label("重排剩余任务", systemImage: "arrow.triangle.2.circlepath")
                }

                if !appState.calendarAuthState.canReadAndWrite {
                    Button {
                        Task { await appState.requestCalendarPermission() }
                    } label: {
                        Label("授权系统日历", systemImage: "calendar.badge.plus")
                    }
                } else {
                    Button(role: .destructive) {
                        showClearCalendarAlert = true
                    } label: {
                        Label("清空日历日程", systemImage: "calendar.badge.minus")
                    }
                    .help("删除 FluxPace 写入系统日历的任务和课表日程")
                }
            }
        }
        .alert("清空 FluxPace 写入的日历日程？", isPresented: $showClearCalendarAlert) {
            Button("取消", role: .cancel) {}
            Button("清空日程", role: .destructive) {
                appState.clearAllCalendarWrites()
            }
        } message: {
            Text("只删除 FluxPace 同步的任务和课表日程，不会影响你的其他日历。删除后可通过「重排剩余任务」重新写入。")
        }
        .sheet(isPresented: $showDailyBriefing) {
            DailyBriefingSheet(appState: appState)
        }
    }

    private var multiDayCanvas: some View {
        let days = appState.upcomingDaysSchedule(days: 14)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("未来 14 天分散排期总览")
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Text("共 \(appState.scheduledAllUpcomingTasks.count) 个已排时间块")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                ForEach(days, id: \.date) { dayEntry in
                    let isToday = Calendar.current.isDateInToday(dayEntry.date)
                    let totalMinutes = dayEntry.tasks.map(\.activePlannedMinutes).reduce(0, +)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(FlowFormatters.monthDay.string(from: dayEntry.date))
                                .font(.subheadline.weight(.semibold))
                            if isToday {
                                Text("今天")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                            Spacer()
                            Text("计划专注 \(FlowFormatters.durationBadge(minutes: totalMinutes))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        if dayEntry.tasks.isEmpty && dayEntry.externalBlocks.isEmpty && dayEntry.courses.isEmpty {
                            Text("空闲整天，可随时接纳新任务")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 4)
                        } else {
                            if !dayEntry.courses.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(dayEntry.courses) { course in
                                            HStack(spacing: 4) {
                                                Text(course.timeRangeString)
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                Text(course.name)
                                                    .font(.caption2.weight(.medium))
                                                if course.isStudyPeriod {
                                                    Text("自习")
                                                        .font(.system(size: 9, weight: .semibold))
                                                        .foregroundStyle(.green)
                                                }
                                            }
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background((course.isStudyPeriod ? Color.green : Color.secondary).opacity(0.1), in: Capsule())
                                        }
                                    }
                                }
                            }
                            ForEach(dayEntry.externalBlocks) { block in
                                HStack(spacing: 8) {
                                    Text("\(FlowFormatters.timeOnly.string(from: block.start))–\(FlowFormatters.timeOnly.string(from: block.end))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 84, alignment: .leading)
                                    Text(block.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(block.calendarTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }

                            ForEach(dayEntry.tasks) { task in
                                Button {
                                    selectedTaskID = task.id
                                } label: {
                                    HStack(spacing: 8) {
                                        if let start = task.scheduledStart, let end = task.scheduledEnd {
                                            Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                                .frame(width: 84, alignment: .leading)
                                        }
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(task.category.tintColor)
                                            .frame(width: 4, height: 18)
                                        Text(task.title)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if let idx = task.sessionIndex, let total = task.totalSessions, total > 1 {
                                            Text("\(task.academicWorkType == .examOrQuiz ? "复习" : "阶段") \(idx)/\(total)")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background((task.academicWorkType?.tintColor ?? .purple).opacity(0.14), in: Capsule())
                                                .foregroundStyle(task.academicWorkType?.tintColor ?? .purple)
                                        }
                                        Text("\(task.activePlannedMinutes)m")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        task.category.tintColor.opacity(selectedTaskID == task.id ? 0.2 : 0.1),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .fluxContentCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .fluxScrollEdgeSoft()
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.28))
    }

    private var timelineCanvas: some View {
        let cal = Calendar.current
        let today = Date()
        let todayStart = cal.startOfDay(for: today)
        let todayCourses = appState.courses(on: today)
        let studyCourses = todayCourses.filter {
            $0.isStudyPeriod && $0.durationMinutes > SchedulingEngine.minimumSchedulableStudyPeriodMinutes
        }
        let bounds = computeHourBounds(
            today: today,
            todayCourses: todayCourses,
            externalBlocks: todayExternalBlocks,
            scheduledTasks: appState.scheduledTodayTasks,
            calendar: cal
        )
        let startHour = bounds.startHour
        let endHour = bounds.endHour
        let totalHours = endHour - startHour
        let gridStartDate = cal.date(byAdding: .hour, value: startHour, to: todayStart) ?? todayStart
        let gridEndDate = cal.date(byAdding: .hour, value: endHour, to: todayStart) ?? todayStart.addingTimeInterval(TimeInterval(endHour * 3600))

        let foregroundEntries = buildForegroundEntries(
            today: today,
            formalCourses: todayCourses.filter { !$0.isStudyPeriod },
            externalBlocks: todayExternalBlocks,
            scheduledTasks: appState.scheduledTodayTasks,
            gridStartDate: gridStartDate,
            gridEndDate: gridEndDate,
            calendar: cal
        )
        let placements = Dictionary(
            uniqueKeysWithValues: TimelineLayoutEngine.assignColumns(
                foregroundEntries.map {
                    TimelineLayoutInput(
                        id: $0.id,
                        startY: Double($0.y),
                        endY: Double($0.y + $0.height + 2)
                    )
                }
            ).map { ($0.id, $0) }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(FlowFormatters.monthDay.string(from: today))
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Text(
                        appState.preferences.useCustomStudyWindows
                            ? "按作业可用时段 + 晚自习/自习课智能排期"
                            : "工作时段 \(String(format: "%02d:%02d", appState.preferences.workStartHour, appState.preferences.workStartMinute))–\(String(format: "%02d:%02d", appState.preferences.workEndHour, appState.preferences.workEndMinute))"
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if !appState.preferences.dismissedGettingStartedCard && appState.tasks.isEmpty {
                    gettingStartedCard
                        .padding(.horizontal, 16)
                }

                if !studyCourses.isEmpty {
                    studyZonesPillBar(studyCourses)
                        .padding(.horizontal, 16)
                }

                ZStack(alignment: .topLeading) {
                    // 1. Hour grid lines
                    VStack(spacing: 0) {
                        ForEach(startHour..<endHour, id: \.self) { hour in
                            HStack(alignment: .top, spacing: 8) {
                                Text(String(format: "%02d:00", hour))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                                    .offset(y: -6)

                                VStack(spacing: 0) {
                                    Divider()
                                    Spacer()
                                }
                            }
                            .frame(height: hourHeight)
                        }
                    }

                    // 2. Non-interactive background bands (lunch break & study periods)
                    if !appState.preferences.useCustomStudyWindows && appState.preferences.breakEnabled {
                        breakBand(startHour: startHour)
                            .allowsHitTesting(false)
                    }

                    ForEach(studyCourses) { course in
                        studyPeriodBackgroundBand(
                            course,
                            today: today,
                            gridStartDate: gridStartDate,
                            gridEndDate: gridEndDate,
                            foregroundEntries: foregroundEntries,
                            calendar: cal
                        )
                    }

                    // 3. Foreground non-overlapping cards lane
                    GeometryReader { geo in
                        let laneWidth = max(120, geo.size.width)
                        let gutter: CGFloat = 4
                        ZStack(alignment: .topLeading) {
                            ForEach(foregroundEntries) { entry in
                                if let placement = placements[entry.id] {
                                    let colCount = CGFloat(max(1, placement.columnCount))
                                    let colWidth = max(48, (laneWidth - gutter * (colCount - 1)) / colCount)
                                    let xOffset = CGFloat(placement.column) * (colWidth + gutter)
                                    foregroundCardView(entry, width: colWidth)
                                        .frame(width: colWidth, height: entry.height, alignment: .topLeading)
                                        .clipped()
                                        .offset(x: xOffset, y: entry.y)
                                }
                            }
                        }
                    }
                    .padding(.leading, 58)
                    .padding(.trailing, 8)
                    .frame(height: CGFloat(totalHours) * hourHeight)

                    // 4. Current time indicator
                    currentTimeLine(gridStartHour: startHour, gridEndHour: endHour)
                        .allowsHitTesting(false)
                }
                .frame(height: CGFloat(totalHours) * hourHeight + 16)
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
        .fluxScrollEdgeSoft()
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.28))
    }

    private var gettingStartedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("起步清单 · 30 秒开启排期")
                        .font(.subheadline.weight(.semibold))
                    Text("完成下面几步，FluxPace 就能避开课表与日程为你自动排好作业")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("打开新手引导") {
                    appState.reopenOnboarding()
                }
                .fluxGlassButton(prominent: false)
                .controlSize(.small)

                Button("不再显示") {
                    appState.dismissGettingStartedCard()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                gettingStartedChip(
                    title: "日历与提醒",
                    done: appState.calendarAuthState.canReadAndWrite || appState.remindersAuthState.canReadAndWrite,
                    action: onOpenSettings
                )
                gettingStartedChip(
                    title: AppFlavor.edition == .campus ? "导入课表 / DDL" : "设置专注时段",
                    done: !appState.timetable.isEmpty || !appState.manageBacItems.isEmpty,
                    action: {
                        onSelectTab(AppFlavor.edition == .campus ? .timetable : .today)
                    }
                )
                gettingStartedChip(
                    title: "接入 DeepSeek AI",
                    done: appState.hasConfiguredAIKey && appState.preferences.aiProvider != .offlineOnly,
                    action: onOpenSettings
                )
                gettingStartedChip(
                    title: "按 \(appState.preferences.hotKeyPreset.displayName) 记第 1 条",
                    done: !appState.tasks.isEmpty,
                    action: onOpenQuickCapture
                )
            }
        }
        .padding(12)
        .fluxContentCard(cornerRadius: 14, highlightColor: .accentColor)
    }

    private func gettingStartedChip(title: String, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .green : .secondary)
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func studyZonesPillBar(_ studyCourses: [CourseSlot]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Label("今日自习·可写作业时段", systemImage: "book.pages")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                ForEach(studyCourses) { course in
                    Text("\(course.name) \(course.timeRangeString)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.11), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
                }
            }
        }
    }

    private func computeHourBounds(
        today: Date,
        todayCourses: [CourseSlot],
        externalBlocks: [CalendarBusyBlock],
        scheduledTasks: [FlowTask],
        calendar: Calendar
    ) -> (startHour: Int, endHour: Int) {
        var minStart = appState.preferences.workStartHour
        var maxEnd = appState.preferences.workEndHour + (appState.preferences.workEndMinute > 0 ? 1 : 0)

        if appState.preferences.useCustomStudyWindows {
            let weekday = CourseSlot.isoWeekday(for: today, calendar: calendar)
            for win in appState.preferences.studyWindows where win.isEnabled && win.weekdays.contains(weekday) {
                minStart = min(minStart, win.startHour)
                maxEnd = max(maxEnd, win.endHour + (win.endMinute > 0 ? 1 : 0))
            }
        }

        for course in todayCourses {
            minStart = min(minStart, course.startHour)
            maxEnd = max(maxEnd, course.endHour + (course.endMinute > 0 ? 1 : 0))
        }

        for block in externalBlocks {
            minStart = min(minStart, calendar.component(.hour, from: block.start))
            let endHour = calendar.component(.hour, from: block.end)
            let endMin = calendar.component(.minute, from: block.end)
            let spanDay = calendar.isDate(block.start, inSameDayAs: block.end)
            maxEnd = max(maxEnd, spanDay ? (endHour + (endMin > 0 ? 1 : 0)) : 24)
        }

        for task in scheduledTasks {
            if let s = task.scheduledStart {
                minStart = min(minStart, calendar.component(.hour, from: s))
            }
            if let e = task.scheduledEnd {
                let endHour = calendar.component(.hour, from: e)
                let endMin = calendar.component(.minute, from: e)
                maxEnd = max(maxEnd, endHour + (endMin > 0 ? 1 : 0))
            }
        }

        let clampedStart = max(0, min(22, minStart))
        let clampedEnd = min(24, max(clampedStart + 1, maxEnd))
        return (clampedStart, clampedEnd)
    }

    private func buildForegroundEntries(
        today: Date,
        formalCourses: [CourseSlot],
        externalBlocks: [CalendarBusyBlock],
        scheduledTasks: [FlowTask],
        gridStartDate: Date,
        gridEndDate: Date,
        calendar: Calendar
    ) -> [ForegroundTimelineEntry] {
        var entries: [ForegroundTimelineEntry] = []

        for course in formalCourses {
            if let start = calendar.date(bySettingHour: course.startHour, minute: course.startMinute, second: 0, of: today),
               let end = calendar.date(bySettingHour: course.endHour, minute: course.endMinute, second: 0, of: today),
               let rect = blockGeometry(start: start, end: end, gridStartDate: gridStartDate, gridEndDate: gridEndDate) {
                entries.append(
                    ForegroundTimelineEntry(
                        id: "course-\(course.id.uuidString)",
                        start: start,
                        end: end,
                        y: rect.y,
                        height: rect.height,
                        kind: .formalCourse(course)
                    )
                )
            }
        }

        for block in externalBlocks {
            if let rect = blockGeometry(start: block.start, end: block.end, gridStartDate: gridStartDate, gridEndDate: gridEndDate) {
                entries.append(
                    ForegroundTimelineEntry(
                        id: "ext-\(block.id)",
                        start: block.start,
                        end: block.end,
                        y: rect.y,
                        height: rect.height,
                        kind: .externalBlock(block)
                    )
                )
            }
        }

        for task in scheduledTasks {
            if let start = task.scheduledStart,
               let end = task.scheduledEnd,
               let rect = blockGeometry(start: start, end: end, gridStartDate: gridStartDate, gridEndDate: gridEndDate) {
                entries.append(
                    ForegroundTimelineEntry(
                        id: "task-\(task.id.uuidString)",
                        start: start,
                        end: end,
                        y: rect.y,
                        height: rect.height,
                        kind: .scheduledTask(task)
                    )
                )
            }
        }

        return entries
    }

    @ViewBuilder
    private func studyPeriodBackgroundBand(
        _ course: CourseSlot,
        today: Date,
        gridStartDate: Date,
        gridEndDate: Date,
        foregroundEntries: [ForegroundTimelineEntry],
        calendar: Calendar
    ) -> some View {
        if let start = calendar.date(bySettingHour: course.startHour, minute: course.startMinute, second: 0, of: today),
           let end = calendar.date(bySettingHour: course.endHour, minute: course.endMinute, second: 0, of: today),
           let rect = blockGeometry(start: start, end: end, gridStartDate: gridStartDate, gridEndDate: gridEndDate) {
            let bandTop = rect.y
            let bandBottom = rect.y + rect.height
            let topIntersects = foregroundEntries.contains { $0.y < min(bandTop + 24, bandBottom) && ($0.y + $0.height) > bandTop }
            let bottomIntersects = foregroundEntries.contains { $0.y < bandBottom && ($0.y + $0.height) > max(bandTop, bandBottom - 24) }
            let badgeAlignment: Alignment? = {
                guard rect.height >= 26 else { return nil }
                if !topIntersects { return .topTrailing }
                if !bottomIntersects { return .bottomTrailing }
                return nil
            }()

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.green.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.green.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                )
                .overlay(alignment: badgeAlignment ?? .topTrailing) {
                    if badgeAlignment != nil {
                        Text("\(course.name) · 可写作业")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.green.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                    }
                }
                .padding(.leading, 58)
                .padding(.trailing, 8)
                .frame(height: rect.height)
                .offset(y: rect.y)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func foregroundCardView(_ entry: ForegroundTimelineEntry, width: CGFloat) -> some View {
        switch entry.kind {
        case let .formalCourse(course):
            formalCourseCard(course, start: entry.start, end: entry.end, height: entry.height, width: width)
        case let .externalBlock(block):
            externalBlockCard(block, height: entry.height)
        case let .scheduledTask(task):
            scheduledTaskCard(task, start: entry.start, end: entry.end, height: entry.height, width: width)
        }
    }

    private func formalCourseCard(_ course: CourseSlot, start: Date, end: Date, height: CGFloat, width: CGFloat) -> some View {
        let isCompact = height < 36
        return HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.indigo.opacity(0.55))
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(course.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if isCompact && width > 150 {
                        Spacer()
                        Text(course.timeRangeString)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                if !isCompact {
                    Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))\(course.location.isEmpty ? "" : " · \(course.location)")")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, isCompact ? 3 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.indigo.opacity(0.09))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.indigo.opacity(0.24), lineWidth: 1)
        )
    }

    private var todayExternalBlocks: [CalendarBusyBlock] {
        let cal = Calendar.current
        return appState.busyBlocks.filter {
            !$0.isAllDay && !$0.isFluxPaceManaged && cal.isDateInToday($0.start)
        }
    }

    @ViewBuilder
    private func breakBand(startHour: Int) -> some View {
        let prefs = appState.preferences
        let startMins = (prefs.breakStartHour - startHour) * 60 + prefs.breakStartMinute
        let endMins = (prefs.breakEndHour - startHour) * 60 + prefs.breakEndMinute
        if endMins > startMins && endMins > 0 {
            let y = CGFloat(max(0, startMins)) / 60.0 * hourHeight
            let h = CGFloat(endMins - max(0, startMins)) / 60.0 * hourHeight
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
                .overlay(alignment: .topLeading) {
                    Text("午休 / 缓冲时段")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .padding(.leading, 58)
                .padding(.trailing, 8)
                .frame(height: max(18, h))
                .offset(y: y)
        }
    }

    private func externalBlockCard(_ block: CalendarBusyBlock, height: CGFloat) -> some View {
        let isCompact = height < 36
        return VStack(alignment: .leading, spacing: 2) {
            Text(block.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !isCompact {
                Text("\(FlowFormatters.timeOnly.string(from: block.start))–\(FlowFormatters.timeOnly.string(from: block.end)) · \(block.calendarTitle)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, isCompact ? 3 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.26), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
    }

    private func scheduledTaskCard(_ task: FlowTask, start: Date, end: Date, height: CGFloat, width: CGFloat) -> some View {
        let isSelected = selectedTaskID == task.id || appState.activeTaskID == task.id
        let isCompact = height < 36
        return Button {
            selectedTaskID = task.id
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(task.category.tintColor)
                    .frame(width: 4)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(task.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if task.status == .inProgress && width > 140 {
                            Label("进行中", systemImage: "waveform")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        Text("\(task.activePlannedMinutes)m")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if !isCompact {
                        Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))\(task.scheduleReason.map { " · \($0)" } ?? "")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, isCompact ? 3 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(task.category.tintColor.opacity(isSelected ? 0.24 : 0.14))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? task.category.tintColor : task.category.tintColor.opacity(0.38), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func currentTimeLine(gridStartHour: Int, gridEndHour: Int) -> some View {
        let cal = Calendar.current
        let now = Date()
        let h = cal.component(.hour, from: now)
        let m = cal.component(.minute, from: now)
        if h >= gridStartHour && h < gridEndHour {
            let mins = (h - gridStartHour) * 60 + m
            let y = CGFloat(mins) / 60.0 * hourHeight
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 7, height: 7)
                Rectangle()
                    .fill(Color.red.opacity(0.75))
                    .frame(height: 1.5)
            }
            .padding(.leading, 48)
            .offset(y: y - 3.5)
        }
    }

    private func blockGeometry(
        start: Date,
        end: Date,
        gridStartDate: Date,
        gridEndDate: Date
    ) -> (y: CGFloat, height: CGFloat)? {
        let clampedStart = max(start, gridStartDate)
        let clampedEnd = min(end, gridEndDate)
        guard clampedEnd > clampedStart else { return nil }
        let startMins = clampedStart.timeIntervalSince(gridStartDate) / 60.0
        let durationMins = clampedEnd.timeIntervalSince(clampedStart) / 60.0
        let y = CGFloat(startMins) / 60.0 * hourHeight
        let rawHeight = CGFloat(durationMins) / 60.0 * hourHeight
        let height = max(20, rawHeight - 2)
        return (y, height)
    }

    // MARK: - Right Inspector

    private var rightInspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                quickAddBox

                if let inspected = inspectedTask {
                    taskDetailCard(inspected)
                }

                unscheduledQueueSection
            }
            .padding(14)
        }
        .fluxScrollEdgeSoft()
        .background(.ultraThinMaterial.opacity(0.45))
    }

    private var inspectedTask: FlowTask? {
        if let selectedTaskID, let found = appState.tasks.first(where: { $0.id == selectedTaskID }) {
            return found
        }
        return appState.focusCandidateTask
    }

    private var quickAddBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("输入任务名称，回车自动排期", text: $quickTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitQuickAdd()
                }

            HStack(spacing: 8) {
                Picker("", selection: $quickCategory) {
                    ForEach(TaskCategory.allCases) { cat in
                        Text(cat.displayName).tag(cat)
                    }
                }
                .labelsHidden()
                .frame(width: 90)

                Stepper(value: $quickMinutes, in: 10...180, step: 5) {
                    Text("\(quickMinutes)m")
                        .font(.caption.monospacedDigit())
                }

                Spacer()

                Button("添加") {
                    submitQuickAdd()
                }
                .fluxGlassButton(prominent: true)
                .controlSize(.small)
                .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .fluxContentCard(cornerRadius: 16)
    }

    private func submitQuickAdd() {
        appState.addQuickTask(title: quickTitle, category: quickCategory, rawMinutes: quickMinutes, autoSchedule: true)
        quickTitle = ""
    }

    private func taskDetailCard(_ task: FlowTask) -> some View {
        let isActive = appState.activeTaskID == task.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(task.category.displayName, systemImage: task.category.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(task.category.tintColor)
                Spacer()
                Text("原始 \(task.rawEstimatedMinutes)m · 校准 \(task.calibratedMinutes)m")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(task.title)
                .font(.headline)

            if !task.notes.isEmpty {
                Text(task.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !task.microSteps.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("子步骤")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(task.microSteps) { step in
                        Button {
                            appState.toggleMicroStep(taskID: task.id, stepID: step.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(step.isDone ? Color.green : Color.secondary)
                                Text(step.title)
                                    .font(.caption)
                                    .strikethrough(step.isDone)
                                    .foregroundStyle(step.isDone ? .secondary : .primary)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            FluxGlassGroup(spacing: 6) {
                HStack(spacing: 6) {
                    if isActive && appState.isTimerRunning {
                        Button("暂停") { appState.pauseFocus() }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                    } else {
                        Button("开始专注") { appState.startFocus(taskID: task.id) }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                    }

                    Button("完成") { appState.completeTask(taskID: task.id) }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)

                    Button("+15m") { appState.extendTask(taskID: task.id, byMinutes: 15) }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)

                    Button("稍后再做") { appState.snoozeAndReschedule(taskID: task.id) }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                }
            }
        }
        .padding(14)
        .fluxContentCard(cornerRadius: 16, highlightColor: isActive ? Color.accentColor : nil)
    }

    private var unscheduledQueueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("待排期 (\(appState.unscheduledTasks.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.unscheduledTasks.isEmpty {
                    Button("自动排期") {
                        appState.rescheduleAll(fromNow: true, showFeedback: true)
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }

            if !appState.unscheduledTasks.isEmpty {
                ForEach(appState.unscheduledTasks) { task in
                    HStack {
                        Circle()
                            .fill(task.category.tintColor)
                            .frame(width: 7, height: 7)
                        Text(task.title)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Text("\(task.calibratedMinutes)m")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onTapGesture {
                        selectedTaskID = task.id
                    }
                }
            }
        }
    }
}

private struct ForegroundTimelineEntry: Identifiable {
    enum Kind {
        case formalCourse(CourseSlot)
        case externalBlock(CalendarBusyBlock)
        case scheduledTask(FlowTask)
    }

    let id: String
    let start: Date
    let end: Date
    let y: CGFloat
    let height: CGFloat
    let kind: Kind
}

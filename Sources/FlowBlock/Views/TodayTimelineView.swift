import FlowBlockCore
import SwiftUI

struct TodayTimelineView: View {
    enum ScheduleViewMode: String, CaseIterable {
        case today = "今日时间轴"
        case multiDay = "多日排期总览"
    }

    @Bindable var appState: AppState
    @State private var viewMode: ScheduleViewMode = .today
    @State private var selectedTaskID: UUID?
    @State private var quickTitle: String = ""
    @State private var quickMinutes: Int = 30
    @State private var quickCategory: TaskCategory = .coding

    private let hourHeight: CGFloat = 58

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
                }
            }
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
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
    }

    private var timelineCanvas: some View {
        let startHour = appState.timetable.isEmpty
            ? max(0, min(22, appState.preferences.workStartHour))
            : min(7, appState.preferences.workStartHour)
        let endHour = appState.timetable.isEmpty
            ? max(startHour + 1, min(24, appState.preferences.workEndHour + (appState.preferences.workEndMinute > 0 ? 1 : 0)))
            : 23
        let totalHours = endHour - startHour

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(FlowFormatters.monthDay.string(from: Date()))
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

                ZStack(alignment: .topLeading) {
                    // Hour grid lines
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

                    // Lunch break band (when legacy mode)
                    if !appState.preferences.useCustomStudyWindows && appState.preferences.breakEnabled {
                        breakBand(startHour: startHour)
                    }

                    // Today's timetable courses & self-study periods
                    ForEach(appState.courses(on: Date())) { course in
                        timetableCourseBlock(course, gridStartHour: startHour)
                    }

                    // Calendar busy blocks (non-FlowBlock)
                    ForEach(todayExternalBlocks) { block in
                        externalBlockView(block, gridStartHour: startHour)
                    }

                    // Scheduled FlowBlock tasks
                    ForEach(appState.scheduledTodayTasks) { task in
                        scheduledTaskBlock(task, gridStartHour: startHour)
                    }

                    // Current time indicator
                    currentTimeLine(gridStartHour: startHour, gridEndHour: endHour)
                }
                .frame(height: CGFloat(totalHours) * hourHeight + 16)
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
    }

    @ViewBuilder
    private func timetableCourseBlock(_ course: CourseSlot, gridStartHour: Int) -> some View {
        let cal = Calendar.current
        let today = Date()
        if let start = cal.date(bySettingHour: course.startHour, minute: course.startMinute, second: 0, of: today),
           let end = cal.date(bySettingHour: course.endHour, minute: course.endMinute, second: 0, of: today),
           let rect = blockGeometry(start: start, end: end, gridStartHour: gridStartHour) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(course.isStudyPeriod ? Color.green.opacity(0.65) : Color.secondary.opacity(0.4))
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(course.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(course.isStudyPeriod ? .green : .secondary)
                            .lineLimit(1)
                        if course.isStudyPeriod {
                            Text("可写作业")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    if rect.height >= 36 {
                        Text("\(course.timeRangeString)\(course.location.isEmpty ? "" : " · \(course.location)")")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: rect.height, maxHeight: rect.height, alignment: .topLeading)
            .background(
                (course.isStudyPeriod ? Color.green : Color.secondary).opacity(course.isStudyPeriod ? 0.08 : 0.09),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .padding(.leading, 58)
            .padding(.trailing, 8)
            .offset(y: rect.y)
        }
    }

    private var todayExternalBlocks: [CalendarBusyBlock] {
        let cal = Calendar.current
        return appState.busyBlocks.filter {
            !$0.isAllDay && !$0.isFlowBlockManaged && cal.isDateInToday($0.start)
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
                .padding(.leading, 56)
                .padding(.trailing, 8)
                .frame(height: max(18, h))
                .offset(y: y)
        }
    }

    @ViewBuilder
    private func externalBlockView(_ block: CalendarBusyBlock, gridStartHour: Int) -> some View {
        if let rect = blockGeometry(start: block.start, end: block.end, gridStartHour: gridStartHour) {
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(FlowFormatters.timeOnly.string(from: block.start))–\(FlowFormatters.timeOnly.string(from: block.end)) · \(block.calendarTitle)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: rect.height, maxHeight: rect.height, alignment: .topLeading)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .padding(.leading, 58)
            .padding(.trailing, 8)
            .offset(y: rect.y)
        }
    }

    @ViewBuilder
    private func scheduledTaskBlock(_ task: FlowTask, gridStartHour: Int) -> some View {
        if let start = task.scheduledStart,
           let end = task.scheduledEnd,
           let rect = blockGeometry(start: start, end: end, gridStartHour: gridStartHour) {
            let isSelected = selectedTaskID == task.id || appState.activeTaskID == task.id
            Button {
                selectedTaskID = task.id
            } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(task.category.tintColor)
                        .frame(width: 4)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(task.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            if task.status == .inProgress {
                                Label("进行中", systemImage: "waveform")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text("\(task.activePlannedMinutes)m")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if rect.height >= 42 {
                            Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))\(task.scheduleReason.map { " · \($0)" } ?? "")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: rect.height, maxHeight: rect.height, alignment: .topLeading)
                .background(task.category.tintColor.opacity(isSelected ? 0.22 : 0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isSelected ? task.category.tintColor : task.category.tintColor.opacity(0.35), lineWidth: isSelected ? 1.5 : 1)
                )
            }
            .buttonStyle(.plain)
            .padding(.leading, 58)
            .padding(.trailing, 8)
            .offset(y: rect.y)
        }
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

    private func blockGeometry(start: Date, end: Date, gridStartHour: Int) -> (y: CGFloat, height: CGFloat)? {
        let cal = Calendar.current
        let startH = cal.component(.hour, from: start)
        let startM = cal.component(.minute, from: start)
        let startOffsetMins = (startH - gridStartHour) * 60 + startM
        let durationMins = max(15, Int(end.timeIntervalSince(start) / 60))
        guard startOffsetMins + durationMins > 0 else { return nil }
        let clampedStart = max(0, startOffsetMins)
        let y = CGFloat(clampedStart) / 60.0 * hourHeight
        let height = max(26, CGFloat(durationMins) / 60.0 * hourHeight)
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
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var inspectedTask: FlowTask? {
        if let selectedTaskID, let found = appState.tasks.first(where: { $0.id == selectedTaskID }) {
            return found
        }
        return appState.focusCandidateTask
    }

    private var quickAddBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快速加入并排期")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField("输入任务名称，回车自动排期...", text: $quickTitle)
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

                Button("排期") {
                    submitQuickAdd()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                    Text("防拖延微步骤")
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

            HStack(spacing: 8) {
                if isActive && appState.isTimerRunning {
                    Button("暂停") { appState.pauseFocus() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else {
                    Button("开始专注") { appState.startFocus(taskID: task.id) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }

                Button("完成") { appState.completeTask(taskID: task.id) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button("+15m") { appState.extendTask(taskID: task.id, byMinutes: 15) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button("重排") { appState.snoozeAndReschedule(taskID: task.id) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var unscheduledQueueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("待排期队列 (\(appState.unscheduledTasks.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.unscheduledTasks.isEmpty {
                    Button("一键排期") {
                        appState.rescheduleAll(fromNow: true, showFeedback: true)
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }

            if appState.unscheduledTasks.isEmpty {
                Text("所有待办都已分配时间块。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 8)
            } else {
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

import AppKit
import FluxPaceCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    let onOpenQuickCapture: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            headerBar
            focusCockpitCard
            if let banner = appState.statusBanner {
                bannerPill(banner)
            }
            todayTimelineSection
            footerBar
                .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 396)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .foregroundStyle(.tint)
            Text("FluxPace")
                .font(.headline)

            calendarPill

            Spacer()

            FluxGlassGroup(spacing: 4) {
                HStack(spacing: 4) {
                    Button {
                        onOpenQuickCapture()
                    } label: {
                        Image(systemName: "bolt.fill")
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                    .accessibilityLabel("快速捕获")
                    .help("快速捕获 (\(appState.preferences.hotKeyPreset.displayName))")

                    Button {
                        appState.rescheduleAll(fromNow: true, showFeedback: true)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                    .accessibilityLabel("重排今日剩余任务")
                    .help("重排今日剩余任务")

                    Button {
                        openDashboard()
                    } label: {
                        Image(systemName: "macwindow")
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                    .accessibilityLabel("打开主看板")
                    .help("打开主看板")

                    Button {
                        openSettingsWindow()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                    .accessibilityLabel("偏好设置")
                    .help("设置")
                }
            }
        }
    }

    @ViewBuilder
    private var calendarPill: some View {
        if appState.calendarAuthState.canReadAndWrite {
            Label("日历已联动", systemImage: "calendar.badge.checkmark")
                .font(.caption2)
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.green.opacity(0.12), in: Capsule())
        } else {
            Button {
                Task { await appState.requestCalendarPermission() }
            } label: {
                Label("接入日历", systemImage: "calendar.badge.plus")
                    .font(.caption2)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
    }

    // MARK: - Focus Cockpit

    @ViewBuilder
    private var focusCockpitCard: some View {
        if let candidate = appState.focusCandidateTask {
            let isActive = appState.activeTaskID == candidate.id
            let remaining = isActive
                ? appState.activeRemainingSeconds
                : candidate.activePlannedMinutes * 60 - candidate.actualFocusedSeconds

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(candidate.category.displayName, systemImage: candidate.category.symbolName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(candidate.category.tintColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(candidate.category.tintColor)

                    if let start = candidate.scheduledStart, let end = candidate.scheduledEnd {
                        Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(FlowFormatters.countdownString(remainingSeconds: remaining))
                        .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(remaining < 0 ? .orange : .primary)
                }

                Text(candidate.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)

                if !candidate.microSteps.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(candidate.microSteps.prefix(4)) { step in
                            Button {
                                appState.toggleMicroStep(taskID: candidate.id, stepID: step.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(step.isDone ? Color.green : Color.secondary)
                                        .font(.caption)
                                    Text(step.title)
                                        .font(.caption)
                                        .strikethrough(step.isDone)
                                        .foregroundStyle(step.isDone ? .secondary : .primary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                FluxGlassGroup(spacing: 6) {
                    HStack(spacing: 6) {
                        if isActive && appState.isTimerRunning {
                            Button {
                                appState.pauseFocus()
                            } label: {
                                Label("暂停", systemImage: "pause.fill")
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                        } else {
                            Button {
                                appState.startFocus(taskID: candidate.id)
                            } label: {
                                Label(isActive ? "继续" : "开始专注", systemImage: "play.fill")
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                        }

                        Button {
                            appState.completeTask(taskID: candidate.id)
                        } label: {
                            Label("完成", systemImage: "checkmark")
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)

                        Button("+15m") {
                            appState.extendTask(taskID: candidate.id, byMinutes: 15)
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)

                        Spacer()

                        Button {
                            appState.snoozeAndReschedule(taskID: candidate.id)
                        } label: {
                            Label("拖延重排", systemImage: "clock.arrow.2.circlepath")
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                        .help("不想现在做？自动顺延重排到后续空闲时段")
                    }
                }
            }
            .padding(14)
            .fluxContentCard(cornerRadius: 18, highlightColor: isActive ? Color.accentColor : nil)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("今日暂无排期任务")
                    .font(.subheadline.weight(.medium))
                Text("按 \(appState.preferences.hotKeyPreset.displayName) 随时速记或贴入截图，AI 自动拆解并排期。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                FluxGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("捕获新任务") {
                            onOpenQuickCapture()
                        }
                        .fluxGlassButton(prominent: true)
                        .controlSize(.small)

                        if appState.tasks.isEmpty && appState.completions.isEmpty {
                            Button("加载体验示例") {
                                appState.loadSampleDemoData()
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .fluxContentCard(cornerRadius: 18)
        }
    }

    private func bannerPill(_ banner: StatusBanner) -> some View {
        let color: Color = {
            switch banner.style {
            case .info: return .blue
            case .success: return .green
            case .warning: return .orange
            }
        }()

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(banner.message)
                .font(.caption)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Today's Timeline

    private var todayTimelineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("今日时间轴")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.unscheduledTasks.isEmpty {
                    Text("\(appState.unscheduledTasks.count) 个待排")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Text(String(format: "校准系数 %.2f×", appState.calibration.globalMultiplier))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            let items = buildTodayItems()
            if items.isEmpty {
                Text("今日日程清爽，可随时添加任务块。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(items) { item in
                            timelineRow(item)
                        }
                    }
                }
                .frame(height: min(196, max(46, CGFloat(items.count) * 44)))
            }
        }
    }

    private func timelineRow(_ item: TodayTimelineItem) -> some View {
        HStack(spacing: 8) {
            Text(FlowFormatters.timeOnly.string(from: item.start))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .leading)

            RoundedRectangle(cornerRadius: 2)
                .fill(item.isExternalBusy ? Color.secondary.opacity(0.45) : item.tint)
                .frame(width: 3, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.caption.weight(item.isExternalBusy ? .regular : .medium))
                    .foregroundStyle(item.isExternalBusy ? .secondary : .primary)
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let task = item.task {
                Button {
                    appState.startFocus(taskID: task.id)
                } label: {
                    Image(systemName: appState.activeTaskID == task.id ? "waveform" : "play.circle")
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("开始这个时间块")
                .help("开始这个时间块")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(item.isExternalBusy ? 0.025 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func buildTodayItems() -> [TodayTimelineItem] {
        let cal = Calendar.current
        var items: [TodayTimelineItem] = []

        for task in appState.scheduledTodayTasks {
            guard let start = task.scheduledStart, let end = task.scheduledEnd else { continue }
            let dur = max(10, Int(end.timeIntervalSince(start) / 60))
            items.append(TodayTimelineItem(
                id: "task-\(task.id.uuidString)",
                start: start,
                title: task.title,
                subtitle: "\(task.category.displayName) · \(dur)m\(task.scheduleReason.map { " · \($0)" } ?? "")",
                tint: task.category.tintColor,
                isExternalBusy: false,
                task: task
            ))
        }

        for block in appState.busyBlocks where !block.isAllDay && !block.isFluxPaceManaged && cal.isDateInToday(block.start) {
            let dur = max(1, Int(block.end.timeIntervalSince(block.start) / 60))
            items.append(TodayTimelineItem(
                id: "cal-\(block.id)",
                start: block.start,
                title: block.title,
                subtitle: "\(block.calendarTitle) · \(dur)m",
                tint: .secondary,
                isExternalBusy: true,
                task: nil
            ))
        }

        return items.sorted { $0.start < $1.start }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Button {
                openDashboard()
            } label: {
                Label("打开主看板", systemImage: "sidebar.left")
                    .font(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button("重排今日") {
                appState.rescheduleAll(fromNow: true, showFeedback: true)
            }
            .font(.caption)
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)

            Text("·")
                .foregroundStyle(.tertiary)

            Button("退出") {
                NSApplication.shared.terminate(nil)
            }
            .font(.caption)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    private func openDashboard() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "dashboard")
    }

    private func openSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "settings")
    }
}

private struct TodayTimelineItem: Identifiable {
    let id: String
    let start: Date
    let title: String
    let subtitle: String
    let tint: Color
    let isExternalBusy: Bool
    let task: FlowTask?
}

import AppKit
import FluxPaceCore
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case today = "日程排期"
    case managebac = "ManageBac DDL"
    case timetable = "课表与时段"
    case tasks = "任务池"
    case notes = "笔记"
    case insights = "自适应洞察"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .today: return "calendar.day.timeline.left"
        case .managebac: return "graduationcap.fill"
        case .timetable: return "tablecells"
        case .tasks: return "checklist"
        case .notes: return "note.text"
        case .insights: return "chart.bar.xaxis"
        }
    }
}

struct DashboardView: View {
    @Bindable var appState: AppState
    let onOpenQuickCapture: () -> Void
    @State private var selectedTab: DashboardTab = .today
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedTab) {
                Section("排期与学业") {
                    sidebarRow(for: .today)
                    sidebarRow(for: .managebac, badge: appState.upcomingManageBacItems.count)
                    sidebarRow(for: .timetable, badge: appState.timetable.count)
                }

                Section("任务与洞察") {
                    sidebarRow(for: .tasks)
                    sidebarRow(for: .notes)
                    sidebarRow(for: .insights)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 255)
            .safeAreaInset(edge: .bottom) {
                sidebarSyncFootnote
            }
        } detail: {
            Group {
                switch selectedTab {
                case .today:
                    TodayTimelineView(
                        appState: appState,
                        onSelectTab: { selectedTab = $0 },
                        onOpenQuickCapture: onOpenQuickCapture,
                        onOpenSettings: {
                            NSApp.activate(ignoringOtherApps: true)
                            openWindow(id: "settings")
                        }
                    )
                case .managebac:
                    ManageBacView(appState: appState)
                case .timetable:
                    TimetableView(appState: appState)
                case .tasks:
                    TasksView(appState: appState)
                case .notes:
                    NotesView(appState: appState)
                case .insights:
                    InsightsView(appState: appState)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .automatic) {
                    Button {
                        onOpenQuickCapture()
                    } label: {
                        Label("快速捕获", systemImage: "bolt.fill")
                    }
                    .help("快速捕获 (\(appState.preferences.hotKeyPreset.displayName))")

                    Button {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "settings")
                    } label: {
                        Label("偏好设置", systemImage: "gearshape")
                    }
                    .help("偏好设置 (⌘,)")
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if appState.pomodoroState.isOnBreak {
                        HStack(spacing: 10) {
                            Image(systemName: "cup.and.saucer.fill")
                                .foregroundStyle(.teal)
                            Text("休息中 · \(FlowFormatters.countdownString(remainingSeconds: appState.pomodoroState.breakRemainingSeconds))")
                                .font(.caption.weight(.medium).monospacedDigit())
                            Button("继续专注") {
                                appState.endPomodoroBreak(resumePreviousTask: true)
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                            Button("结束休息") {
                                appState.endPomodoroBreak(resumePreviousTask: false)
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .fluxGlassSurface(cornerRadius: 999)
                    } else if appState.pomodoroState.pendingBreakPrompt {
                        HStack(spacing: 10) {
                            Image(systemName: "cup.and.saucer")
                                .foregroundStyle(.orange)
                            Text("已连续专注 \(appState.preferences.pomodoroFocusMinutes) 分钟，要休息 \(appState.preferences.pomodoroBreakMinutes) 分钟吗？")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Button("开始休息") {
                                appState.startPomodoroBreak()
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                            Button("继续当前任务") {
                                appState.skipPomodoroBreak()
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .fluxGlassSurface(cornerRadius: 999)
                    }

                    if let prompt = appState.pendingEarlyFinishPrompt {
                        HStack(spacing: 10) {
                            Image(systemName: "forward.fill")
                                .foregroundStyle(.green)
                            Text("提前 \(prompt.savedMinutes) 分钟完成，要前移「\(prompt.nextTaskTitle ?? "后续任务")」吗？")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Button("前移任务") {
                                appState.pullForwardAfterEarlyFinish()
                            }
                            .fluxGlassButton(prominent: true)
                            .controlSize(.small)
                            Button("先休息") {
                                appState.dismissEarlyFinishPrompt()
                            }
                            .fluxGlassButton(prominent: false)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .fluxGlassSurface(cornerRadius: 999)
                    }

                    if let banner = appState.statusBanner {
                        Text(banner.message)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .fluxGlassSurface(cornerRadius: 999)
                    }
                }
                .padding(.bottom, 18)
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .sheet(isPresented: $appState.showOnboardingSheet) {
            OnboardingSheet(appState: appState, onOpenQuickCapture: onOpenQuickCapture)
        }
        .sheet(isPresented: $appState.showUpdateSheet) {
            UpdateSheet(appState: appState)
        }
    }

    private func sidebarRow(for tab: DashboardTab, badge: Int = 0) -> some View {
        Label(tab.rawValue, systemImage: tab.symbolName)
            .badge(badge)
            .tag(tab)
    }

    @ViewBuilder
    private var sidebarSyncFootnote: some View {
        if AppFlavor.edition == .campus || appState.isICloudSyncEnabled {
            HStack(spacing: 6) {
                Image(systemName: AppFlavor.edition == .campus ? "building.columns" : "icloud")
                Text(
                    AppFlavor.edition == .campus
                        ? "校内专供版 · \(appState.isICloudSyncEnabled ? "iCloud 同步中" : "共享存储")"
                        : "iCloud Drive 同步中"
                )
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

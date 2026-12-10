import AppKit
import FlowBlockCore
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case today = "日程排期"
    case managebac = "ManageBac DDL"
    case timetable = "课表与时段"
    case tasks = "任务池"
    case notes = "碎片笔记"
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
            List(DashboardTab.allCases, selection: $selectedTab) { tab in
                HStack {
                    Label(tab.rawValue, systemImage: tab.symbolName)
                    Spacer()
                    if tab == .managebac && !appState.upcomingManageBacItems.isEmpty {
                        Text("\(appState.upcomingManageBacItems.count)")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                    } else if tab == .timetable && !appState.timetable.isEmpty {
                        Text("\(appState.timetable.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 250)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if AppFlavor.edition == .campus {
                        Label("校内专供版 · \(appState.isICloudSyncEnabled ? "iCloud 同步中" : "共享存储")", systemImage: "building.columns")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if appState.isICloudSyncEnabled {
                        Label("iCloud Drive 同步中", systemImage: "icloud")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    Button {
                        onOpenQuickCapture()
                    } label: {
                        Label("快速捕获 (\(appState.preferences.hotKeyPreset.displayName))", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "settings")
                    } label: {
                        Label("偏好设置", systemImage: "gearshape")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(12)
            }
        } detail: {
            Group {
                switch selectedTab {
                case .today:
                    TodayTimelineView(appState: appState)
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
            .overlay(alignment: .bottom) {
                if let banner = appState.statusBanner {
                    Text(banner.message)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                        .shadow(radius: 6)
                        .padding(.bottom, 16)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 620)
    }
}

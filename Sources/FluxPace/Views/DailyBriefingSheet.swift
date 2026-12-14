import AppKit
import FluxPaceCore
import SwiftUI

struct DailyBriefingSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var briefing: DailyBriefing {
        appState.generateTodayBriefing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(briefing.greeting, systemImage: "sun.horizon.fill")
                    .font(.headline)
                Spacer()
                Text(FlowFormatters.monthDay.string(from: briefing.date))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    sectionCard(title: "今日课表与自习", symbol: "tablecells") {
                        if briefing.todayRegularCourses.isEmpty && briefing.todayStudyPeriods.isEmpty {
                            Text("今日无课表安排")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(briefing.todayRegularCourses) { course in
                                HStack {
                                    Text(course.timeRangeString)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(course.name)
                                        .font(.caption.weight(.medium))
                                    Spacer()
                                    if !course.location.isEmpty {
                                        Text(course.location)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            ForEach(briefing.todayStudyPeriods) { study in
                                HStack {
                                    Text(study.timeRangeString)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.green)
                                    Text(study.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.green)
                                    Spacer()
                                    Text("可写作业")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.green.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    }

                    sectionCard(title: "未来 72 小时高优 DDL (\(briefing.urgentDDLs72h.count))", symbol: "graduationcap.fill") {
                        if briefing.urgentDDLs72h.isEmpty {
                            Text("未来 72 小时没有紧急 DDL")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(briefing.urgentDDLs72h) { item in
                                HStack {
                                    Text("[\(item.workType.displayName)]")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                    Text(item.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(FlowFormatters.shortDateTime.string(from: item.dueDate))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    sectionCard(
                        title: "今日已排时间块 (\(briefing.todayScheduledTasks.count) 项 · \(briefing.totalPlannedMinutes)m)",
                        symbol: "calendar.day.timeline.left"
                    ) {
                        if briefing.todayScheduledTasks.isEmpty {
                            Text("今天还没有排入任务块")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(briefing.todayScheduledTasks) { task in
                                HStack {
                                    if let start = task.scheduledStart, let end = task.scheduledEnd {
                                        Text("\(FlowFormatters.timeOnly.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(task.title)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(task.activePlannedMinutes)m")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    sectionCard(title: "昨日耗时与高效时段", symbol: "chart.bar.xaxis") {
                        Text(briefing.yesterdayAccuracyNote)
                            .font(.caption)
                        Text(briefing.bestFocusWindowNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(briefing.markdownText, forType: .string)
                    copied = true
                } label: {
                    Label("复制 Markdown", systemImage: "doc.on.doc")
                }
                .fluxGlassButton(prominent: false)

                if copied {
                    Text("已复制")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Button {
                    appState.exportTodayBriefingToNotes()
                } label: {
                    Label("归档到笔记目录", systemImage: "square.and.arrow.down")
                }
                .fluxGlassButton(prominent: false)

                Spacer()

                Button("关闭") {
                    dismiss()
                }
                .fluxGlassButton(prominent: true)
            }
        }
        .padding(18)
        .frame(width: 520, height: 540)
    }

    private func sectionCard<Content: View>(
        title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fluxContentCard(cornerRadius: 12)
    }
}

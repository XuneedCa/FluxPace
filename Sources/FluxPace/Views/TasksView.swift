import FluxPaceCore
import SwiftUI

struct TasksView: View {
    enum TaskFilter: String, CaseIterable {
        case active = "进行中与待办"
        case completed = "已完成"
    }

    @Bindable var appState: AppState
    @State private var filter: TaskFilter = .active
    @State private var searchText: String = ""

    var body: some View {
        Group {
            if filteredTasks.isEmpty {
                ContentUnavailableView(
                    filter == .active ? "没有进行中的任务" : "还没有已完成的任务",
                    systemImage: "checklist",
                    description: Text("按 \(appState.preferences.hotKeyPreset.displayName) 快速捕获，或在「日程排期」右侧直接添加")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section("共 \(filteredTasks.count) 项") {
                        ForEach(filteredTasks) { task in
                            TaskRowCard(appState: appState, task: task)
                        }
                    }
                }
                .listStyle(.inset)
                .fluxScrollEdgeSoft()
            }
        }
        .searchable(text: $searchText, prompt: "搜索任务标题或分类")
        .navigationTitle("任务池")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $filter) {
                    ForEach(TaskFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button {
                        Task { await appState.syncRemindersBidirectional(silent: false) }
                    } label: {
                        Label("同步 Apple 提醒事项", systemImage: "checklist.checked")
                    }

                    Button {
                        appState.syncMarkdownTasks(silent: false)
                    } label: {
                        Label("同步 Obsidian Markdown (- [x])", systemImage: "doc.plaintext")
                    }
                } label: {
                    Label("外部同步", systemImage: "arrow.triangle.branch")
                }

                Button {
                    appState.rescheduleAll(fromNow: true, showFeedback: true)
                } label: {
                    Label("重排剩余任务", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
    }

    private var filteredTasks: [FlowTask] {
        let base: [FlowTask] = filter == .active
            ? appState.tasks.filter { $0.status != .completed && $0.status != .archived }
            : appState.completedTasks

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q)
                || $0.notes.lowercased().contains(q)
                || $0.category.displayName.lowercased().contains(q)
        }
    }
}

private struct TaskRowCard: View {
    @Bindable var appState: AppState
    let task: FlowTask
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: task.category.symbolName)
                    .foregroundStyle(task.category.tintColor)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(task.title)
                            .font(.subheadline.weight(.medium))
                            .strikethrough(task.status == .completed)

                        Text(task.priority.displayName)
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(task.priority.tintColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(task.priority.tintColor)

                        if task.rescheduleCount > 0 {
                            Text("重排 \(task.rescheduleCount)次")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }

                        if !resolvedPrerequisites.isEmpty {
                            let pendingCount = unfinishedPrerequisiteCount
                            Text(pendingCount > 0 ? "等 \(pendingCount) 项前置" : "前置已完成")
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((pendingCount > 0 ? Color.purple : Color.green).opacity(0.14), in: Capsule())
                                .foregroundStyle(pendingCount > 0 ? Color.purple : Color.green)
                        }
                    }

                    HStack(spacing: 10) {
                        Text("\(task.category.displayName) · 预估 \(task.rawEstimatedMinutes)m / 校准 \(task.calibratedMinutes)m")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                        if let start = task.scheduledStart, let end = task.scheduledEnd {
                            Text("排期 \(FlowFormatters.shortDateTime.string(from: start))–\(FlowFormatters.timeOnly.string(from: end))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.blue)
                        }
                    }
                }

                Spacer()

                if task.status != .completed {
                    Button {
                        appState.startFocus(taskID: task.id)
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("开始专注")

                    Button {
                        appState.completeTask(taskID: task.id)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .font(.title3)
                            .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                    .help("标记完成")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    appState.deleteTask(id: task.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if !task.notes.isEmpty {
                        Text(task.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !task.microSteps.isEmpty {
                        ForEach(task.microSteps) { step in
                            Button {
                                appState.toggleMicroStep(taskID: task.id, stepID: step.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(step.isDone ? .green : .secondary)
                                    Text(step.title)
                                        .font(.caption)
                                        .strikethrough(step.isDone)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if task.status != .completed && task.status != .archived {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("前置依赖：")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)

                                ForEach(resolvedPrerequisites) { prereq in
                                    let isDone = prereq.status == .completed || prereq.status == .archived
                                    HStack(spacing: 4) {
                                        Image(systemName: isDone ? "checkmark.circle.fill" : "clock")
                                            .font(.caption2)
                                            .foregroundStyle(isDone ? .green : .purple)
                                        Text(prereq.title)
                                            .font(.caption2)
                                            .lineLimit(1)
                                        Button {
                                            appState.toggleTaskDependency(taskID: task.id, prerequisiteID: prereq.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background((isDone ? Color.green : Color.purple).opacity(0.12), in: Capsule())
                                }

                                Menu {
                                    if availablePrerequisiteCandidates.isEmpty {
                                        Text("没有可设为前置的任务")
                                    } else {
                                        ForEach(availablePrerequisiteCandidates) { candidate in
                                            Button {
                                                appState.toggleTaskDependency(taskID: task.id, prerequisiteID: candidate.id)
                                            } label: {
                                                let selected = task.dependsOnTaskIDs.contains(candidate.id)
                                                Label(candidate.title, systemImage: selected ? "checkmark" : "circle")
                                            }
                                        }
                                    }
                                } label: {
                                    Label("添加前置任务", systemImage: "link.badge.plus")
                                        .font(.caption2)
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                        }
                    }
                }
                .padding(.leading, 32)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private var resolvedPrerequisites: [FlowTask] {
        let map = Dictionary(uniqueKeysWithValues: appState.tasks.map { ($0.id, $0) })
        return task.dependsOnTaskIDs.compactMap { map[$0] }
    }

    private var unfinishedPrerequisiteCount: Int {
        resolvedPrerequisites.filter { $0.status != .completed && $0.status != .archived }.count
    }

    private var availablePrerequisiteCandidates: [FlowTask] {
        appState.tasks.filter { candidate in
            candidate.id != task.id
                && candidate.status != .archived
                && (task.dependsOnTaskIDs.contains(candidate.id)
                    || !SchedulingEngine.wouldCreateDependencyCycle(taskID: task.id, proposedPrerequisiteID: candidate.id, in: appState.tasks))
        }
    }
}

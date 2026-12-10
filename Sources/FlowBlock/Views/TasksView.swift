import FlowBlockCore
import SwiftUI

struct TasksView: View {
    enum TaskFilter: String, CaseIterable {
        case active = "待办与排期"
        case completed = "已完成"
    }

    @Bindable var appState: AppState
    @State private var filter: TaskFilter = .active
    @State private var searchText: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $filter) {
                    ForEach(TaskFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                Spacer()

                Text("共 \(filteredTasks.count) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if filteredTasks.isEmpty {
                ContentUnavailableView(
                    filter == .active ? "暂无活跃任务" : "暂无已完成任务",
                    systemImage: "checklist",
                    description: Text("使用全局快捷键 \(appState.preferences.hotKeyPreset.displayName) 捕获新任务，或在「今日排期」中快速添加。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredTasks) { task in
                        TaskRowCard(appState: appState, task: task)
                    }
                }
                .listStyle(.inset)
            }
        }
        .searchable(text: $searchText, prompt: "搜索任务标题或分类")
        .navigationTitle("任务池")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.rescheduleAll(fromNow: true, showFeedback: true)
                } label: {
                    Label("重新自动排期", systemImage: "arrow.triangle.2.circlepath")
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
                }
                .padding(.leading, 32)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }
}

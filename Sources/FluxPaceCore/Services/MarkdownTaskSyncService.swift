import Foundation

/// Bidirectional Obsidian / Markdown task list synchronization (`FluxPaceTasks.md`).
public enum MarkdownTaskSyncService {
    public static let taskFileName = "FluxPaceTasks.md"

    public static func renderMarkdown(
        tasks: [FlowTask],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "MM/dd HH:mm"

        let active = tasks
            .filter { $0.status != .completed && $0.status != .archived }
            .sorted {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return ($0.scheduledStart ?? $0.deadline ?? .distantFuture) < ($1.scheduledStart ?? $1.deadline ?? .distantFuture)
            }

        let recentThreshold = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let completedRecent = tasks
            .filter { $0.status == .completed && ($0.completedAt ?? .distantPast) >= recentThreshold }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }

        var lines: [String] = [
            "# FluxPace 任务清单",
            "",
            "> 在 Obsidian 或任意 Markdown 编辑器中将 `- [ ]` 改为 `- [x]` 后，在 FluxPace 内触发「同步 Markdown 任务状态」即可自动回写完成状态。",
            ""
        ]

        lines.append("## 待办与已排期 (\(active.count))")
        if active.isEmpty {
            lines.append("- 暂无活跃任务")
        } else {
            for task in active {
                var meta: [String] = [task.category.displayName, "\(task.calibratedMinutes)m"]
                if let start = task.scheduledStart {
                    meta.append("排期 \(df.string(from: start))")
                } else if let ddl = task.deadline {
                    meta.append("DDL \(df.string(from: ddl))")
                }
                lines.append("- [ ] **\(task.title)**（\(meta.joined(separator: " · "))） <!-- fluxpace:\(task.id.uuidString) -->")
            }
        }

        lines.append("")
        lines.append("## 近 7 天已完成 (\(completedRecent.count))")
        if completedRecent.isEmpty {
            lines.append("- 暂无近期完成记录")
        } else {
            for task in completedRecent {
                lines.append("- [x] \(task.title) <!-- fluxpace:\(task.id.uuidString) -->")
            }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    @discardableResult
    public static func exportTasks(
        _ tasks: [FlowTask],
        toDirectory directoryPath: String,
        now: Date = Date()
    ) throws -> URL {
        let dirURL = URL(fileURLWithPath: NSString(string: directoryPath).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let fileURL = dirURL.appendingPathComponent(taskFileName)
        let content = renderMarkdown(tasks: tasks, now: now)
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    public static func parseCompletedTaskIDs(fromMarkdown content: String) -> Set<UUID> {
        var result: Set<UUID> = []
        let pattern = #"(?im)^\s*-\s*\[x\]\s+.*?<!--\s*fluxpace:([0-9a-fA-F-]{36})\s*-->"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return result
        }
        let nsRange = NSRange(content.startIndex..<content.endIndex, in: content)
        for match in regex.matches(in: content, range: nsRange) {
            if match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: content),
               let uuid = UUID(uuidString: String(content[range])) {
                result.insert(uuid)
            }
        }
        return result
    }

    public static func scanCompletedTaskIDs(inDirectory directoryPath: String) -> Set<UUID> {
        let expanded = NSString(string: directoryPath).expandingTildeInPath
        let dirURL = URL(fileURLWithPath: expanded, isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var completed: Set<UUID> = []
        for fileURL in entries where fileURL.pathExtension.lowercased() == "md" {
            if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
                completed.formUnion(parseCompletedTaskIDs(fromMarkdown: text))
            }
        }
        return completed
    }
}

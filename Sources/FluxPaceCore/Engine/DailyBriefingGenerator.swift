import Foundation

public struct DailyBriefing: Sendable, Hashable {
    public let date: Date
    public let greeting: String
    public let todayRegularCourses: [CourseSlot]
    public let todayStudyPeriods: [CourseSlot]
    public let urgentDDLs72h: [ManageBacItem]
    public let todayScheduledTasks: [FlowTask]
    public let totalPlannedMinutes: Int
    public let yesterdayCompletedCount: Int
    public let yesterdayAccuracyNote: String
    public let bestFocusWindowNote: String
    public let markdownText: String

    public init(
        date: Date,
        greeting: String,
        todayRegularCourses: [CourseSlot],
        todayStudyPeriods: [CourseSlot],
        urgentDDLs72h: [ManageBacItem],
        todayScheduledTasks: [FlowTask],
        totalPlannedMinutes: Int,
        yesterdayCompletedCount: Int,
        yesterdayAccuracyNote: String,
        bestFocusWindowNote: String,
        markdownText: String
    ) {
        self.date = date
        self.greeting = greeting
        self.todayRegularCourses = todayRegularCourses
        self.todayStudyPeriods = todayStudyPeriods
        self.urgentDDLs72h = urgentDDLs72h
        self.todayScheduledTasks = todayScheduledTasks
        self.totalPlannedMinutes = totalPlannedMinutes
        self.yesterdayCompletedCount = yesterdayCompletedCount
        self.yesterdayAccuracyNote = yesterdayAccuracyNote
        self.bestFocusWindowNote = bestFocusWindowNote
        self.markdownText = markdownText
    }
}

/// Deterministic daily briefing aggregator combining timetable, 72h DDLs, scheduled blocks, and adaptive calibration.
public enum DailyBriefingGenerator {

    public static func generate(
        now: Date = Date(),
        tasks: [FlowTask],
        timetable: [CourseSlot],
        manageBacItems: [ManageBacItem],
        completions: [CompletionRecord],
        calibration: CalibrationSnapshot,
        calendar: Calendar = .current
    ) -> DailyBriefing {
        let hour = calendar.component(.hour, from: now)
        let greeting: String
        switch hour {
        case 5..<12: greeting = "早安 · 今日节奏简报"
        case 12..<18: greeting = "午好 · 今日节奏简报"
        default: greeting = "晚好 · 今晚与明日简报"
        }

        let isoWeekday = CourseSlot.isoWeekday(for: now, calendar: calendar)
        let todayCourses = timetable
            .filter { $0.weekday == isoWeekday }
            .sorted { $0.startMinutesFromMidnight < $1.startMinutesFromMidnight }
        let regularCourses = todayCourses.filter { !$0.isStudyPeriod }
        let studyPeriods = todayCourses.filter { $0.isStudyPeriod }

        let ddlHorizon = now.addingTimeInterval(72 * 3600)
        let urgentDDLs = manageBacItems
            .filter {
                $0.workType != .nonTaskScore
                    && $0.dueDate >= now.addingTimeInterval(-3600)
                    && $0.dueDate <= ddlHorizon
            }
            .sorted { $0.dueDate < $1.dueDate }

        let todayTasks = tasks
            .filter {
                ($0.status == .scheduled || $0.status == .inProgress)
                    && ($0.scheduledStart.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
            }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }

        let totalMinutes = todayTasks.map(\.activePlannedMinutes).reduce(0, +)

        let todayStart = calendar.startOfDay(for: now)
        let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
        let yesterdayRecords = completions.filter {
            $0.completedAt >= yesterdayStart && $0.completedAt < todayStart
        }

        let accuracyNote: String
        if yesterdayRecords.isEmpty {
            accuracyNote = String(format: "昨日暂无完成样本，当前全局配速系数为 %.2f×。", calibration.globalMultiplier)
        } else {
            let est = yesterdayRecords.map(\.calibratedEstimatedMinutes).reduce(0, +)
            let act = yesterdayRecords.map(\.actualMinutes).reduce(0, +)
            let diff = act - est
            let diffDesc = diff == 0 ? "严丝合缝" : (diff > 0 ? "多花 \(diff)m" : "提前 \(abs(diff))m")
            accuracyNote = "昨日完成 \(yesterdayRecords.count) 项（校准预估 \(est)m vs 实际 \(act)m，\(diffDesc)）。"
        }

        let bestWindowNote: String
        if let best = calibration.bestDeepWorkBucket,
           let eff = calibration.bucketEfficiencies[best] {
            bestWindowNote = String(format: "当前最佳效率时段：%@（效率分 %.0f%%）。", best.displayName, eff.efficiencyScore * 100)
        } else {
            bestWindowNote = "继续积累专注记录后，将自动识别你的黄金高效时段。"
        }

        let markdown = renderMarkdown(
            date: now,
            greeting: greeting,
            regularCourses: regularCourses,
            studyPeriods: studyPeriods,
            urgentDDLs: urgentDDLs,
            todayTasks: todayTasks,
            totalMinutes: totalMinutes,
            accuracyNote: accuracyNote,
            bestWindowNote: bestWindowNote,
            calendar: calendar
        )

        return DailyBriefing(
            date: now,
            greeting: greeting,
            todayRegularCourses: regularCourses,
            todayStudyPeriods: studyPeriods,
            urgentDDLs72h: urgentDDLs,
            todayScheduledTasks: todayTasks,
            totalPlannedMinutes: totalMinutes,
            yesterdayCompletedCount: yesterdayRecords.count,
            yesterdayAccuracyNote: accuracyNote,
            bestFocusWindowNote: bestWindowNote,
            markdownText: markdown
        )
    }

    @discardableResult
    public static func exportBriefing(_ briefing: DailyBriefing, toDirectory directoryPath: String) throws -> URL {
        let dirURL = URL(fileURLWithPath: NSString(string: directoryPath).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let fileURL = dirURL.appendingPathComponent("DailyBriefing-\(df.string(from: briefing.date)).md")
        try briefing.markdownText.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private static func renderMarkdown(
        date: Date,
        greeting: String,
        regularCourses: [CourseSlot],
        studyPeriods: [CourseSlot],
        urgentDDLs: [ManageBacItem],
        todayTasks: [FlowTask],
        totalMinutes: Int,
        accuracyNote: String,
        bestWindowNote: String,
        calendar: Calendar
    ) -> String {
        let dayDF = DateFormatter()
        dayDF.calendar = calendar
        dayDF.locale = Locale(identifier: "zh_CN")
        dayDF.dateFormat = "yyyy年M月d日 EEEE"

        let timeDF = DateFormatter()
        timeDF.calendar = calendar
        timeDF.locale = Locale(identifier: "en_US_POSIX")
        timeDF.dateFormat = "HH:mm"

        let ddlDF = DateFormatter()
        ddlDF.calendar = calendar
        ddlDF.locale = Locale(identifier: "zh_CN")
        ddlDF.dateFormat = "MM/dd HH:mm"

        var lines: [String] = [
            "# \(greeting)",
            "日期：\(dayDF.string(from: date))",
            ""
        ]

        lines.append("## 今日课表与可用自习 (\(regularCourses.count) 节正课 · \(studyPeriods.count) 节自习)")
        if regularCourses.isEmpty && studyPeriods.isEmpty {
            lines.append("- 今日无课表记录")
        } else {
            for c in regularCourses {
                lines.append("- \(c.timeRangeString) \(c.name)\(c.location.isEmpty ? "" : " @ \(c.location)")")
            }
            for s in studyPeriods {
                lines.append("- \(s.timeRangeString) **\(s.name)** [可写作业]")
            }
        }

        lines.append("")
        lines.append("## 未来 72 小时高优 DDL (\(urgentDDLs.count))")
        if urgentDDLs.isEmpty {
            lines.append("- 未来 72 小时内暂无紧急 DDL")
        } else {
            for item in urgentDDLs {
                lines.append("- [\(item.workType.displayName)] **\(item.title)**（\(item.subject) · 截止 \(ddlDF.string(from: item.dueDate))）")
            }
        }

        lines.append("")
        lines.append("## 今日已排时间块 (\(todayTasks.count) 项 · 合计 \(totalMinutes)m)")
        if todayTasks.isEmpty {
            lines.append("- 今日暂未排入任务块")
        } else {
            for t in todayTasks {
                let startStr = t.scheduledStart.map { timeDF.string(from: $0) } ?? "--:--"
                let endStr = t.scheduledEnd.map { timeDF.string(from: $0) } ?? "--:--"
                lines.append("- \(startStr)–\(endStr) **\(t.title)**（\(t.activePlannedMinutes)m）")
            }
        }

        lines.append("")
        lines.append("## 昨日校准与专注洞察")
        lines.append("- \(accuracyNote)")
        lines.append("- \(bestWindowNote)")
        lines.append("")
        return lines.joined(separator: "\n")
    }
}

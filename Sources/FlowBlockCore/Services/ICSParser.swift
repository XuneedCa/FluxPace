import Foundation

public struct ICSEvent: Sendable, Hashable {
    public let uid: String
    public let summary: String
    public let description: String
    public let startDate: Date
    public let endDate: Date?
    public let isAllDay: Bool
    public let categories: [String]
    public let url: String?

    public init(
        uid: String,
        summary: String,
        description: String = "",
        startDate: Date,
        endDate: Date? = nil,
        isAllDay: Bool = false,
        categories: [String] = [],
        url: String? = nil
    ) {
        self.uid = uid
        self.summary = summary
        self.description = description
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.categories = categories
        self.url = url
    }
}

public enum ICSParser {
    public static func parse(_ rawText: String, defaultTimeZone: TimeZone = .current) -> [ICSEvent] {
        let unfolded = unfoldLines(rawText)
        let lines = unfolded.components(separatedBy: .newlines)

        var events: [ICSEvent] = []
        var inEvent = false
        var uid = ""
        var summary = ""
        var description = ""
        var startDate: Date?
        var endDate: Date?
        var isAllDay = false
        var categories: [String] = []
        var url: String?

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line == "BEGIN:VEVENT" {
                inEvent = true
                uid = ""
                summary = ""
                description = ""
                startDate = nil
                endDate = nil
                isAllDay = false
                categories = []
                url = nil
                continue
            }

            if line == "END:VEVENT" {
                if inEvent, let start = startDate, !summary.isEmpty {
                    let finalUID = uid.isEmpty ? "\(summary)-\(Int(start.timeIntervalSince1970))" : uid
                    events.append(
                        ICSEvent(
                            uid: finalUID,
                            summary: summary,
                            description: description,
                            startDate: start,
                            endDate: endDate,
                            isAllDay: isAllDay,
                            categories: categories,
                            url: url
                        )
                    )
                }
                inEvent = false
                continue
            }

            guard inEvent else { continue }
            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let leftPart = String(line[..<colonIdx])
            let valuePart = String(line[line.index(after: colonIdx)...])

            let propParts = leftPart.split(separator: ";").map(String.init)
            let propName = propParts.first?.uppercased() ?? ""
            let params = Array(propParts.dropFirst())

            switch propName {
            case "UID":
                uid = unescapeICS(valuePart)
            case "SUMMARY":
                summary = unescapeICS(valuePart)
            case "DESCRIPTION":
                description = unescapeICS(valuePart)
            case "CATEGORIES":
                let parsed = valuePart.split(separator: ",").map { unescapeICS(String($0)) }.filter { !$0.isEmpty }
                categories.append(contentsOf: parsed)
            case "URL":
                let trimmedURL = valuePart.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedURL.isEmpty { url = trimmedURL }
            case "DTSTART":
                if let parsed = parseICSDate(valuePart, params: params, defaultTimeZone: defaultTimeZone) {
                    startDate = parsed.date
                    isAllDay = parsed.isAllDay
                }
            case "DTEND":
                if let parsed = parseICSDate(valuePart, params: params, defaultTimeZone: defaultTimeZone) {
                    endDate = parsed.date
                }
            default:
                break
            }
        }

        return events
    }

    public static func unfoldLines(_ raw: String) -> String {
        var normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        normalized = normalized.replacingOccurrences(of: "\r", with: "\n")
        normalized = normalized.replacingOccurrences(of: "\n ", with: "")
        normalized = normalized.replacingOccurrences(of: "\n\t", with: "")
        return normalized
    }

    public static func unescapeICS(_ value: String) -> String {
        var out = value
        out = out.replacingOccurrences(of: "\\\\", with: "\u{0000}")
        out = out.replacingOccurrences(of: "\\n", with: "\n")
        out = out.replacingOccurrences(of: "\\N", with: "\n")
        out = out.replacingOccurrences(of: "\\,", with: ",")
        out = out.replacingOccurrences(of: "\\;", with: ";")
        out = out.replacingOccurrences(of: "\u{0000}", with: "\\")
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseICSDate(
        _ value: String,
        params: [String],
        defaultTimeZone: TimeZone
    ) -> (date: Date, isAllDay: Bool)? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDateOnly = params.contains { $0.uppercased() == "VALUE=DATE" } || (trimmed.count == 8 && !trimmed.contains("T"))

        if isDateOnly {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = defaultTimeZone
            df.dateFormat = "yyyyMMdd"
            guard let dayStart = df.date(from: String(trimmed.prefix(8))) else { return nil }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = defaultTimeZone
            // For ManageBac all-day deadline events, treat the deadline as 23:59 on that date.
            let deadlineOnDay = cal.date(bySettingHour: 23, minute: 59, second: 0, of: dayStart) ?? dayStart
            return (deadlineOnDay, true)
        }

        var tz = defaultTimeZone
        for param in params {
            if param.uppercased().hasPrefix("TZID=") {
                let tzID = String(param.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if let resolved = TimeZone(identifier: tzID) {
                    tz = resolved
                }
            }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        if trimmed.hasSuffix("Z") {
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            if let date = df.date(from: trimmed) {
                return (date, false)
            }
        }

        df.timeZone = tz
        df.dateFormat = "yyyyMMdd'T'HHmmss"
        if let date = df.date(from: trimmed) {
            return (date, false)
        }

        return nil
    }
}

public enum ManageBacClassifier {
    private static let nonTaskScoreKeywords: [String] = [
        "class performance", "classroom performance", "class participation", "participation",
        "attendance", "behavior", "behaviour", "conduct", "effort", "attitude", "citizenship",
        "report card", "term grade", "semester grade", "final grade", "overall grade",
        "progress report", "homework check", "notebook check", "tardiness",
        "课堂表现", "平时表现", "平时分", "课堂参与", "出勤", "考勤", "行为规范", "学习态度",
        "期中总评", "期末总评", "学期总评", "综合评分"
    ]

    private static let majorDeliverableKeywords: [String] = [
        "lab report", "internal assessment", "extended essay", "research paper",
        "presentation", "project", "essay", "report", "investigation", "coursework",
        "portfolio", "thesis", "dissertation", "case study",
        "实验报告", "论文", "大作业", "项目", "课题", "展示", "演讲", "报告", "调研"
    ]

    private static let majorWordBoundaryTokens: [String] = ["ia", "ee", "tok"]

    private static let examKeywords: [String] = [
        "midterm", "final exam", "mock exam", "unit test", "oral exam", "paper 1", "paper 2", "paper 3",
        "exam", "quiz", "test", "assessment", "vocab", "dictation",
        "考试", "测验", "小测", "期中", "期末", "模考", "随堂测", "听写", "统考"
    ]

    private static let generalEventKeywords: [String] = [
        "assembly", "holiday", "no school", "sports day", "field trip", "parent conference",
        "parent-teacher", "orientation", "graduation ceremony",
        "放假", "节假日", "运动会", "家长会", "校会", "集会", "春游", "秋游"
    ]

    public static func classify(
        title: String,
        details: String = "",
        categories: [String] = []
    ) -> AcademicWorkType {
        let primary = title.lowercased()
        let full = [title, details, categories.joined(separator: " ")]
            .joined(separator: " ")
            .lowercased()

        // 0. Filter out Class Performance / Participation / Attendance / Term Grade entries first!
        if nonTaskScoreKeywords.contains(where: { primary.contains($0) }) ||
            nonTaskScoreKeywords.contains(where: { full.contains($0) }) {
            return .nonTaskScore
        }

        // 1. Check major deliverables first so "Internal Assessment" / "Lab Report Assessment" isn't misclassified as an exam.
        if majorDeliverableKeywords.contains(where: { primary.contains($0) }) ||
            majorWordBoundaryTokens.contains(where: { containsWord($0, in: primary) }) {
            return .majorDeliverable
        }

        // 2. Check exams / quizzes in title first, then full context.
        if examKeywords.contains(where: { primary.contains($0) }) {
            return .examOrQuiz
        }

        if majorDeliverableKeywords.contains(where: { full.contains($0) }) ||
            majorWordBoundaryTokens.contains(where: { containsWord($0, in: full) }) {
            return .majorDeliverable
        }

        if examKeywords.contains(where: { full.contains($0) }) {
            return .examOrQuiz
        }

        // 3. Check general school events.
        if generalEventKeywords.contains(where: { full.contains($0) }) {
            return .generalEvent
        }

        return .homework
    }

    public static func extractSubjectAndCleanTitle(
        summary: String,
        description: String,
        categories: [String]
    ) -> (subject: String, cleanTitle: String) {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)

        // Pattern 1: "[Subject] Task Title"
        if trimmed.hasPrefix("["), let closeIdx = trimmed.firstIndex(of: "]") {
            let subj = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeIdx])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = String(trimmed[trimmed.index(after: closeIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !subj.isEmpty && !rest.isEmpty {
                return (subj, rest)
            }
        }

        // Pattern 2: "Subject: Task Title" or "Subject - Task Title"
        for sep in [": ", " - ", " — "] {
            if let range = trimmed.range(of: sep) {
                let left = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if left.count >= 2 && left.count <= 32 && !right.isEmpty {
                    return (left, right)
                }
            }
        }

        // Pattern 3: Look for "Class:" or "Course:" in description
        for line in description.components(separatedBy: .newlines) {
            let lower = line.lowercased()
            for prefix in ["class:", "course:", "subject:", "课程:", "科目:"] {
                if lower.hasPrefix(prefix) {
                    let subj = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !subj.isEmpty {
                        return (subj, trimmed)
                    }
                }
            }
        }

        if let firstCat = categories.first, !firstCat.isEmpty {
            return (firstCat, trimmed)
        }

        return ("ManageBac", trimmed)
    }

    private static func containsWord(_ word: String, in text: String) -> Bool {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }
}

import Foundation

public enum ManageBacServiceError: LocalizedError, Sendable {
    case invalidICSURL
    case httpError(Int)
    case emptyOrInvalidICS
    case invalidScrapedPayload

    public var errorDescription: String? {
        switch self {
        case .invalidICSURL:
            return "ManageBac iCal 订阅链接格式无效，请检查是否以 https:// 或 webcal:// 开头。"
        case .httpError(let code):
            return "拉取 ManageBac 日历失败（HTTP \(code)），请检查链接是否过期或需要重新登录获取。"
        case .emptyOrInvalidICS:
            return "未解析到有效的 ManageBac 日程事件，请确认这是 .ics 日历订阅地址。"
        case .invalidScrapedPayload:
            return "网页抓取数据解析失败。"
        }
    }
}

public struct ManageBacService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func normalizeICSURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("webcal://") {
            trimmed = "https://" + trimmed.dropFirst("webcal://".count)
        } else if trimmed.lowercased().hasPrefix("webcals://") {
            trimmed = "https://" + trimmed.dropFirst("webcals://".count)
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    public func fetchFromICSURL(_ urlString: String, now: Date = Date()) async throws -> [ManageBacItem] {
        guard let url = normalizeICSURL(urlString) else {
            throw ManageBacServiceError.invalidICSURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) FlowBlock/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("text/calendar, */*", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ManageBacServiceError.httpError(http.statusCode)
        }

        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.contains("BEGIN:VCALENDAR") else {
            throw ManageBacServiceError.emptyOrInvalidICS
        }

        return parseICSContent(text, source: .icsFeed, now: now)
    }

    public func parseICSContent(
        _ content: String,
        source: ManageBacSource = .icsFeed,
        now: Date = Date()
    ) -> [ManageBacItem] {
        let events = ICSParser.parse(content)
        let minDate = now.addingTimeInterval(-86400 * 3)
        let maxDate = now.addingTimeInterval(86400 * 120)

        return events
            .filter { $0.startDate >= minDate && $0.startDate <= maxDate }
            .map { event in
                let extracted = ManageBacClassifier.extractSubjectAndCleanTitle(
                    summary: event.summary,
                    description: event.description,
                    categories: event.categories
                )
                let workType = ManageBacClassifier.classify(
                    title: extracted.cleanTitle,
                    details: event.description,
                    categories: event.categories
                )
                return ManageBacItem(
                    externalUID: event.uid,
                    title: extracted.cleanTitle,
                    subject: extracted.subject,
                    details: event.description,
                    dueDate: event.startDate,
                    url: event.url,
                    workType: workType,
                    source: source,
                    lastSyncedAt: now
                )
            }
            .sorted { $0.dueDate < $1.dueDate }
    }

    public func parseScrapedWebJSON(_ jsonString: String, now: Date = Date()) throws -> [ManageBacItem] {
        guard let data = jsonString.data(using: .utf8) else {
            throw ManageBacServiceError.invalidScrapedPayload
        }
        let rawItems = try JSONDecoder().decode([ScrapedManageBacDTO].self, from: data)
        let iso = ISO8601DateFormatter()
        let calendar = Calendar.current

        var items: [ManageBacItem] = []
        for dto in rawItems {
            let cleanRawTitle = dto.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanRawTitle.isEmpty else { continue }

            let dueDate = dto.dueDateISO.flatMap { iso.date(from: $0) }
                ?? parseFlexibleDate(dto.dueDateText ?? "", now: now, calendar: calendar)
                ?? calendar.date(byAdding: .day, value: 3, to: now)
                ?? now

            let extracted = ManageBacClassifier.extractSubjectAndCleanTitle(
                summary: cleanRawTitle,
                description: dto.details ?? "",
                categories: dto.subject.map { [$0] } ?? []
            )
            let subject = (dto.subject?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? extracted.subject
            let workType = ManageBacClassifier.classify(
                title: extracted.cleanTitle,
                details: dto.details ?? "",
                categories: [subject]
            )
            let uid = "web-\(subject.lowercased())-\(extracted.cleanTitle.lowercased())-\(Int(calendar.startOfDay(for: dueDate).timeIntervalSince1970))"

            items.append(
                ManageBacItem(
                    externalUID: uid,
                    title: extracted.cleanTitle,
                    subject: subject,
                    details: dto.details ?? "",
                    dueDate: dueDate,
                    url: dto.url,
                    workType: workType,
                    source: .webScrape,
                    lastSyncedAt: now
                )
            )
        }

        // Deduplicate by externalUID
        var seen: Set<String> = []
        return items.filter { seen.insert($0.externalUID).inserted }
            .sorted { $0.dueDate < $1.dueDate }
    }

    public static func sampleIBItems(now: Date = Date(), calendar: Calendar = .current) -> [ManageBacItem] {
        func due(daysFromNow: Int, hour: Int = 23, minute: Int = 59) -> Date {
            let target = calendar.date(byAdding: .day, value: daysFromNow, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: target) ?? target
        }

        return [
            ManageBacItem(
                externalUID: "sample-chem-quiz",
                title: "Stoichiometry & Limiting Reactants Quiz",
                subject: "IB Chemistry HL",
                details: "Covers mole calculations, empirical formulas, and titration stoichiometry.",
                dueDate: due(daysFromNow: 3, hour: 10, minute: 0),
                workType: .examOrQuiz,
                source: .sample,
                lastSyncedAt: now
            ),
            ManageBacItem(
                externalUID: "sample-math-exam",
                title: "Unit 4 Calculus & Differential Equations Exam",
                subject: "IB Math AA HL",
                details: "Paper 1 (non-calc) + Paper 2 style problems on integration by parts and Maclaurin series.",
                dueDate: due(daysFromNow: 5, hour: 9, minute: 0),
                workType: .examOrQuiz,
                source: .sample,
                lastSyncedAt: now
            ),
            ManageBacItem(
                externalUID: "sample-hist-pres",
                title: "Cold War Diplomacy Oral Presentation",
                subject: "IB History SL",
                details: "10-minute slide presentation + primary source analysis.",
                dueDate: due(daysFromNow: 6),
                workType: .majorDeliverable,
                source: .sample,
                lastSyncedAt: now
            ),
            ManageBacItem(
                externalUID: "sample-phys-lab",
                title: "Simple Pendulum Damping Lab Report",
                subject: "IB Physics HL",
                details: "Full IA-style lab report with uncertainty propagation, linearized graph, and evaluation.",
                dueDate: due(daysFromNow: 7),
                workType: .majorDeliverable,
                source: .sample,
                lastSyncedAt: now
            ),
            ManageBacItem(
                externalUID: "sample-eng-essay",
                title: "HL Essay: Unreliable Narration Draft",
                subject: "IB English A Lang & Lit",
                details: "1,500-word analytical essay with textual evidence and thesis refinement.",
                dueDate: due(daysFromNow: 9),
                workType: .majorDeliverable,
                source: .sample,
                lastSyncedAt: now
            ),
            ManageBacItem(
                externalUID: "sample-cs-project",
                title: "Internal Assessment Criterion C Prototype Project",
                subject: "IB Computer Science HL",
                details: "Working database/algorithm prototype, unit tests, and architecture documentation.",
                dueDate: due(daysFromNow: 11),
                workType: .majorDeliverable,
                source: .sample,
                lastSyncedAt: now
            )
        ]
    }

    private func parseFlexibleDate(_ raw: String, now: Date, calendar: Calendar) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formats = [
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "MMM d, yyyy",
            "MMM d",
            "d MMM yyyy",
            "d MMM",
            "MM/dd/yyyy",
            "M/d/yyyy"
        ]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = calendar.timeZone

        for fmt in formats {
            df.dateFormat = fmt
            if let parsed = df.date(from: trimmed) {
                var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: parsed)
                if !fmt.contains("yyyy") {
                    comps.year = calendar.component(.year, from: now)
                }
                if !fmt.contains("HH") {
                    comps.hour = 23
                    comps.minute = 59
                }
                if let resolved = calendar.date(from: comps) {
                    return resolved
                }
            }
        }
        return nil
    }
}

private struct ScrapedManageBacDTO: Decodable {
    let title: String
    let subject: String?
    let dueDateISO: String?
    let dueDateText: String?
    let details: String?
    let url: String?
}

// MARK: - Local Text Fallback Parser for ManageBac Webpage Text

public enum ManageBacTextFallbackParser {
    public static func parse(
        pageText: String,
        pageURL: String? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ManageBacItem] {
        let lines = pageText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return [] }

        var results: [ManageBacItem] = []
        var seenUIDs: Set<String> = []

        for (index, line) in lines.enumerated() {
            guard let dueDate = extractDate(from: line, now: now, calendar: calendar) else {
                continue
            }

            // Look for title on the same line (after stripping date) or adjacent previous/next lines.
            let strippedSameLine = stripDateTokens(from: line)
            var candidateTitle = strippedSameLine.count >= 4 ? strippedSameLine : ""
            var candidateSubject = "ManageBac"

            if candidateTitle.isEmpty {
                for offset in [-1, -2, 1] {
                    let targetIdx = index + offset
                    guard targetIdx >= 0 && targetIdx < lines.count else { continue }
                    let candidate = lines[targetIdx]
                    if !isNoiseNavigationLine(candidate) && extractDate(from: candidate, now: now, calendar: calendar) == nil && candidate.count >= 4 {
                        candidateTitle = candidate
                        break
                    }
                }
            }

            guard !candidateTitle.isEmpty, !isNoiseNavigationLine(candidateTitle) else { continue }

            // Check nearby line for subject hint (e.g., "IB Physics HL", "Mathematics")
            for offset in [-2, -1, 1] {
                let targetIdx = index + offset
                guard targetIdx >= 0 && targetIdx < lines.count else { continue }
                let maybeSubj = lines[targetIdx]
                if maybeSubj != candidateTitle,
                   maybeSubj.count >= 3 && maybeSubj.count <= 36,
                   extractDate(from: maybeSubj, now: now, calendar: calendar) == nil,
                   !isNoiseNavigationLine(maybeSubj),
                   looksLikeSubject(maybeSubj) {
                    candidateSubject = maybeSubj
                    break
                }
            }

            let extracted = ManageBacClassifier.extractSubjectAndCleanTitle(
                summary: candidateTitle,
                description: "",
                categories: candidateSubject == "ManageBac" ? [] : [candidateSubject]
            )
            let subject = candidateSubject == "ManageBac" ? extracted.subject : candidateSubject
            let cleanTitle = extracted.cleanTitle
            let workType = ManageBacClassifier.classify(title: cleanTitle, details: "", categories: [subject])
            let uid = "mb-text-\(subject.lowercased())-\(cleanTitle.lowercased())-\(Int(calendar.startOfDay(for: dueDate).timeIntervalSince1970))"

            if seenUIDs.insert(uid).inserted {
                results.append(
                    ManageBacItem(
                        externalUID: uid,
                        title: cleanTitle,
                        subject: subject,
                        details: "",
                        dueDate: dueDate,
                        url: pageURL,
                        workType: workType,
                        source: .webScrape,
                        lastSyncedAt: now
                    )
                )
            }
        }

        return results.sorted { $0.dueDate < $1.dueDate }
    }

    private static func extractDate(from line: String, now: Date, calendar: Calendar) -> Date? {
        let lower = line.lowercased()
        if lower.contains("today") || line.contains("今天") {
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: now)
        }
        if lower.contains("tomorrow") || line.contains("明天") {
            let tmr = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: tmr)
        }

        let patterns: [(String, String, Bool)] = [
            (#"(\d{4}-\d{1,2}-\d{1,2})"#, "yyyy-M-d", true),
            (#"([A-Za-z]{3,9}\s+\d{1,2},\s*\d{4})"#, "MMM d, yyyy", true),
            (#"(\d{1,2}\s+[A-Za-z]{3,9}\s+\d{4})"#, "d MMM yyyy", true),
            (#"([A-Za-z]{3}\s+\d{1,2})\b"#, "MMM d", false),
            (#"(\d{1,2}\s+[A-Za-z]{3})\b"#, "d MMM", false),
            (#"(\d{1,2}/\d{1,2}/\d{4})"#, "M/d/yyyy", true)
        ]

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = calendar.timeZone

        for (pattern, fmt, hasYear) in patterns {
            if let match = firstMatch(pattern: pattern, in: line) {
                df.dateFormat = fmt
                if let parsed = df.date(from: match) {
                    var comps = calendar.dateComponents([.year, .month, .day], from: parsed)
                    if !hasYear {
                        comps.year = calendar.component(.year, from: now)
                    }
                    comps.hour = 23
                    comps.minute = 59
                    comps.second = 0
                    if let resolved = calendar.date(from: comps) {
                        return resolved
                    }
                }
            }
        }

        if let zhMatch = firstMatch(pattern: #"(\d{1,2}月\d{1,2}日)"#, in: line) {
            df.locale = Locale(identifier: "zh_CN")
            df.dateFormat = "M月d日"
            if let parsed = df.date(from: zhMatch) {
                var comps = calendar.dateComponents([.month, .day], from: parsed)
                comps.year = calendar.component(.year, from: now)
                comps.hour = 23
                comps.minute = 59
                comps.second = 0
                return calendar.date(from: comps)
            }
        }

        return nil
    }

    private static func stripDateTokens(from line: String) -> String {
        let patterns = [
            #"\d{4}-\d{1,2}-\d{1,2}"#,
            #"[A-Za-z]{3,9}\s+\d{1,2}(?:,\s*\d{4})?"#,
            #"\d{1,2}\s+[A-Za-z]{3,9}(?:\s+\d{4})?"#,
            #"\d{1,2}月\d{1,2}日"#,
            #"(?i)\b(?:due|deadline|submit by|at|on|today|tomorrow)\b"#,
            #"\d{1,2}:\d{2}(?:\s*[APap][Mm])?"#
        ]
        var text = line
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
            }
        }
        return text
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "•", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func isNoiseNavigationLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        let noise = ["dashboard", "calendar", "messages", "portfolio", "ib diploma", "settings", "sign out", "logout", "upcoming", "show more", "view all", "filter"]
        return noise.contains(lower) || line.count <= 2
    }

    private static func looksLikeSubject(_ line: String) -> Bool {
        let lower = line.lowercased()
        let tokens = ["ib ", "hl", "sl", "math", "physics", "chem", "bio", "history", "english", "chinese", "econ", "computer", "tok", "ee", "cas", "语文", "数学", "英语", "物理", "化学", "历史", "经济", "计算机"]
        return tokens.contains { lower.contains($0) }
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }
}


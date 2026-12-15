import Foundation

public enum AIServiceError: LocalizedError, Sendable {
    case missingAPIKey(AIProviderKind)
    case invalidEndpoint(String)
    case httpError(Int, String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "未配置 \(provider.displayName) 的 API Key，请在设置中填写。"
        case .invalidEndpoint(let url):
            return "无效的接口地址：\(url)"
        case .httpError(let code, let detail):
            return "接口请求失败 (\(code))：\(detail)"
        case .invalidResponse(let detail):
            return "AI 返回格式解析失败：\(detail)"
        }
    }
}

public enum CaptureModeHint: String, Sendable, CaseIterable {
    case auto
    case forceTask
    case forceNote
}

public struct AIService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func analyzeCapture(
        text: String,
        imageData: Data?,
        modeHint: CaptureModeHint = .auto,
        calibration: CalibrationSnapshot,
        preferences: AppPreferences,
        apiKey: String?,
        now: Date = Date()
    ) async -> CaptureResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // Always extract local OCR if an image is attached, so offline fallback & notes have full text.
        let ocrText = imageData.map { OCRService.recognizeText(from: $0) } ?? ""

        if preferences.aiProvider == .offlineOnly {
            return LocalFallbackParser.parse(
                text: trimmed,
                ocrText: ocrText,
                modeHint: modeHint,
                reasoningPrefix: "已使用本地规则解析"
            )
        }

        if preferences.aiProvider.requiresAPIKey && trimmedKey.isEmpty {
            return LocalFallbackParser.parse(
                text: trimmed,
                ocrText: ocrText,
                modeHint: modeHint,
                reasoningPrefix: "未填写 \(preferences.aiProvider.displayName) Key，已回退本地解析"
            )
        }

        do {
            let prompt = buildUserPrompt(
                text: trimmed,
                ocrText: ocrText,
                modeHint: modeHint,
                calibration: calibration,
                now: now
            )

            let rawJSON: String
            switch preferences.aiProvider {
            case .gemini:
                rawJSON = try await callGemini(
                    prompt: prompt,
                    imageData: imageData,
                    baseURL: preferences.aiBaseURL,
                    model: preferences.aiModel,
                    apiKey: trimmedKey
                )
            case .openAICompatible, .ollama:
                if Self.isKnownTextOnlyEndpoint(baseURL: preferences.aiBaseURL) {
                    rawJSON = try await callOpenAICompatible(
                        prompt: prompt,
                        imageData: nil,
                        baseURL: preferences.aiBaseURL,
                        model: preferences.aiModel,
                        apiKey: trimmedKey
                    )
                } else {
                    do {
                        rawJSON = try await callOpenAICompatible(
                            prompt: prompt,
                            imageData: imageData,
                            baseURL: preferences.aiBaseURL,
                            model: preferences.aiModel,
                            apiKey: trimmedKey
                        )
                    } catch {
                        // Retry with embedded OCR text only if a multimodal request fails on a text-only model.
                        if imageData != nil {
                            rawJSON = try await callOpenAICompatible(
                                prompt: prompt,
                                imageData: nil,
                                baseURL: preferences.aiBaseURL,
                                model: preferences.aiModel,
                                apiKey: trimmedKey
                            )
                        } else {
                            throw error
                        }
                    }
                }
            case .offlineOnly:
                rawJSON = ""
            }

            var decoded = try decodeCaptureJSON(rawJSON)
            decoded.usedAI = true
            if modeHint == .forceTask { decoded.kind = .task }
            if modeHint == .forceNote { decoded.kind = .note }
            if decoded.kind == .task && decoded.microSteps.isEmpty {
                decoded.microSteps = LocalFallbackParser.defaultMicroSteps(for: decoded.title, category: decoded.category)
            }
            return decoded
        } catch {
            return LocalFallbackParser.parse(
                text: trimmed,
                ocrText: ocrText,
                modeHint: modeHint,
                reasoningPrefix: "AI 请求失败（\(error.localizedDescription)），已回退本地解析"
            )
        }
    }

    public func testConnection(preferences: AppPreferences, apiKey: String?) async throws -> String {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if preferences.aiProvider == .offlineOnly {
            return "纯离线模式就绪（使用 Vision OCR + 本地启发式规则）。"
        }
        if preferences.aiProvider.requiresAPIKey && trimmedKey.isEmpty {
            throw AIServiceError.missingAPIKey(preferences.aiProvider)
        }

        let pingPrompt = """
        Reply strictly with JSON: {"kind":"note","title":"连接测试成功","notes":"ok","noteCategory":"memo","tags":["test"],"summary":"ok","reasoning":"connection ok"}
        """

        let raw: String
        switch preferences.aiProvider {
        case .gemini:
            raw = try await callGemini(
                prompt: pingPrompt,
                imageData: nil,
                baseURL: preferences.aiBaseURL,
                model: preferences.aiModel,
                apiKey: trimmedKey
            )
        case .openAICompatible, .ollama:
            raw = try await callOpenAICompatible(
                prompt: pingPrompt,
                imageData: nil,
                baseURL: preferences.aiBaseURL,
                model: preferences.aiModel,
                apiKey: trimmedKey
            )
        case .offlineOnly:
            raw = "{}"
        }

        let parsed = try decodeCaptureJSON(raw)
        return "连接成功：\(preferences.aiModel)（\(parsed.title)）"
    }

    // MARK: - Live Available Models Fetch

    public func fetchAvailableModels(preferences: AppPreferences, apiKey: String?) async throws -> [String] {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch preferences.aiProvider {
        case .offlineOnly:
            return AIProviderKind.offlineOnly.recommendedModels
        case .gemini:
            if trimmedKey.isEmpty { throw AIServiceError.missingAPIKey(.gemini) }
            let base = preferences.aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let effectiveBase = base.isEmpty ? AIProviderKind.gemini.defaultBaseURL : base
            guard var components = URLComponents(string: "\(effectiveBase)/models") else {
                throw AIServiceError.invalidEndpoint(effectiveBase)
            }
            components.queryItems = [URLQueryItem(name: "key", value: trimmedKey)]
            guard let url = components.url else { throw AIServiceError.invalidEndpoint(effectiveBase) }
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, response) = try await session.data(for: req)
            try validateHTTP(response: response, data: data)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = json["models"] as? [[String: Any]] else {
                throw AIServiceError.invalidResponse("Gemini models 响应格式异常")
            }
            let ids = models.compactMap { item -> String? in
                guard let name = item["name"] as? String else { return nil }
                let methods = item["supportedGenerationMethods"] as? [String] ?? []
                if !methods.isEmpty && !methods.contains("generateContent") { return nil }
                return name.hasPrefix("models/") ? String(name.dropFirst("models/".count)) : name
            }
            return Array(Set(ids)).sorted()
        case .openAICompatible, .ollama:
            if preferences.aiProvider.requiresAPIKey && trimmedKey.isEmpty {
                throw AIServiceError.missingAPIKey(preferences.aiProvider)
            }
            let base = preferences.aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let effectiveBase = base.isEmpty ? preferences.aiProvider.defaultBaseURL : base
            let endpoint = effectiveBase.hasSuffix("/models") ? effectiveBase : "\(effectiveBase)/models"
            guard let url = URL(string: endpoint) else { throw AIServiceError.invalidEndpoint(endpoint) }
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            if !trimmedKey.isEmpty {
                req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }
            let (data, response) = try await session.data(for: req)
            try validateHTTP(response: response, data: data)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = json["data"] as? [[String: Any]] else {
                throw AIServiceError.invalidResponse("models 响应缺少 data 数组")
            }
            let ids = list.compactMap { $0["id"] as? String }
            return Array(Set(ids)).sorted()
        }
    }

    // MARK: - School Timetable Webpage Extraction

    public func extractTimetableFromWebpage(
        pageText: String,
        pageURL: String?,
        pageScreenshotPNG: Data?,
        preferences: AppPreferences,
        apiKey: String?
    ) async -> TimetableAIExtractionResult {
        let trimmedText = normalizePageText(pageText)
        let ocrText = (pageScreenshotPNG != nil && trimmedText.count < 120)
            ? OCRService.recognizeText(from: pageScreenshotPNG!)
            : ""
        let combinedFallback = [trimmedText, ocrText].filter { !$0.isEmpty }.joined(separator: "\n")
        let promptPageText: String = {
            if ocrText.isEmpty { return trimmedText }
            if trimmedText.isEmpty { return ocrText }
            return "\(trimmedText)\n\n【截图本地 OCR 补充文本】\n\(ocrText)"
        }()
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if preferences.aiProvider == .offlineOnly {
            let slots = TimetableTextFallbackParser.parse(text: combinedFallback)
            return TimetableAIExtractionResult(
                slots: slots,
                usedAI: false,
                summaryNote: "当前为纯离线模式，已用本地表格规则识别 \(slots.count) 节课程。"
            )
        }

        if preferences.aiProvider.requiresAPIKey && trimmedKey.isEmpty {
            let slots = TimetableTextFallbackParser.parse(text: combinedFallback)
            return TimetableAIExtractionResult(
                slots: slots,
                usedAI: false,
                summaryNote: "未配置 \(preferences.aiProvider.displayName) API Key，已用本地规则提取 \(slots.count) 节；配置 API Key 后支持任意教务网页表格与截图识别。"
            )
        }

        let prompt = buildTimetableExtractionPrompt(pageText: promptPageText, pageURL: pageURL)

        do {
            let rawJSON: String
            switch preferences.aiProvider {
            case .gemini:
                rawJSON = try await callGemini(
                    prompt: prompt,
                    imageData: pageScreenshotPNG,
                    baseURL: preferences.aiBaseURL,
                    model: preferences.aiModel,
                    apiKey: trimmedKey
                )
            case .openAICompatible, .ollama:
                if Self.isKnownTextOnlyEndpoint(baseURL: preferences.aiBaseURL) {
                    rawJSON = try await callOpenAICompatible(
                        prompt: prompt,
                        imageData: nil,
                        baseURL: preferences.aiBaseURL,
                        model: preferences.aiModel,
                        apiKey: trimmedKey
                    )
                } else {
                    do {
                        rawJSON = try await callOpenAICompatible(
                            prompt: prompt,
                            imageData: pageScreenshotPNG,
                            baseURL: preferences.aiBaseURL,
                            model: preferences.aiModel,
                            apiKey: trimmedKey
                        )
                    } catch {
                        if pageScreenshotPNG != nil {
                            rawJSON = try await callOpenAICompatible(
                                prompt: prompt,
                                imageData: nil,
                                baseURL: preferences.aiBaseURL,
                                model: preferences.aiModel,
                                apiKey: trimmedKey
                            )
                        } else {
                            throw error
                        }
                    }
                }
            case .offlineOnly:
                rawJSON = "{}"
            }

            let decoded = try decodeTimetableExtractionJSON(rawJSON)
            let studyCount = decoded.filter(\.isStudyPeriod).count
            return TimetableAIExtractionResult(
                slots: decoded,
                usedAI: true,
                summaryNote: "AI（\(preferences.aiModel)）已识别 \(decoded.count) 节课程（含 \(studyCount) 节自习/晚自习可写作业时段）。"
            )
        } catch {
            let slots = TimetableTextFallbackParser.parse(text: combinedFallback)
            return TimetableAIExtractionResult(
                slots: slots,
                usedAI: false,
                summaryNote: "AI 识别课表失败（\(error.localizedDescription)），已回退本地规则提取 \(slots.count) 节。"
            )
        }
    }

    public func decodeTimetableExtractionJSON(_ rawText: String) throws -> [CourseSlot] {
        let cleaned = Self.extractJSONObject(from: rawText)
        guard let data = cleaned.data(using: .utf8) else {
            throw AIServiceError.invalidResponse("非 UTF-8 内容")
        }
        let dto = try JSONDecoder().decode(TimetableExtractionResponseDTO.self, from: data)

        var seen: Set<String> = []
        var result: [CourseSlot] = []

        for item in dto.courses {
            let cleanName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else { continue }
            let weekday = max(1, min(7, item.weekday ?? 1))
            guard let start = parseHourMinute(item.startTime), let end = parseHourMinute(item.endTime) else {
                continue
            }
            let startMins = start.hour * 60 + start.minute
            let endMins = end.hour * 60 + end.minute
            guard endMins > startMins else { continue }

            let isStudy = (item.isStudyPeriod ?? false) || CourseSlot.isLikelyStudyPeriod(name: cleanName)
            let parity = WeekParity(rawValue: item.weekParity?.lowercased() ?? "") ?? .all
            let key = "\(weekday)-\(start.hour):\(start.minute)-\(cleanName.lowercased())"
            guard seen.insert(key).inserted else { continue }

            result.append(
                CourseSlot(
                    name: cleanName,
                    weekday: weekday,
                    startHour: start.hour,
                    startMinute: start.minute,
                    endHour: end.hour,
                    endMinute: end.minute,
                    location: item.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    teacher: item.teacher?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    isStudyPeriod: isStudy,
                    weekParity: parity
                )
            )
        }

        return result.sorted {
            if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
            return $0.startMinutesFromMidnight < $1.startMinutesFromMidnight
        }
    }

    private func buildTimetableExtractionPrompt(pageText: String, pageURL: String?) -> String {
        """
        你是教务系统课表解析专家。网页地址：\(pageURL ?? "未知")
        请从下面教务系统课表页面文本（多为表格行列，列以 | 分隔）以及附带的课表截图中，提取每周全部课程与自习安排。

        严格输出 JSON 对象（不要包含多余说明文字）：
        {
          "courses": [
            {
              "name": "课程名称（如 IB Physics HL / 语文 / 晚自习 / 自习课）",
              "weekday": 1到7的整数(1=周一, 2=周二, 3=周三, 4=周四, 5=周五, 6=周六, 7=周日),
              "startTime": "HH:mm 24小时制，如 08:00",
              "endTime": "HH:mm 24小时制，如 08:45",
              "location": "教室/地点，未知填空字符串",
              "teacher": "教师姓名，未知填空字符串",
              "isStudyPeriod": true或false(凡是晚自习、自习、Study Hall、Self-Study、空堂自习填true，正常授课填false),
              "weekParity": "all" | "odd" | "even"
            }
          ]
        }

        注意：
        1. 如果表格只给了第几节（如“第1节”、“第2节”）而页面上没有具体几点几分，请结合截图中常见作息（或按标准中学作息：第1节 08:00-08:40，第2节 08:50-09:30，以此类推，晚自习 19:00-21:30）合理补全 HH:mm。
        2. 一定要把“晚自习”、“自习课”、“Study Hall”识别出来并设 isStudyPeriod: true，这样系统会自动把它当作可写作业时间。

        教务系统页面文本：
        \(pageText.isEmpty ? "（文本为空，请直接从课表截图中读取）" : pageText)
        """
    }

    private func parseHourMinute(_ raw: String?) -> (hour: Int, minute: Int)? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m) else {
            return nil
        }
        return (h, m)
    }

    // MARK: - ManageBac Webpage Content Understanding

    public func extractManageBacDDLs(
        pageText: String,
        pageURL: String?,
        pageScreenshotPNG: Data?,
        preferences: AppPreferences,
        apiKey: String?,
        now: Date = Date()
    ) async -> ManageBacAIExtractionResult {
        let trimmedText = normalizePageText(pageText)
        let ocrText = (pageScreenshotPNG != nil && trimmedText.count < 120)
            ? OCRService.recognizeText(from: pageScreenshotPNG!)
            : ""
        let combinedFallbackText = [trimmedText, ocrText]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let promptPageText: String = {
            if ocrText.isEmpty { return trimmedText }
            if trimmedText.isEmpty { return ocrText }
            return "\(trimmedText)\n\n【截图本地 OCR 补充文本】\n\(ocrText)"
        }()

        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if preferences.aiProvider == .offlineOnly {
            let fallback = ManageBacTextFallbackParser.parse(pageText: combinedFallbackText, pageURL: pageURL, now: now)
            return ManageBacAIExtractionResult(
                items: fallback,
                usedAI: false,
                summaryNote: "当前为纯离线模式，已用本地规则提取 \(fallback.count) 项。配置 Gemini / OpenAI / Ollama 后可获得更强的网页语义理解。"
            )
        }

        if preferences.aiProvider.requiresAPIKey && trimmedKey.isEmpty {
            let fallback = ManageBacTextFallbackParser.parse(pageText: combinedFallbackText, pageURL: pageURL, now: now)
            return ManageBacAIExtractionResult(
                items: fallback,
                usedAI: false,
                summaryNote: "未配置 \(preferences.aiProvider.displayName) API Key，已用本地规则提取 \(fallback.count) 项；请在「设置 > AI 引擎」填写 Key。"
            )
        }

        let prompt = buildManageBacExtractionPrompt(pageText: promptPageText, pageURL: pageURL, now: now)

        do {
            let rawJSON: String
            switch preferences.aiProvider {
            case .gemini:
                rawJSON = try await callGemini(
                    prompt: prompt,
                    imageData: pageScreenshotPNG,
                    baseURL: preferences.aiBaseURL,
                    model: preferences.aiModel,
                    apiKey: trimmedKey
                )
            case .openAICompatible, .ollama:
                if Self.isKnownTextOnlyEndpoint(baseURL: preferences.aiBaseURL) {
                    rawJSON = try await callOpenAICompatible(
                        prompt: prompt,
                        imageData: nil,
                        baseURL: preferences.aiBaseURL,
                        model: preferences.aiModel,
                        apiKey: trimmedKey
                    )
                } else {
                    do {
                        rawJSON = try await callOpenAICompatible(
                            prompt: prompt,
                            imageData: pageScreenshotPNG,
                            baseURL: preferences.aiBaseURL,
                            model: preferences.aiModel,
                            apiKey: trimmedKey
                        )
                    } catch {
                        // Retry without screenshot if selected OpenAI-compatible/Ollama model is text-only.
                        if pageScreenshotPNG != nil {
                            rawJSON = try await callOpenAICompatible(
                                prompt: prompt,
                                imageData: nil,
                                baseURL: preferences.aiBaseURL,
                                model: preferences.aiModel,
                                apiKey: trimmedKey
                            )
                        } else {
                            throw error
                        }
                    }
                }
            case .offlineOnly:
                rawJSON = "{}"
            }

            let decoded = try decodeManageBacExtractionJSON(rawJSON, fallbackURL: pageURL, now: now)
            return ManageBacAIExtractionResult(
                items: decoded,
                usedAI: true,
                summaryNote: "AI（\(preferences.aiModel)）已从当前网页理解并提取 \(decoded.count) 项 DDL。"
            )
        } catch {
            let fallback = ManageBacTextFallbackParser.parse(pageText: combinedFallbackText, pageURL: pageURL, now: now)
            return ManageBacAIExtractionResult(
                items: fallback,
                usedAI: false,
                summaryNote: "AI 网页解析失败（\(error.localizedDescription)），已回退本地规则提取 \(fallback.count) 项。"
            )
        }
    }

    public func decodeManageBacExtractionJSON(
        _ rawText: String,
        fallbackURL: String? = nil,
        now: Date = Date()
    ) throws -> [ManageBacItem] {
        let cleaned = Self.extractJSONObject(from: rawText)
        guard let data = cleaned.data(using: .utf8) else {
            throw AIServiceError.invalidResponse("非 UTF-8 内容")
        }

        let dto: ManageBacExtractionResponseDTO
        do {
            dto = try JSONDecoder().decode(ManageBacExtractionResponseDTO.self, from: data)
        } catch {
            throw AIServiceError.invalidResponse(error.localizedDescription)
        }

        let calendar = Calendar.current
        var seen: Set<String> = []
        var items: [ManageBacItem] = []

        for rawItem in dto.items {
            let cleanTitle = rawItem.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty else { continue }

            let subject = (rawItem.subject?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "ManageBac"
            let details = rawItem.details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let dueDate = parseExtractionDate(rawItem.dueDateISO, now: now, calendar: calendar)
                ?? calendar.date(byAdding: .day, value: 3, to: now)
                ?? now

            let resolvedType: AcademicWorkType
            let heuristic = ManageBacClassifier.classify(title: cleanTitle, details: details, categories: [subject])
            if heuristic == .nonTaskScore {
                resolvedType = .nonTaskScore
            } else if let explicit = rawItem.workType.flatMap({ AcademicWorkType(rawValue: $0) }) {
                // Guard against AI tagging IA / Lab Report as examOrQuiz
                if heuristic == .majorDeliverable && explicit == .examOrQuiz {
                    resolvedType = .majorDeliverable
                } else {
                    resolvedType = explicit
                }
            } else {
                resolvedType = heuristic
            }

            let dayStamp = Int(calendar.startOfDay(for: dueDate).timeIntervalSince1970)
            let uid = "mb-ai-\(subject.lowercased())-\(cleanTitle.lowercased())-\(dayStamp)"
            guard seen.insert(uid).inserted else { continue }

            items.append(
                ManageBacItem(
                    externalUID: uid,
                    title: cleanTitle,
                    subject: subject,
                    details: details,
                    dueDate: dueDate,
                    url: rawItem.url ?? fallbackURL,
                    workType: resolvedType,
                    source: .webScrape,
                    lastSyncedAt: now
                )
            )
        }

        return items.sorted { $0.dueDate < $1.dueDate }
    }

    private func buildManageBacExtractionPrompt(pageText: String, pageURL: String?, now: Date) -> String {
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd EEEE"

        return """
        你是 ManageBac 学术日程解析专家。当前本地时间：\(iso.string(from: now))（\(df.string(from: now))，时区 \(TimeZone.current.identifier)）。
        网页地址：\(pageURL ?? "未知")

        请结合附带的网页文本（以及如有附带的网页截图），提取所有未来的作业、考试、测验、Project、Essay、Presentation、Lab Report、IA/EE/TOK 截止日期（DDL）。忽略纯导航菜单、页脚、已过去很久且无用的杂项。

        严格输出 JSON 对象（不要输出多余解释文字）：
        {
          "items": [
            {
              "title": "任务或考试名称（去掉多余前缀）",
              "subject": "课程科目名称（如 IB Physics HL / Math AA HL，未知填 ManageBac）",
              "dueDateISO": "ISO8601格式日期时间，若页面只有日期则填 YYYY-MM-DD",
              "workType": "examOrQuiz" | "majorDeliverable" | "homework" | "generalEvent" | "nonTaskScore",
              "details": "关键要求、页数/字数/考点说明，没有则为空字符串",
              "url": "若页面有明确任务链接则填，否则 null"
            }
          ],
          "note": "简短提取说明"
        }

        workType 分类规则（非常重要）：
        - "nonTaskScore": 任何非具体交付任务的打分栏，如 Class Performance、Participation、Attendance、Behavior、Effort、Term/Semester/Overall Grade、Report Card、课堂表现、平时分、出勤、总评（请直接标为 nonTaskScore 或跳过不提取）。
        - "examOrQuiz": 任何考试、测验、Quiz、Test、Midterm、Final、Mock、Paper 1/2/3、听写、口语考试。
        - "majorDeliverable": 任何 Project、Essay、Presentation、Lab Report、Internal Assessment (IA)、Extended Essay (EE)、TOK、Research Paper、大型调查报告。
        - "homework": 普通日常作业、练习题、阅读任务。
        - "generalEvent": 校会、放假、运动会、家长会等非学业交付事件。

        网页渲染文本内容：
        \(pageText.isEmpty ? "（网页文本为空，请直接从截图中读取 DDL 列表）" : pageText)
        """
    }

    private func normalizePageText(_ raw: String) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return String(joined.prefix(24_000))
    }

    private func parseExtractionDate(_ raw: String?, now: Date, calendar: Calendar) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = calendar.timeZone

        for fmt in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm"] {
            df.dateFormat = fmt
            if let d = df.date(from: trimmed) { return d }
        }

        df.dateFormat = "yyyy-MM-dd"
        if let day = df.date(from: String(trimmed.prefix(10))) {
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
        }
        return nil
    }

    // MARK: - Prompt & JSON Decoding

    private func buildUserPrompt(
        text: String,
        ocrText: String,
        modeHint: CaptureModeHint,
        calibration: CalibrationSnapshot,
        now: Date
    ) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = .current
        let nowString = isoFormatter.string(from: now)

        let hintInstruction: String
        switch modeHint {
        case .auto:
            hintInstruction = "自动判断输入更适合归类为行动任务(task)还是灵感/消费/书影音/摘录/随记(note)。"
        case .forceTask:
            hintInstruction = "用户已明确指定这是一条行动任务，kind 必须为 \"task\"。"
        case .forceNote:
            hintInstruction = "用户已明确指定这是一条笔记归档，kind 必须为 \"note\"。"
        }

        var inputParts: [String] = []
        if !text.isEmpty {
            inputParts.append("用户输入文本：\n\(text)")
        }
        if !ocrText.isEmpty {
            inputParts.append("图片本地 OCR 识别文本：\n\(ocrText)")
        }
        if inputParts.isEmpty {
            inputParts.append("用户仅提供了一张图片，请直接结合视觉内容理解。")
        }

        return """
        你是 FluxPace 的个人效率与防拖延助手。当前本地时间：\(nowString)。
        用户历史时间校准画像：\(calibration.promptSummary)
        \(hintInstruction)

        请严格输出一个 JSON 对象（不要包含 Markdown 代码块之外的多余解释），字段如下：
        {
          "kind": "task" | "note",
          "title": "简短清晰的中文标题（不超过24字）",
          "notes": "补充说明或上下文整理",
          "category": "coding" | "writing" | "communication" | "design" | "learning" | "admin" | "life",
          "priority": 0 | 1 | 2 | 3,
          "energyLevel": "deep" | "medium" | "light",
          "estimatedMinutes": 15到180之间的整数(基于常规复杂度给出的基准预估，不要重复乘校准系数),
          "microSteps": ["降低启动阻力的第1个极小行动", "第2步", "第3步"],
          "deadlineISO": "可选，若用户提到截止时间则填 ISO8601 时间，否则 null",
          "noteCategory": "idea" | "expense" | "media" | "excerpt" | "memo",
          "tags": ["标签1", "标签2"],
          "amount": "若为消费记账则填金额如 ¥48.0，否则 null",
          "summary": "如果是 note，提炼1-2句要点总结",
          "reasoning": "简短说明分类与拆解依据（不超过30字）"
        }

        待处理输入：
        \(inputParts.joined(separator: "\n\n"))
        """
    }

    public func decodeCaptureJSON(_ rawText: String) throws -> CaptureResult {
        let cleaned = Self.extractJSONObject(from: rawText)
        guard let data = cleaned.data(using: .utf8) else {
            throw AIServiceError.invalidResponse("非 UTF-8 内容")
        }

        let dto: RawCaptureDTO
        do {
            dto = try JSONDecoder().decode(RawCaptureDTO.self, from: data)
        } catch {
            throw AIServiceError.invalidResponse(error.localizedDescription)
        }

        let kind = CaptureKind(rawValue: dto.kind?.lowercased() ?? "") ?? .task
        let category = TaskCategory(rawValue: dto.category?.lowercased() ?? "") ?? .coding
        let priority = TaskPriority(rawValue: dto.priority ?? 1) ?? .normal
        let energy = EnergyLevel(rawValue: dto.energyLevel?.lowercased() ?? "") ?? category.defaultEnergyLevel
        let noteCategory = NoteCategory(rawValue: dto.noteCategory?.lowercased() ?? "") ?? .memo

        let title = (dto.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "未命名事项"
        let steps = (dto.microSteps ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return CaptureResult(
            kind: kind,
            title: title,
            notes: dto.notes ?? "",
            category: category,
            priority: priority,
            energyLevel: energy,
            estimatedMinutes: max(10, min(240, dto.estimatedMinutes ?? 30)),
            microSteps: steps,
            deadlineISO: dto.deadlineISO,
            noteCategory: noteCategory,
            tags: dto.tags ?? [],
            amount: dto.amount,
            summary: dto.summary ?? "",
            reasoning: dto.reasoning ?? "AI 已自动解析",
            usedAI: true
        )
    }

    public static func isKnownTextOnlyEndpoint(baseURL: String) -> Bool {
        baseURL.lowercased().contains("api.deepseek.com")
    }

    public static func extractJSONObject(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let lastFence = text.range(of: "```", options: .backwards) {
                text = String(text[..<lastFence.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") , start <= end {
            return String(text[start...end])
        }
        return text
    }

    // MARK: - Provider Transports

    private func callGemini(
        prompt: String,
        imageData: Data?,
        baseURL: String,
        model: String,
        apiKey: String
    ) async throws -> String {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let effectiveBase = base.isEmpty ? AIProviderKind.gemini.defaultBaseURL : base
        let effectiveModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AIProviderKind.gemini.defaultModel : model

        guard var components = URLComponents(string: "\(effectiveBase)/models/\(effectiveModel):generateContent") else {
            throw AIServiceError.invalidEndpoint(effectiveBase)
        }
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        guard let url = components.url else {
            throw AIServiceError.invalidEndpoint(effectiveBase)
        }

        var parts: [[String: Any]] = [["text": prompt]]
        if let imageData {
            parts.append([
                "inline_data": [
                    "mime_type": "image/png",
                    "data": imageData.base64EncodedString()
                ]
            ])
        }

        let payload: [String: Any] = [
            "contents": [["parts": parts]],
            "generationConfig": [
                "temperature": 0.2,
                "responseMimeType": "application/json"
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let resParts = content["parts"] as? [[String: Any]],
              let text = resParts.compactMap({ $0["text"] as? String }).first else {
            throw AIServiceError.invalidResponse("Gemini 未返回 candidates文本")
        }
        return text
    }

    private func callOpenAICompatible(
        prompt: String,
        imageData: Data?,
        baseURL: String,
        model: String,
        apiKey: String
    ) async throws -> String {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let effectiveBase = base.isEmpty ? AIProviderKind.openAICompatible.defaultBaseURL : base
        let endpoint = effectiveBase.hasSuffix("/chat/completions") ? effectiveBase : "\(effectiveBase)/chat/completions"

        guard let url = URL(string: endpoint) else {
            throw AIServiceError.invalidEndpoint(endpoint)
        }

        let userContent: Any
        if let imageData {
            let base64 = imageData.base64EncodedString()
            userContent = [
                ["type": "text", "text": prompt],
                ["type": "image_url", "image_url": ["url": "data:image/png;base64,\(base64)"]]
            ]
        } else {
            userContent = prompt
        }

        let payload: [String: Any] = [
            "model": model.isEmpty ? AIProviderKind.openAICompatible.defaultModel : model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": "You output valid JSON only."],
                ["role": "user", "content": userContent]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AIServiceError.invalidResponse("OpenAI 兼容接口未返回 choices.message.content")
        }
        return content
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(http.statusCode, String(body.prefix(240)))
        }
    }
}

private struct RawCaptureDTO: Decodable {
    let kind: String?
    let title: String?
    let notes: String?
    let category: String?
    let priority: Int?
    let energyLevel: String?
    let estimatedMinutes: Int?
    let microSteps: [String]?
    let deadlineISO: String?
    let noteCategory: String?
    let tags: [String]?
    let amount: String?
    let summary: String?
    let reasoning: String?
}

public struct ManageBacAIExtractionResult: Sendable, Hashable {
    public let items: [ManageBacItem]
    public let usedAI: Bool
    public let summaryNote: String

    public init(items: [ManageBacItem], usedAI: Bool, summaryNote: String) {
        self.items = items
        self.usedAI = usedAI
        self.summaryNote = summaryNote
    }
}

private struct ManageBacExtractionResponseDTO: Decodable {
    let items: [ManageBacExtractedItemDTO]
    let note: String?
}

private struct ManageBacExtractedItemDTO: Decodable {
    let title: String
    let subject: String?
    let dueDateISO: String?
    let workType: String?
    let details: String?
    let url: String?
}

// MARK: - Local Offline Fallback Parser

public enum LocalFallbackParser {
    public static func parse(
        text: String,
        ocrText: String = "",
        modeHint: CaptureModeHint = .auto,
        reasoningPrefix: String = "本地智能规则解析"
    ) -> CaptureResult {
        let combined = [text, ocrText]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        let sourceText = combined.isEmpty ? "截图待整理事项" : combined
        let lower = sourceText.lowercased()

        let amount = extractAmount(from: sourceText)
        let isExpense = amount != nil && (lower.contains("买") || lower.contains("花") || lower.contains("付") || lower.contains("消费") || lower.contains("¥") || lower.contains("元"))
        let isNoteKeyword = lower.contains("灵感") || lower.contains("想法") || lower.contains("摘录") || lower.contains("推荐") || lower.contains("书") || lower.contains("电影") || lower.contains("笔记") || lower.contains("http")

        let resolvedKind: CaptureKind
        switch modeHint {
        case .forceTask: resolvedKind = .task
        case .forceNote: resolvedKind = .note
        case .auto:
            resolvedKind = (isExpense || isNoteKeyword) ? .note : .task
        }

        let firstLine = sourceText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? sourceText
        let title = String(firstLine.prefix(28))

        if resolvedKind == .note {
            let noteCat: NoteCategory
            if isExpense {
                noteCat = .expense
            } else if lower.contains("书") || lower.contains("电影") || lower.contains("剧") || lower.contains("播客") {
                noteCat = .media
            } else if lower.contains("灵感") || lower.contains("点子") || lower.contains("idea") {
                noteCat = .idea
            } else if lower.contains("http") || lower.contains("摘录") || lower.contains("“") {
                noteCat = .excerpt
            } else {
                noteCat = .memo
            }

            let tags = extractTags(from: sourceText, defaultTag: noteCat.displayName)
            return CaptureResult(
                kind: .note,
                title: title,
                notes: sourceText,
                noteCategory: noteCat,
                tags: tags,
                amount: amount,
                summary: String(sourceText.prefix(120)),
                reasoning: "\(reasoningPrefix) · 归类为\(noteCat.displayName)",
                usedAI: false
            )
        }

        let category = inferCategory(from: lower)
        let priority = inferPriority(from: lower)
        let estimatedMinutes = extractDurationMinutes(from: lower) ?? defaultMinutes(for: category)
        let deadlineISO = inferDeadlineISO(from: lower)
        let steps = defaultMicroSteps(for: title, category: category)

        return CaptureResult(
            kind: .task,
            title: title,
            notes: sourceText == title ? "" : sourceText,
            category: category,
            priority: priority,
            energyLevel: category.defaultEnergyLevel,
            estimatedMinutes: estimatedMinutes,
            microSteps: steps,
            deadlineISO: deadlineISO,
            reasoning: "\(reasoningPrefix) · 预估 \(estimatedMinutes) 分钟",
            usedAI: false
        )
    }

    public static func defaultMicroSteps(for title: String, category: TaskCategory) -> [String] {
        switch category {
        case .coding:
            return ["打开对应仓库/文件定位上下文", "完成「\(String(title.prefix(12)))」核心实现", "本地运行验证并收尾"]
        case .writing:
            return ["列出 3 个核心要点提纲", "快速写完初稿不纠结措辞", "通读润色并定稿"]
        case .communication:
            return ["整理要沟通的关键问题/结论", "发出消息或完成沟通", "记录后续行动项"]
        case .learning:
            return ["打开资料并设定专注目标", "精读核心章节并记下 2 条笔记", "回顾总结关键收获"]
        default:
            return ["准备所需材料并进入环境", "推进「\(String(title.prefix(12)))」主体部分", "快速检查确认完成"]
        }
    }

    private static func inferCategory(from lower: String) -> TaskCategory {
        if lower.contains("bug") || lower.contains("pr") || lower.contains("代码") || lower.contains("接口") || lower.contains("开发") || lower.contains("fix") || lower.contains("refactor") || lower.contains("swift") {
            return .coding
        }
        if lower.contains("周报") || lower.contains("文档") || lower.contains("文章") || lower.contains("写") || lower.contains("报告") || lower.contains("ppt") {
            return .writing
        }
        if lower.contains("回复") || lower.contains("邮件") || lower.contains("微信") || lower.contains("飞书") || lower.contains("同步") || lower.contains("会议") || lower.contains("约") {
            return .communication
        }
        if lower.contains("设计") || lower.contains("ui") || lower.contains("figma") || lower.contains("海报") || lower.contains("原型") {
            return .design
        }
        if lower.contains("学习") || lower.contains("看书") || lower.contains("课程") || lower.contains("论文") || lower.contains("调研") {
            return .learning
        }
        if lower.contains("取快递") || lower.contains("买菜") || lower.contains("体检") || lower.contains("缴费") || lower.contains("健身") {
            return .life
        }
        return .admin
    }

    private static func inferPriority(from lower: String) -> TaskPriority {
        if lower.contains("紧急") || lower.contains("马上") || lower.contains("asap") || lower.contains("urgent") || lower.contains("立刻") {
            return .urgent
        }
        if lower.contains("重要") || lower.contains("今天必须") || lower.contains("今晚") || lower.contains("ddl") || lower.contains("deadline") {
            return .high
        }
        return .normal
    }

    private static func defaultMinutes(for category: TaskCategory) -> Int {
        switch category {
        case .coding, .design: return 45
        case .writing, .learning: return 40
        case .communication, .admin, .life: return 20
        }
    }

    private static func extractDurationMinutes(from lower: String) -> Int? {
        if let hourMatch = firstMatch(pattern: #"(\d+(?:\.\d+)?)\s*(?:小时|h|hr|hours)"#, in: lower),
           let hours = Double(hourMatch) {
            return max(10, min(240, Int((hours * 60.0).rounded())))
        }
        if let minMatch = firstMatch(pattern: #"(\d+)\s*(?:分钟|min|m\b)"#, in: lower),
           let mins = Int(minMatch) {
            return max(10, min(240, mins))
        }
        return nil
    }

    private static func extractAmount(from text: String) -> String? {
        if let match = firstMatch(pattern: #"([¥$￥]\s*\d+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?\s*元)"#, in: text) {
            return match.replacingOccurrences(of: " ", with: "")
        }
        return nil
    }

    private static func extractTags(from text: String, defaultTag: String) -> [String] {
        var tags: [String] = []
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        if let regex = try? NSRegularExpression(pattern: #"#([\p{L}\p{N}_-]+)"#) {
            for match in regex.matches(in: text, range: nsRange) {
                if let r = Range(match.range(at: 1), in: text) {
                    tags.append(String(text[r]))
                }
            }
        }
        if tags.isEmpty {
            tags.append(defaultTag)
        }
        return Array(NSOrderedSet(array: tags)) as? [String] ?? tags
    }

    private static func inferDeadlineISO(from lower: String, now: Date = Date()) -> String? {
        let calendar = Calendar.current
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current

        if lower.contains("今天") || lower.contains("今晚") || lower.contains("today") {
            let endOfToday = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now) ?? now
            return formatter.string(from: endOfToday)
        }
        if lower.contains("明天") || lower.contains("tomorrow") {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            let endOfTomorrow = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: tomorrow) ?? tomorrow
            return formatter.string(from: endOfTomorrow)
        }
        return nil
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }
}


public struct TimetableAIExtractionResult: Sendable, Hashable {
    public let slots: [CourseSlot]
    public let usedAI: Bool
    public let summaryNote: String

    public init(slots: [CourseSlot], usedAI: Bool, summaryNote: String) {
        self.slots = slots
        self.usedAI = usedAI
        self.summaryNote = summaryNote
    }
}

private struct TimetableExtractionResponseDTO: Decodable {
    let courses: [TimetableExtractedCourseDTO]
}

private struct TimetableExtractedCourseDTO: Decodable {
    let name: String
    let weekday: Int?
    let startTime: String?
    let endTime: String?
    let location: String?
    let teacher: String?
    let isStudyPeriod: Bool?
    let weekParity: String?
}

public enum TimetableTextFallbackParser {
    public static func parse(text: String) -> [CourseSlot] {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var slots: [CourseSlot] = []
        let timeRegex = try? NSRegularExpression(pattern: #"(\d{1,2}):(\d{2})\s*[-–~]\s*(\d{1,2}):(\d{2})"#)

        for line in lines {
            guard let regex = timeRegex else { continue }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  match.numberOfRanges == 5,
                  let sh = Range(match.range(at: 1), in: line).flatMap({ Int(line[$0]) }),
                  let sm = Range(match.range(at: 2), in: line).flatMap({ Int(line[$0]) }),
                  let eh = Range(match.range(at: 3), in: line).flatMap({ Int(line[$0]) }),
                  let em = Range(match.range(at: 4), in: line).flatMap({ Int(line[$0]) }),
                  (eh * 60 + em) > (sh * 60 + sm) else {
                continue
            }

            let weekday = detectWeekday(in: line) ?? 1
            let cleanedName = regex.stringByReplacingMatches(in: line, range: range, withTemplate: " ")
                .replacingOccurrences(of: "|", with: " ")
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")

            guard !cleanedName.isEmpty else { continue }
            slots.append(
                CourseSlot(
                    name: String(cleanedName.prefix(32)),
                    weekday: weekday,
                    startHour: sh,
                    startMinute: sm,
                    endHour: eh,
                    endMinute: em
                )
            )
        }
        return slots
    }

    private static func detectWeekday(in line: String) -> Int? {
        let mapping: [(String, Int)] = [
            ("周一", 1), ("星期一", 1), ("mon", 1),
            ("周二", 2), ("星期二", 2), ("tue", 2),
            ("周三", 3), ("星期三", 3), ("wed", 3),
            ("周四", 4), ("星期四", 4), ("thu", 4),
            ("周五", 5), ("星期五", 5), ("fri", 5),
            ("周六", 6), ("星期六", 6), ("sat", 6),
            ("周日", 7), ("星期日", 7), ("星期天", 7), ("sun", 7)
        ]
        let lower = line.lowercased()
        return mapping.first { lower.contains($0.0) }?.1
    }
}

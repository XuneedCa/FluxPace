import Foundation

// MARK: - Task Classification & Time Buckets

public enum TaskCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case coding
    case writing
    case communication
    case design
    case learning
    case admin
    case life

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .coding: return "开发"
        case .writing: return "写作"
        case .communication: return "沟通"
        case .design: return "设计"
        case .learning: return "学习"
        case .admin: return "杂务"
        case .life: return "生活"
        }
    }

    public var symbolName: String {
        switch self {
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .writing: return "pencil.and.outline"
        case .communication: return "bubble.left.and.bubble.right"
        case .design: return "paintbrush"
        case .learning: return "book"
        case .admin: return "tray.full"
        case .life: return "leaf"
        }
    }

    public var colorToken: String {
        switch self {
        case .coding: return "indigo"
        case .writing: return "teal"
        case .communication: return "orange"
        case .design: return "pink"
        case .learning: return "blue"
        case .admin: return "gray"
        case .life: return "green"
        }
    }

    public var defaultEnergyLevel: EnergyLevel {
        switch self {
        case .coding, .writing, .design, .learning:
            return .deep
        case .communication:
            return .medium
        case .admin, .life:
            return .light
        }
    }
}

public enum TaskPriority: Int, Codable, CaseIterable, Sendable, Comparable, Identifiable {
    case low = 0
    case normal = 1
    case high = 2
    case urgent = 3

    public var id: Int { rawValue }

    public static func < (lhs: TaskPriority, rhs: TaskPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayName: String {
        switch self {
        case .urgent: return "紧急"
        case .high: return "高"
        case .normal: return "普通"
        case .low: return "低"
        }
    }

    public var symbolName: String {
        switch self {
        case .urgent: return "exclamationmark.2"
        case .high: return "arrow.up"
        case .normal: return "minus"
        case .low: return "arrow.down"
        }
    }
}

public enum EnergyLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case deep
    case medium
    case light

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deep: return "深度专注"
        case .medium: return "中等精力"
        case .light: return "轻松琐事"
        }
    }

    public var symbolName: String {
        switch self {
        case .deep: return "bolt.fill"
        case .medium: return "flame"
        case .light: return "cup.and.saucer"
        }
    }

    public var sortRank: Int {
        switch self {
        case .deep: return 2
        case .medium: return 1
        case .light: return 0
        }
    }
}

public enum TimeBucket: String, Codable, CaseIterable, Sendable, Identifiable {
    case morning
    case midday
    case afternoon
    case evening
    case lateNight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .morning: return "上午 (06-11)"
        case .midday: return "午间 (11-14)"
        case .afternoon: return "下午 (14-18)"
        case .evening: return "晚间 (18-22)"
        case .lateNight: return "深夜 (22-06)"
        }
    }

    public var shortName: String {
        switch self {
        case .morning: return "上午"
        case .midday: return "午间"
        case .afternoon: return "下午"
        case .evening: return "晚间"
        case .lateNight: return "深夜"
        }
    }

    public static func from(date: Date, calendar: Calendar = .current) -> TimeBucket {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 6..<11: return .morning
        case 11..<14: return .midday
        case 14..<18: return .afternoon
        case 18..<22: return .evening
        default: return .lateNight
        }
    }
}

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case inbox
    case scheduled
    case inProgress
    case completed
    case archived

    public var displayName: String {
        switch self {
        case .inbox: return "待排期"
        case .scheduled: return "已排期"
        case .inProgress: return "进行中"
        case .completed: return "已完成"
        case .archived: return "已归档"
        }
    }
}

// MARK: - Task & MicroSteps

public struct MicroStep: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var isDone: Bool
    public var estimatedMinutes: Int

    public init(
        id: UUID = UUID(),
        title: String,
        isDone: Bool = false,
        estimatedMinutes: Int = 10
    ) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.estimatedMinutes = max(1, estimatedMinutes)
    }
}

public struct FlowTask: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var notes: String
    public var category: TaskCategory
    public var priority: TaskPriority
    public var energyLevel: EnergyLevel
    public var rawEstimatedMinutes: Int
    public var calibratedMinutes: Int
    public var microSteps: [MicroStep]
    public var status: TaskStatus
    public var createdAt: Date
    public var deadline: Date?
    public var scheduledStart: Date?
    public var scheduledEnd: Date?
    public var calendarEventID: String?
    public var actualFocusedSeconds: Int
    public var rescheduleCount: Int
    public var completedAt: Date?
    public var sourceImagePath: String?
    public var scheduleReason: String?
    public var externalSourceID: String?
    public var subject: String?
    public var academicWorkType: AcademicWorkType?
    public var parentGroupID: UUID?
    public var sessionIndex: Int?
    public var totalSessions: Int?
    public var targetDay: Date?
    public var mustSpreadAcrossDistinctDays: Bool
    public var updatedAt: Date
    public var reminderID: String?
    public var dependsOnTaskIDs: [UUID]
    public var isSampleData: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        category: TaskCategory = .coding,
        priority: TaskPriority = .normal,
        energyLevel: EnergyLevel? = nil,
        rawEstimatedMinutes: Int = 30,
        calibratedMinutes: Int? = nil,
        microSteps: [MicroStep] = [],
        status: TaskStatus = .inbox,
        createdAt: Date = Date(),
        deadline: Date? = nil,
        scheduledStart: Date? = nil,
        scheduledEnd: Date? = nil,
        calendarEventID: String? = nil,
        actualFocusedSeconds: Int = 0,
        rescheduleCount: Int = 0,
        completedAt: Date? = nil,
        sourceImagePath: String? = nil,
        scheduleReason: String? = nil,
        externalSourceID: String? = nil,
        subject: String? = nil,
        academicWorkType: AcademicWorkType? = nil,
        parentGroupID: UUID? = nil,
        sessionIndex: Int? = nil,
        totalSessions: Int? = nil,
        targetDay: Date? = nil,
        mustSpreadAcrossDistinctDays: Bool = false,
        updatedAt: Date? = nil,
        reminderID: String? = nil,
        dependsOnTaskIDs: [UUID] = [],
        isSampleData: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.category = category
        self.priority = priority
        self.energyLevel = energyLevel ?? category.defaultEnergyLevel
        let clampedRaw = max(10, rawEstimatedMinutes)
        self.rawEstimatedMinutes = clampedRaw
        self.calibratedMinutes = max(10, calibratedMinutes ?? clampedRaw)
        self.microSteps = microSteps
        self.status = status
        self.createdAt = createdAt
        self.deadline = deadline
        self.scheduledStart = scheduledStart
        self.scheduledEnd = scheduledEnd
        self.calendarEventID = calendarEventID
        self.actualFocusedSeconds = max(0, actualFocusedSeconds)
        self.rescheduleCount = max(0, rescheduleCount)
        self.completedAt = completedAt
        self.sourceImagePath = sourceImagePath
        self.scheduleReason = scheduleReason
        self.externalSourceID = externalSourceID
        self.subject = subject
        self.academicWorkType = academicWorkType
        self.parentGroupID = parentGroupID
        self.sessionIndex = sessionIndex
        self.totalSessions = totalSessions
        self.targetDay = targetDay
        self.mustSpreadAcrossDistinctDays = mustSpreadAcrossDistinctDays
        self.updatedAt = updatedAt ?? createdAt
        self.reminderID = reminderID
        var seenDeps: Set<UUID> = []
        self.dependsOnTaskIDs = dependsOnTaskIDs.filter { depID in
            depID != id && seenDeps.insert(depID).inserted
        }
        self.isSampleData = isSampleData
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        id = decodedID
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        category = try c.decodeIfPresent(TaskCategory.self, forKey: .category) ?? .coding
        priority = try c.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .normal
        energyLevel = try c.decodeIfPresent(EnergyLevel.self, forKey: .energyLevel) ?? category.defaultEnergyLevel
        let raw = try c.decodeIfPresent(Int.self, forKey: .rawEstimatedMinutes) ?? 30
        rawEstimatedMinutes = max(10, raw)
        calibratedMinutes = max(10, try c.decodeIfPresent(Int.self, forKey: .calibratedMinutes) ?? rawEstimatedMinutes)
        microSteps = try c.decodeIfPresent([MicroStep].self, forKey: .microSteps) ?? []
        status = try c.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .inbox
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        deadline = try c.decodeIfPresent(Date.self, forKey: .deadline)
        scheduledStart = try c.decodeIfPresent(Date.self, forKey: .scheduledStart)
        scheduledEnd = try c.decodeIfPresent(Date.self, forKey: .scheduledEnd)
        calendarEventID = try c.decodeIfPresent(String.self, forKey: .calendarEventID)
        actualFocusedSeconds = max(0, try c.decodeIfPresent(Int.self, forKey: .actualFocusedSeconds) ?? 0)
        rescheduleCount = max(0, try c.decodeIfPresent(Int.self, forKey: .rescheduleCount) ?? 0)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        sourceImagePath = try c.decodeIfPresent(String.self, forKey: .sourceImagePath)
        scheduleReason = try c.decodeIfPresent(String.self, forKey: .scheduleReason)
        externalSourceID = try c.decodeIfPresent(String.self, forKey: .externalSourceID)
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        academicWorkType = try c.decodeIfPresent(AcademicWorkType.self, forKey: .academicWorkType)
        parentGroupID = try c.decodeIfPresent(UUID.self, forKey: .parentGroupID)
        sessionIndex = try c.decodeIfPresent(Int.self, forKey: .sessionIndex)
        totalSessions = try c.decodeIfPresent(Int.self, forKey: .totalSessions)
        targetDay = try c.decodeIfPresent(Date.self, forKey: .targetDay)
        mustSpreadAcrossDistinctDays = try c.decodeIfPresent(Bool.self, forKey: .mustSpreadAcrossDistinctDays) ?? false
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        reminderID = try c.decodeIfPresent(String.self, forKey: .reminderID)
        let rawDeps = try c.decodeIfPresent([UUID].self, forKey: .dependsOnTaskIDs) ?? []
        var seenDeps: Set<UUID> = []
        dependsOnTaskIDs = rawDeps.filter { $0 != decodedID && seenDeps.insert($0).inserted }
        isSampleData = try c.decodeIfPresent(Bool.self, forKey: .isSampleData) ?? false
    }

    public var activePlannedMinutes: Int {
        if let start = scheduledStart, let end = scheduledEnd {
            return max(10, Int(end.timeIntervalSince(start) / 60.0))
        }
        return max(10, calibratedMinutes)
    }

    public var completedMicroStepCount: Int {
        microSteps.filter(\.isDone).count
    }
}

// MARK: - Notes / MemoDrop

public enum NoteCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case idea
    case expense
    case media
    case excerpt
    case memo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .idea: return "灵感"
        case .expense: return "消费"
        case .media: return "书影音"
        case .excerpt: return "摘录"
        case .memo: return "随记"
        }
    }

    public var symbolName: String {
        switch self {
        case .idea: return "lightbulb"
        case .expense: return "yensign.circle"
        case .media: return "film"
        case .excerpt: return "quote.bubble"
        case .memo: return "note.text"
        }
    }
}

public struct MemoNote: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var content: String
    public var category: NoteCategory
    public var tags: [String]
    public var amount: String?
    public var createdAt: Date
    public var markdownFilePath: String?
    public var sourceImagePath: String?
    public var updatedAt: Date
    public var isSampleData: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        content: String,
        category: NoteCategory = .memo,
        tags: [String] = [],
        amount: String? = nil,
        createdAt: Date = Date(),
        markdownFilePath: String? = nil,
        sourceImagePath: String? = nil,
        updatedAt: Date? = nil,
        isSampleData: Bool = false
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.category = category
        self.tags = tags
        self.amount = amount
        self.createdAt = createdAt
        self.markdownFilePath = markdownFilePath
        self.sourceImagePath = sourceImagePath
        self.updatedAt = updatedAt ?? createdAt
        self.isSampleData = isSampleData
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        category = try c.decodeIfPresent(NoteCategory.self, forKey: .category) ?? .memo
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        amount = try c.decodeIfPresent(String.self, forKey: .amount)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        markdownFilePath = try c.decodeIfPresent(String.self, forKey: .markdownFilePath)
        sourceImagePath = try c.decodeIfPresent(String.self, forKey: .sourceImagePath)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        isSampleData = try c.decodeIfPresent(Bool.self, forKey: .isSampleData) ?? false
    }
}

// MARK: - Adaptive Calibration Records

public struct CompletionRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var taskID: UUID
    public var title: String
    public var category: TaskCategory
    public var energyLevel: EnergyLevel
    public var timeBucket: TimeBucket
    public var rawEstimatedMinutes: Int
    public var calibratedEstimatedMinutes: Int
    public var actualMinutes: Int
    public var rescheduleCount: Int
    public var completedAt: Date
    public var isSampleData: Bool

    public init(
        id: UUID = UUID(),
        taskID: UUID,
        title: String,
        category: TaskCategory,
        energyLevel: EnergyLevel,
        timeBucket: TimeBucket,
        rawEstimatedMinutes: Int,
        calibratedEstimatedMinutes: Int,
        actualMinutes: Int,
        rescheduleCount: Int = 0,
        completedAt: Date = Date(),
        isSampleData: Bool = false
    ) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.category = category
        self.energyLevel = energyLevel
        self.timeBucket = timeBucket
        self.rawEstimatedMinutes = max(5, rawEstimatedMinutes)
        self.calibratedEstimatedMinutes = max(5, calibratedEstimatedMinutes)
        self.actualMinutes = max(1, actualMinutes)
        self.rescheduleCount = max(0, rescheduleCount)
        self.completedAt = completedAt
        self.isSampleData = isSampleData
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        taskID = try c.decode(UUID.self, forKey: .taskID)
        title = try c.decode(String.self, forKey: .title)
        category = try c.decodeIfPresent(TaskCategory.self, forKey: .category) ?? .coding
        energyLevel = try c.decodeIfPresent(EnergyLevel.self, forKey: .energyLevel) ?? .medium
        timeBucket = try c.decodeIfPresent(TimeBucket.self, forKey: .timeBucket) ?? .afternoon
        rawEstimatedMinutes = max(5, try c.decodeIfPresent(Int.self, forKey: .rawEstimatedMinutes) ?? 30)
        calibratedEstimatedMinutes = max(5, try c.decodeIfPresent(Int.self, forKey: .calibratedEstimatedMinutes) ?? rawEstimatedMinutes)
        actualMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .actualMinutes) ?? calibratedEstimatedMinutes)
        rescheduleCount = max(0, try c.decodeIfPresent(Int.self, forKey: .rescheduleCount) ?? 0)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt) ?? Date()
        isSampleData = try c.decodeIfPresent(Bool.self, forKey: .isSampleData) ?? false
    }

    public var overrunRatio: Double {
        Double(actualMinutes) / Double(max(5, rawEstimatedMinutes))
    }
}

// MARK: - Calendar Structures

public struct CalendarBusyBlock: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var calendarTitle: String
    public var isAllDay: Bool
    public var isFluxPaceManaged: Bool

    public init(
        id: String,
        title: String,
        start: Date,
        end: Date,
        calendarTitle: String,
        isAllDay: Bool = false,
        isFluxPaceManaged: Bool = false
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.calendarTitle = calendarTitle
        self.isAllDay = isAllDay
        self.isFluxPaceManaged = isFluxPaceManaged
    }
}

public struct CalendarSummary: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var sourceTitle: String
    public var isWritable: Bool

    public init(id: String, title: String, sourceTitle: String, isWritable: Bool) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.isWritable = isWritable
    }
}

// MARK: - Preferences & AI Capture

public enum AIProviderKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case gemini
    case openAICompatible
    case ollama
    case offlineOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Gemini API"
        case .openAICompatible: return "OpenAI 兼容接口"
        case .ollama: return "本地 Ollama"
        case .offlineOnly: return "纯离线规则解析"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openAICompatible: return "https://api.openai.com/v1"
        case .ollama: return "http://localhost:11434/v1"
        case .offlineOnly: return ""
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .openAICompatible: return "gpt-4o-mini"
        case .ollama: return "qwen2.5:7b"
        case .offlineOnly: return "local-rules"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .gemini, .openAICompatible: return true
        case .ollama, .offlineOnly: return false
        }
    }

    public var recommendedModels: [String] {
        switch self {
        case .gemini:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case .openAICompatible:
            return OpenAIEndpointPreset.openai.recommendedModels
        case .ollama:
            return ["qwen2.5:7b", "qwen2.5-vl:7b", "llama3.2-vision", "gemma3:12b"]
        case .offlineOnly:
            return ["local-rules"]
        }
    }
}

public enum OpenAIEndpointPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case openai
    case deepseek
    case siliconflow
    case dashscope
    case openrouter
    case zhipu
    case moonshot
    case groq
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openai: return "OpenAI 官方 (api.openai.com)"
        case .deepseek: return "DeepSeek (api.deepseek.com)"
        case .siliconflow: return "硅基流动 SiliconFlow"
        case .dashscope: return "阿里云百炼 DashScope"
        case .openrouter: return "OpenRouter (openrouter.ai)"
        case .zhipu: return "智谱 BigModel"
        case .moonshot: return "Moonshot Kimi"
        case .groq: return "Groq (api.groq.com)"
        case .custom: return "自定义..."
        }
    }

    public var baseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .siliconflow: return "https://api.siliconflow.cn/v1"
        case .dashscope: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .moonshot: return "https://api.moonshot.cn/v1"
        case .groq: return "https://api.groq.com/openai/v1"
        case .custom: return ""
        }
    }

    public var recommendedModels: [String] {
        switch self {
        case .openai:
            return ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"]
        case .deepseek:
            return ["deepseek-chat", "deepseek-reasoner"]
        case .siliconflow:
            return ["Qwen/Qwen2.5-72B-Instruct", "Qwen/Qwen2.5-VL-72B-Instruct", "deepseek-ai/DeepSeek-V3"]
        case .dashscope:
            return ["qwen-plus", "qwen-vl-plus", "qwen-max", "qwen-turbo"]
        case .openrouter:
            return ["google/gemini-2.5-flash", "openai/gpt-4o-mini", "anthropic/claude-3.5-sonnet"]
        case .zhipu:
            return ["glm-4-flash", "glm-4v-flash", "glm-4-plus"]
        case .moonshot:
            return ["moonshot-v1-8k", "moonshot-v1-32k", "moonshot-v1-8k-vision-preview"]
        case .groq:
            return ["llama-3.3-70b-versatile", "meta-llama/llama-4-scout-17b-16e-instruct"]
        case .custom:
            return ["gpt-4o-mini", "gpt-4o"]
        }
    }

    public var apiKeysConsoleURL: String? {
        switch self {
        case .deepseek: return Self.deepSeekConsoleURL
        case .openai: return "https://platform.openai.com/api-keys"
        case .siliconflow: return "https://cloud.siliconflow.cn/account/ak"
        case .dashscope: return "https://bailian.console.aliyun.com/#/api-key"
        case .openrouter: return "https://openrouter.ai/settings/keys"
        case .zhipu: return "https://open.bigmodel.cn/usercenter/apikeys"
        case .moonshot: return "https://platform.moonshot.cn/console/api-keys"
        case .groq: return "https://console.groq.com/keys"
        case .custom: return nil
        }
    }

    public static let deepSeekConsoleURL = "https://platform.deepseek.com/api_keys"

    public static func matching(baseURL: String) -> OpenAIEndpointPreset {
        let normalized = baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
        for preset in Self.allCases where preset != .custom {
            if preset.baseURL.lowercased() == normalized {
                return preset
            }
        }
        return .custom
    }
}

public enum HotKeyPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case optionSpace
    case optionShiftSpace
    case controlSpace
    case commandShiftK

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .optionShiftSpace: return "⌥⇧ Space"
        case .controlSpace: return "⌃ Space"
        case .commandShiftK: return "⌘⇧ K"
        }
    }
}

public struct AppPreferences: Codable, Hashable, Sendable {
    public var workStartHour: Int
    public var workStartMinute: Int
    public var workEndHour: Int
    public var workEndMinute: Int
    public var breakEnabled: Bool
    public var breakStartHour: Int
    public var breakStartMinute: Int
    public var breakEndHour: Int
    public var breakEndMinute: Int
    public var bufferMinutes: Int
    public var minimumSlotMinutes: Int
    public var schedulingHorizonDays: Int
    public var calendarSyncEnabled: Bool
    public var fluxPaceCalendarName: String
    public var ignoredCalendarIDs: [String]
    public var notesDirectoryPath: String
    public var aiProvider: AIProviderKind
    public var aiBaseURL: String
    public var aiModel: String
    public var autoScheduleOnCapture: Bool
    public var notificationsEnabled: Bool
    public var hotKeyPreset: HotKeyPreset
    public var manageBacSchoolURL: String
    public var academicPortalURL: String
    public var manageBacICSURL: String
    public var manageBacAutoSyncEnabled: Bool
    public var manageBacAutoPlanNewItems: Bool
    public var manageBacSyncIntervalMinutes: Int
    public var manageBacLastSyncAt: Date?
    public var useCustomStudyWindows: Bool
    public var studyWindows: [StudyWindow]
    public var avoidTimetableClasses: Bool
    public var includeStudyPeriodClasses: Bool
    public var classBufferMinutes: Int
    public var filterNonTaskScores: Bool
    public var cachedModels: [String]
    public var syncTimetableToCalendar: Bool
    public var hasRequestedCalendarPermissionOnLaunch: Bool
    public var updatedAt: Date
    public var autoPullForwardOnEarlyFinish: Bool
    public var earlyFinishRestBufferMinutes: Int
    public var remindersSyncEnabled: Bool
    public var remindersListName: String
    public var ignoredReminderListIDs: [String]
    public var markdownTaskSyncEnabled: Bool
    public var hasCompletedOnboarding: Bool
    public var dismissedGettingStartedCard: Bool
    public var skippedUpdateVersion: String?
    public var lastUpdateCheckAt: Date?
    public var pomodoroBreakEnabled: Bool
    public var pomodoroFocusMinutes: Int
    public var pomodoroBreakMinutes: Int

    public init(
        workStartHour: Int = 9,
        workStartMinute: Int = 30,
        workEndHour: Int = 22,
        workEndMinute: Int = 0,
        breakEnabled: Bool = true,
        breakStartHour: Int = 12,
        breakStartMinute: Int = 0,
        breakEndHour: Int = 13,
        breakEndMinute: Int = 30,
        bufferMinutes: Int = 10,
        minimumSlotMinutes: Int = 15,
        schedulingHorizonDays: Int = 7,
        calendarSyncEnabled: Bool = true,
        fluxPaceCalendarName: String = "FluxPace",
        ignoredCalendarIDs: [String] = [],
        notesDirectoryPath: String = AppPreferences.defaultNotesDirectory,
        aiProvider: AIProviderKind = .openAICompatible,
        aiBaseURL: String = OpenAIEndpointPreset.deepseek.baseURL,
        aiModel: String = "deepseek-chat",
        autoScheduleOnCapture: Bool = true,
        notificationsEnabled: Bool = true,
        hotKeyPreset: HotKeyPreset = .optionSpace,
        manageBacSchoolURL: String = AppFlavor.defaultManageBacSchoolURL,
        academicPortalURL: String = AppFlavor.defaultAcademicPortalURL,
        manageBacICSURL: String = "",
        manageBacAutoSyncEnabled: Bool = true,
        manageBacAutoPlanNewItems: Bool = true,
        manageBacSyncIntervalMinutes: Int = 30,
        manageBacLastSyncAt: Date? = nil,
        useCustomStudyWindows: Bool = true,
        studyWindows: [StudyWindow] = StudyWindow.defaultWindows,
        avoidTimetableClasses: Bool = true,
        includeStudyPeriodClasses: Bool = true,
        classBufferMinutes: Int = 5,
        filterNonTaskScores: Bool = true,
        cachedModels: [String] = [],
        syncTimetableToCalendar: Bool = false,
        hasRequestedCalendarPermissionOnLaunch: Bool = false,
        updatedAt: Date = Date.distantPast,
        autoPullForwardOnEarlyFinish: Bool = false,
        earlyFinishRestBufferMinutes: Int = 5,
        remindersSyncEnabled: Bool = false,
        remindersListName: String = "FluxPace",
        ignoredReminderListIDs: [String] = [],
        markdownTaskSyncEnabled: Bool = false,
        hasCompletedOnboarding: Bool = false,
        dismissedGettingStartedCard: Bool = false,
        skippedUpdateVersion: String? = nil,
        lastUpdateCheckAt: Date? = nil,
        pomodoroBreakEnabled: Bool = false,
        pomodoroFocusMinutes: Int = 25,
        pomodoroBreakMinutes: Int = 5
    ) {
        self.workStartHour = workStartHour
        self.workStartMinute = workStartMinute
        self.workEndHour = workEndHour
        self.workEndMinute = workEndMinute
        self.breakEnabled = breakEnabled
        self.breakStartHour = breakStartHour
        self.breakStartMinute = breakStartMinute
        self.breakEndHour = breakEndHour
        self.breakEndMinute = breakEndMinute
        self.bufferMinutes = max(0, bufferMinutes)
        self.minimumSlotMinutes = max(10, minimumSlotMinutes)
        self.schedulingHorizonDays = max(1, min(30, schedulingHorizonDays))
        self.calendarSyncEnabled = calendarSyncEnabled
        self.fluxPaceCalendarName = fluxPaceCalendarName.isEmpty ? "FluxPace" : fluxPaceCalendarName
        self.ignoredCalendarIDs = ignoredCalendarIDs
        self.notesDirectoryPath = notesDirectoryPath
        self.aiProvider = aiProvider
        self.aiBaseURL = aiBaseURL
        self.aiModel = aiModel
        self.autoScheduleOnCapture = autoScheduleOnCapture
        self.notificationsEnabled = notificationsEnabled
        self.hotKeyPreset = hotKeyPreset
        self.manageBacSchoolURL = manageBacSchoolURL
        self.academicPortalURL = academicPortalURL
        self.manageBacICSURL = manageBacICSURL
        self.manageBacAutoSyncEnabled = manageBacAutoSyncEnabled
        self.manageBacAutoPlanNewItems = manageBacAutoPlanNewItems
        self.manageBacSyncIntervalMinutes = max(5, manageBacSyncIntervalMinutes)
        self.manageBacLastSyncAt = manageBacLastSyncAt
        self.useCustomStudyWindows = useCustomStudyWindows
        self.studyWindows = studyWindows
        self.avoidTimetableClasses = avoidTimetableClasses
        self.includeStudyPeriodClasses = includeStudyPeriodClasses
        self.classBufferMinutes = max(0, classBufferMinutes)
        self.filterNonTaskScores = filterNonTaskScores
        self.cachedModels = cachedModels
        self.syncTimetableToCalendar = syncTimetableToCalendar
        self.hasRequestedCalendarPermissionOnLaunch = hasRequestedCalendarPermissionOnLaunch
        self.updatedAt = updatedAt
        self.autoPullForwardOnEarlyFinish = autoPullForwardOnEarlyFinish
        self.earlyFinishRestBufferMinutes = max(0, min(30, earlyFinishRestBufferMinutes))
        self.remindersSyncEnabled = remindersSyncEnabled
        self.remindersListName = remindersListName.isEmpty ? "FluxPace" : remindersListName
        self.ignoredReminderListIDs = ignoredReminderListIDs
        self.markdownTaskSyncEnabled = markdownTaskSyncEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.dismissedGettingStartedCard = dismissedGettingStartedCard
        self.skippedUpdateVersion = skippedUpdateVersion
        self.lastUpdateCheckAt = lastUpdateCheckAt
        self.pomodoroBreakEnabled = pomodoroBreakEnabled
        self.pomodoroFocusMinutes = max(15, min(90, pomodoroFocusMinutes))
        self.pomodoroBreakMinutes = max(3, min(30, pomodoroBreakMinutes))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppPreferences()
        workStartHour = try c.decodeIfPresent(Int.self, forKey: .workStartHour) ?? defaults.workStartHour
        workStartMinute = try c.decodeIfPresent(Int.self, forKey: .workStartMinute) ?? defaults.workStartMinute
        workEndHour = try c.decodeIfPresent(Int.self, forKey: .workEndHour) ?? defaults.workEndHour
        workEndMinute = try c.decodeIfPresent(Int.self, forKey: .workEndMinute) ?? defaults.workEndMinute
        breakEnabled = try c.decodeIfPresent(Bool.self, forKey: .breakEnabled) ?? defaults.breakEnabled
        breakStartHour = try c.decodeIfPresent(Int.self, forKey: .breakStartHour) ?? defaults.breakStartHour
        breakStartMinute = try c.decodeIfPresent(Int.self, forKey: .breakStartMinute) ?? defaults.breakStartMinute
        breakEndHour = try c.decodeIfPresent(Int.self, forKey: .breakEndHour) ?? defaults.breakEndHour
        breakEndMinute = try c.decodeIfPresent(Int.self, forKey: .breakEndMinute) ?? defaults.breakEndMinute
        bufferMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .bufferMinutes) ?? defaults.bufferMinutes)
        minimumSlotMinutes = max(10, try c.decodeIfPresent(Int.self, forKey: .minimumSlotMinutes) ?? defaults.minimumSlotMinutes)
        schedulingHorizonDays = max(1, min(30, try c.decodeIfPresent(Int.self, forKey: .schedulingHorizonDays) ?? defaults.schedulingHorizonDays))
        calendarSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .calendarSyncEnabled) ?? defaults.calendarSyncEnabled
        let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
        let calName = try c.decodeIfPresent(String.self, forKey: .fluxPaceCalendarName)
            ?? (try legacyContainer.decodeIfPresent(String.self, forKey: .flowBlockCalendarName))
            ?? defaults.fluxPaceCalendarName
        fluxPaceCalendarName = calName.isEmpty ? "FluxPace" : calName
        ignoredCalendarIDs = try c.decodeIfPresent([String].self, forKey: .ignoredCalendarIDs) ?? []
        notesDirectoryPath = try c.decodeIfPresent(String.self, forKey: .notesDirectoryPath) ?? defaults.notesDirectoryPath
        aiProvider = try c.decodeIfPresent(AIProviderKind.self, forKey: .aiProvider) ?? defaults.aiProvider
        aiBaseURL = try c.decodeIfPresent(String.self, forKey: .aiBaseURL) ?? defaults.aiBaseURL
        aiModel = try c.decodeIfPresent(String.self, forKey: .aiModel) ?? defaults.aiModel
        autoScheduleOnCapture = try c.decodeIfPresent(Bool.self, forKey: .autoScheduleOnCapture) ?? defaults.autoScheduleOnCapture
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? defaults.notificationsEnabled
        hotKeyPreset = try c.decodeIfPresent(HotKeyPreset.self, forKey: .hotKeyPreset) ?? defaults.hotKeyPreset
        manageBacSchoolURL = try c.decodeIfPresent(String.self, forKey: .manageBacSchoolURL) ?? AppFlavor.defaultManageBacSchoolURL
        academicPortalURL = try c.decodeIfPresent(String.self, forKey: .academicPortalURL) ?? AppFlavor.defaultAcademicPortalURL
        manageBacICSURL = try c.decodeIfPresent(String.self, forKey: .manageBacICSURL) ?? ""
        manageBacAutoSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .manageBacAutoSyncEnabled) ?? true
        manageBacAutoPlanNewItems = try c.decodeIfPresent(Bool.self, forKey: .manageBacAutoPlanNewItems) ?? true
        manageBacSyncIntervalMinutes = max(5, try c.decodeIfPresent(Int.self, forKey: .manageBacSyncIntervalMinutes) ?? 30)
        manageBacLastSyncAt = try c.decodeIfPresent(Date.self, forKey: .manageBacLastSyncAt)
        useCustomStudyWindows = try c.decodeIfPresent(Bool.self, forKey: .useCustomStudyWindows) ?? true
        studyWindows = try c.decodeIfPresent([StudyWindow].self, forKey: .studyWindows) ?? StudyWindow.defaultWindows
        avoidTimetableClasses = try c.decodeIfPresent(Bool.self, forKey: .avoidTimetableClasses) ?? true
        includeStudyPeriodClasses = try c.decodeIfPresent(Bool.self, forKey: .includeStudyPeriodClasses) ?? true
        classBufferMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .classBufferMinutes) ?? 5)
        filterNonTaskScores = try c.decodeIfPresent(Bool.self, forKey: .filterNonTaskScores) ?? true
        cachedModels = try c.decodeIfPresent([String].self, forKey: .cachedModels) ?? []
        syncTimetableToCalendar = try c.decodeIfPresent(Bool.self, forKey: .syncTimetableToCalendar) ?? false
        hasRequestedCalendarPermissionOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .hasRequestedCalendarPermissionOnLaunch) ?? false
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date.distantPast
        autoPullForwardOnEarlyFinish = try c.decodeIfPresent(Bool.self, forKey: .autoPullForwardOnEarlyFinish) ?? false
        earlyFinishRestBufferMinutes = max(0, min(30, try c.decodeIfPresent(Int.self, forKey: .earlyFinishRestBufferMinutes) ?? 5))
        remindersSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .remindersSyncEnabled) ?? false
        let rList = try c.decodeIfPresent(String.self, forKey: .remindersListName) ?? "FluxPace"
        remindersListName = rList.isEmpty ? "FluxPace" : rList
        ignoredReminderListIDs = try c.decodeIfPresent([String].self, forKey: .ignoredReminderListIDs) ?? []
        markdownTaskSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .markdownTaskSyncEnabled) ?? false
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        dismissedGettingStartedCard = try c.decodeIfPresent(Bool.self, forKey: .dismissedGettingStartedCard) ?? false
        skippedUpdateVersion = try c.decodeIfPresent(String.self, forKey: .skippedUpdateVersion)
        lastUpdateCheckAt = try c.decodeIfPresent(Date.self, forKey: .lastUpdateCheckAt)
        pomodoroBreakEnabled = try c.decodeIfPresent(Bool.self, forKey: .pomodoroBreakEnabled) ?? false
        pomodoroFocusMinutes = max(15, min(90, try c.decodeIfPresent(Int.self, forKey: .pomodoroFocusMinutes) ?? 25))
        pomodoroBreakMinutes = max(3, min(30, try c.decodeIfPresent(Int.self, forKey: .pomodoroBreakMinutes) ?? 5))
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case flowBlockCalendarName
    }

    public static var defaultNotesDirectory: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return docs.appendingPathComponent("FluxPaceNotes", isDirectory: true).path
    }
}

public enum CaptureKind: String, Codable, CaseIterable, Sendable {
    case task
    case note

    public var displayName: String {
        switch self {
        case .task: return "行动任务"
        case .note: return "灵感笔记"
        }
    }
}

public struct CaptureResult: Sendable, Codable, Hashable {
    public var kind: CaptureKind
    public var title: String
    public var notes: String
    public var category: TaskCategory
    public var priority: TaskPriority
    public var energyLevel: EnergyLevel
    public var estimatedMinutes: Int
    public var microSteps: [String]
    public var deadlineISO: String?
    public var noteCategory: NoteCategory
    public var tags: [String]
    public var amount: String?
    public var summary: String
    public var reasoning: String
    public var usedAI: Bool

    public init(
        kind: CaptureKind = .task,
        title: String,
        notes: String = "",
        category: TaskCategory = .coding,
        priority: TaskPriority = .normal,
        energyLevel: EnergyLevel = .medium,
        estimatedMinutes: Int = 30,
        microSteps: [String] = [],
        deadlineISO: String? = nil,
        noteCategory: NoteCategory = .memo,
        tags: [String] = [],
        amount: String? = nil,
        summary: String = "",
        reasoning: String = "",
        usedAI: Bool = false
    ) {
        self.kind = kind
        self.title = title
        self.notes = notes
        self.category = category
        self.priority = priority
        self.energyLevel = energyLevel
        self.estimatedMinutes = max(10, estimatedMinutes)
        self.microSteps = microSteps
        self.deadlineISO = deadlineISO
        self.noteCategory = noteCategory
        self.tags = tags
        self.amount = amount
        self.summary = summary
        self.reasoning = reasoning
        self.usedAI = usedAI
    }
}


// MARK: - ManageBac & Academic Work Models

public enum AcademicWorkType: String, Codable, CaseIterable, Sendable, Identifiable {
    case examOrQuiz
    case majorDeliverable
    case homework
    case generalEvent
    case nonTaskScore

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .examOrQuiz: return "考试 / 测验复习"
        case .majorDeliverable: return "长周期大作业"
        case .homework: return "常规作业"
        case .generalEvent: return "日程活动"
        case .nonTaskScore: return "非任务评分（已滤除）"
        }
    }

    public var shortName: String {
        switch self {
        case .examOrQuiz: return "考试复习"
        case .majorDeliverable: return "长周期作业"
        case .homework: return "常规作业"
        case .generalEvent: return "日程"
        case .nonTaskScore: return "已滤除评分"
        }
    }

    public var symbolName: String {
        switch self {
        case .examOrQuiz: return "graduationcap.fill"
        case .majorDeliverable: return "doc.richtext.fill"
        case .homework: return "pencil.and.list.clipboard"
        case .generalEvent: return "calendar"
        case .nonTaskScore: return "line.3.horizontal.decrease.circle"
        }
    }
}

public enum ManageBacSource: String, Codable, Sendable {
    case icsFeed
    case webScrape
    case sample

    public var displayName: String {
        switch self {
        case .icsFeed: return "iCal 订阅"
        case .webScrape: return "网页登录抓取"
        case .sample: return "IB 示例数据"
        }
    }
}

public struct ManageBacItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var externalUID: String
    public var title: String
    public var subject: String
    public var details: String
    public var dueDate: Date
    public var url: String?
    public var workType: AcademicWorkType
    public var isPlanned: Bool
    public var plannedGroupID: UUID?
    public var source: ManageBacSource
    public var lastSyncedAt: Date

    public init(
        id: UUID = UUID(),
        externalUID: String,
        title: String,
        subject: String = "ManageBac",
        details: String = "",
        dueDate: Date,
        url: String? = nil,
        workType: AcademicWorkType,
        isPlanned: Bool = false,
        plannedGroupID: UUID? = nil,
        source: ManageBacSource = .icsFeed,
        lastSyncedAt: Date = Date()
    ) {
        self.id = id
        self.externalUID = externalUID
        self.title = title
        self.subject = subject
        self.details = details
        self.dueDate = dueDate
        self.url = url
        self.workType = workType
        self.isPlanned = isPlanned
        self.plannedGroupID = plannedGroupID
        self.source = source
        self.lastSyncedAt = lastSyncedAt
    }
}


// MARK: - Timetable & Study Windows

public enum WeekParity: String, Codable, CaseIterable, Sendable, Identifiable {
    case all
    case odd
    case even

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "每周"
        case .odd: return "单周"
        case .even: return "双周"
        }
    }
}

public struct CourseSlot: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// ISO weekday: 1 = Monday ... 7 = Sunday
    public var weekday: Int
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int
    public var location: String
    public var teacher: String
    /// True for 晚自习 / 自习课 / Study Hall where homework CAN be scheduled.
    public var isStudyPeriod: Bool
    public var weekParity: WeekParity
    public var updatedAt: Date
    public var isSampleData: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        weekday: Int,
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int,
        location: String = "",
        teacher: String = "",
        isStudyPeriod: Bool? = nil,
        weekParity: WeekParity = .all,
        updatedAt: Date = Date(),
        isSampleData: Bool = false
    ) {
        self.id = id
        self.name = name
        self.weekday = max(1, min(7, weekday))
        self.startHour = max(0, min(23, startHour))
        self.startMinute = max(0, min(59, startMinute))
        self.endHour = max(0, min(23, endHour))
        self.endMinute = max(0, min(59, endMinute))
        self.location = location
        self.teacher = teacher
        self.isStudyPeriod = isStudyPeriod ?? Self.isLikelyStudyPeriod(name: name)
        self.weekParity = weekParity
        self.updatedAt = updatedAt
        self.isSampleData = isSampleData
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        let decodedName = try c.decode(String.self, forKey: .name)
        name = decodedName
        weekday = max(1, min(7, try c.decode(Int.self, forKey: .weekday)))
        startHour = max(0, min(23, try c.decode(Int.self, forKey: .startHour)))
        startMinute = max(0, min(59, try c.decode(Int.self, forKey: .startMinute)))
        endHour = max(0, min(23, try c.decode(Int.self, forKey: .endHour)))
        endMinute = max(0, min(59, try c.decode(Int.self, forKey: .endMinute)))
        location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
        teacher = try c.decodeIfPresent(String.self, forKey: .teacher) ?? ""
        isStudyPeriod = try c.decodeIfPresent(Bool.self, forKey: .isStudyPeriod) ?? Self.isLikelyStudyPeriod(name: decodedName)
        weekParity = try c.decodeIfPresent(WeekParity.self, forKey: .weekParity) ?? .all
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date.distantPast
        isSampleData = try c.decodeIfPresent(Bool.self, forKey: .isSampleData) ?? false
    }

    public var startMinutesFromMidnight: Int {
        startHour * 60 + startMinute
    }

    public var endMinutesFromMidnight: Int {
        endHour * 60 + endMinute
    }

    public var durationMinutes: Int {
        max(0, endMinutesFromMidnight - startMinutesFromMidnight)
    }

    public var timeRangeString: String {
        String(format: "%02d:%02d–%02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    public static func weekdayShortName(_ isoWeekday: Int) -> String {
        switch isoWeekday {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        case 7: return "周日"
        default: return "周一"
        }
    }

    public static func isoWeekday(for date: Date, calendar: Calendar = .current) -> Int {
        // Foundation weekday: 1 = Sunday, 2 = Monday ... 7 = Saturday
        let wd = calendar.component(.weekday, from: date)
        return wd == 1 ? 7 : (wd - 1)
    }

    public static func isLikelyStudyPeriod(name: String) -> Bool {
        let lower = name.lowercased()
        let tokens = [
            "晚自习", "自习", "study hall", "self-study", "self study",
            "study period", "free period", "homeroom study", "独立学习"
        ]
        return tokens.contains { lower.contains($0) }
    }
}

public struct StudyWindow: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var label: String
    /// ISO weekdays: 1 = Monday ... 7 = Sunday
    public var weekdays: [Int]
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        label: String,
        weekdays: [Int],
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.label = label
        self.weekdays = weekdays
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
        self.endMinute = endMinute
        self.isEnabled = isEnabled
    }

    public var timeRangeString: String {
        String(format: "%02d:%02d–%02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    public static var defaultWindows: [StudyWindow] {
        [
            StudyWindow(
                label: "工作日放学后与晚自习",
                weekdays: [1, 2, 3, 4, 5],
                startHour: 18,
                startMinute: 30,
                endHour: 22,
                endMinute: 0,
                isEnabled: true
            ),
            StudyWindow(
                label: "周末上午专注",
                weekdays: [6, 7],
                startHour: 9,
                startMinute: 30,
                endHour: 12,
                endMinute: 0,
                isEnabled: true
            ),
            StudyWindow(
                label: "周末下午专注",
                weekdays: [6, 7],
                startHour: 14,
                startMinute: 0,
                endHour: 17,
                endMinute: 30,
                isEnabled: true
            ),
            StudyWindow(
                label: "周末晚间复盘",
                weekdays: [6, 7],
                startHour: 19,
                startMinute: 0,
                endHour: 21,
                endMinute: 30,
                isEnabled: true
            )
        ]
    }
}

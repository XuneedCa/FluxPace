import Foundation

public struct StorageConfig: Codable, Sendable, Hashable {
    public var iCloudSyncEnabled: Bool
    public var customSyncDirectoryPath: String?

    public init(iCloudSyncEnabled: Bool = false, customSyncDirectoryPath: String? = nil) {
        self.iCloudSyncEnabled = iCloudSyncEnabled
        self.customSyncDirectoryPath = customSyncDirectoryPath
    }
}

public struct PersistedWorkspace: Sendable {
    public var tasks: [FlowTask]
    public var notes: [MemoNote]
    public var completions: [CompletionRecord]
    public var preferences: AppPreferences
    public var manageBacItems: [ManageBacItem]
    public var timetable: [CourseSlot]

    public init(
        tasks: [FlowTask] = [],
        notes: [MemoNote] = [],
        completions: [CompletionRecord] = [],
        preferences: AppPreferences = AppPreferences(),
        manageBacItems: [ManageBacItem] = [],
        timetable: [CourseSlot] = []
    ) {
        self.tasks = tasks
        self.notes = notes
        self.completions = completions
        self.preferences = preferences
        self.manageBacItems = manageBacItems
        self.timetable = timetable
    }
}

public enum PersistenceError: LocalizedError, Sendable {
    case iCloudDriveUnavailable

    public var errorDescription: String? {
        switch self {
        case .iCloudDriveUnavailable:
            return "未检测到可用的 iCloud Drive 目录，请确认系统已登录 Apple ID 并开启 iCloud 云盘。"
        }
    }
}

public final class PersistenceStore: @unchecked Sendable {
    /// Shared local directory used by both Campus and Public editions.
    public let localSharedDirectory: URL
    private let injectedTestDirectory: URL?
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public static let syncFilenames: [String] = [
        "tasks.json",
        "notes.json",
        "completions.json",
        "preferences.json",
        "managebac_items.json",
        "timetable.json"
    ]

    public static var iCloudDriveRootURL: URL {
        #if os(macOS)
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        #else
        if let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            return container.appendingPathComponent("Documents", isDirectory: true)
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        #endif
    }

    public static var iCloudFluxPaceDirectory: URL {
        iCloudDriveRootURL.appendingPathComponent("FluxPace", isDirectory: true)
    }

    public static var legacyICloudFlowBlockDirectory: URL {
        iCloudDriveRootURL.appendingPathComponent("FlowBlock", isDirectory: true)
    }

    public static var isICloudDriveAvailable: Bool {
        #if os(macOS)
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: iCloudDriveRootURL.path, isDirectory: &isDir) && isDir.boolValue
        #else
        return FileManager.default.ubiquityIdentityToken != nil
            && FileManager.default.url(forUbiquityContainerIdentifier: nil) != nil
        #endif
    }

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.injectedTestDirectory = baseDirectory
            self.localSharedDirectory = baseDirectory
        } else {
            self.injectedTestDirectory = nil
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.localSharedDirectory = appSupport.appendingPathComponent("FluxPace", isDirectory: true)
            let legacyLocal = appSupport.appendingPathComponent("FlowBlock", isDirectory: true)
            Self.migrateLegacyDirectoryIfNeeded(from: legacyLocal, to: self.localSharedDirectory)
        }

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public var storageConfig: StorageConfig {
        guard injectedTestDirectory == nil else {
            return StorageConfig(iCloudSyncEnabled: false)
        }
        let url = localSharedDirectory.appendingPathComponent("storage_config.json")
        guard let data = try? Data(contentsOf: url),
              let cfg = try? decoder.decode(StorageConfig.self, from: data) else {
            return StorageConfig(iCloudSyncEnabled: false)
        }
        return cfg
    }

    public var baseDirectory: URL {
        activeDirectory
    }

    public var activeDirectory: URL {
        if let injectedTestDirectory {
            return injectedTestDirectory
        }
        let cfg = storageConfig
        if cfg.iCloudSyncEnabled, Self.isICloudDriveAvailable {
            Self.migrateLegacyDirectoryIfNeeded(from: Self.legacyICloudFlowBlockDirectory, to: Self.iCloudFluxPaceDirectory)
            return Self.iCloudFluxPaceDirectory
        }
        if let custom = cfg.customSyncDirectoryPath, !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return localSharedDirectory
    }

    public var isICloudSyncActive: Bool {
        injectedTestDirectory == nil && storageConfig.iCloudSyncEnabled && Self.isICloudDriveAvailable
    }

    public var attachmentsDirectory: URL {
        activeDirectory.appendingPathComponent("attachments", isDirectory: true)
    }

    public func ensureDirectories() throws {
        try fileManager.createDirectory(at: localSharedDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: activeDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
    }

    @discardableResult
    public func setICloudSyncEnabled(_ enabled: Bool) throws -> URL {
        guard injectedTestDirectory == nil else { return localSharedDirectory }

        let oldDir = activeDirectory
        if enabled && !Self.isICloudDriveAvailable {
            throw PersistenceError.iCloudDriveUnavailable
        }

        let newDir = enabled ? Self.iCloudFluxPaceDirectory : localSharedDirectory
        if enabled {
            Self.migrateLegacyDirectoryIfNeeded(from: Self.legacyICloudFlowBlockDirectory, to: Self.iCloudFluxPaceDirectory)
        }
        try fileManager.createDirectory(at: newDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: newDir.appendingPathComponent("attachments", isDirectory: true), withIntermediateDirectories: true)

        // Merge oldDir and newDir via SyncMerger (LWW + union) so toggling iCloud never overwrites newer data.
        if oldDir.standardizedFileURL != newDir.standardizedFileURL {
            let oldWorkspace = loadWorkspace(from: oldDir)
            let newWorkspace = loadWorkspace(from: newDir)
            let merged = SyncMerger.mergeWorkspace(local: oldWorkspace, remote: newWorkspace)
            saveWorkspace(merged, to: newDir)

            let oldAtt = oldDir.appendingPathComponent("attachments", isDirectory: true)
            let newAtt = newDir.appendingPathComponent("attachments", isDirectory: true)
            if let files = try? fileManager.contentsOfDirectory(at: oldAtt, includingPropertiesForKeys: nil) {
                for f in files {
                    let dst = newAtt.appendingPathComponent(f.lastPathComponent)
                    if !fileManager.fileExists(atPath: dst.path) {
                        try? fileManager.copyItem(at: f, to: dst)
                    }
                }
            }
        }

        var cfg = storageConfig
        cfg.iCloudSyncEnabled = enabled
        try fileManager.createDirectory(at: localSharedDirectory, withIntermediateDirectories: true)
        let cfgURL = localSharedDirectory.appendingPathComponent("storage_config.json")
        if let data = try? encoder.encode(cfg) {
            try data.write(to: cfgURL, options: .atomic)
        }
        return newDir
    }

    public func loadWorkspace() -> PersistedWorkspace {
        try? ensureDirectories()
        return loadWorkspace(from: activeDirectory)
    }

    public func loadMergedWorkspace(with current: PersistedWorkspace) -> PersistedWorkspace {
        let disk = loadWorkspace()
        return SyncMerger.mergeWorkspace(local: current, remote: disk)
    }

    private func loadWorkspace(from directory: URL) -> PersistedWorkspace {
        let tasks: [FlowTask] = load(filename: "tasks.json", in: directory) ?? []
        let notes: [MemoNote] = load(filename: "notes.json", in: directory) ?? []
        let completions: [CompletionRecord] = load(filename: "completions.json", in: directory) ?? []
        let preferences: AppPreferences = load(filename: "preferences.json", in: directory) ?? AppPreferences()
        let manageBacItems: [ManageBacItem] = load(filename: "managebac_items.json", in: directory) ?? []
        let timetable: [CourseSlot] = load(filename: "timetable.json", in: directory) ?? []
        return PersistedWorkspace(
            tasks: tasks,
            notes: notes,
            completions: completions,
            preferences: preferences,
            manageBacItems: manageBacItems,
            timetable: timetable
        )
    }

    private func saveWorkspace(_ workspace: PersistedWorkspace, to directory: URL) {
        save(workspace.tasks, filename: "tasks.json", in: directory)
        save(workspace.notes, filename: "notes.json", in: directory)
        save(workspace.completions, filename: "completions.json", in: directory)
        save(workspace.preferences, filename: "preferences.json", in: directory)
        save(workspace.manageBacItems, filename: "managebac_items.json", in: directory)
        save(workspace.timetable, filename: "timetable.json", in: directory)
    }

    public func saveTasks(_ tasks: [FlowTask]) {
        save(tasks, filename: "tasks.json")
    }

    public func saveNotes(_ notes: [MemoNote]) {
        save(notes, filename: "notes.json")
    }

    public func saveCompletions(_ completions: [CompletionRecord]) {
        save(completions, filename: "completions.json")
    }

    public func savePreferences(_ preferences: AppPreferences) {
        save(preferences, filename: "preferences.json")
    }

    public func saveManageBacItems(_ items: [ManageBacItem]) {
        save(items, filename: "managebac_items.json")
    }

    public func saveTimetable(_ slots: [CourseSlot]) {
        save(slots, filename: "timetable.json")
    }

    public func exportReadableScheduleSnapshot(tasks: [FlowTask], timetable: [CourseSlot]) {
        guard isICloudSyncActive else { return }
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月d日 EEEE HH:mm"

        var lines: [String] = []
        lines.append("# FluxPace 跨设备日程快照")
        lines.append("更新时间：\(df.string(from: Date()))")
        lines.append("")
        lines.append("## 待完成排期任务")
        let upcoming = tasks
            .filter { $0.status == .scheduled || $0.status == .inProgress }
            .sorted { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }
        if upcoming.isEmpty {
            lines.append("- 暂无排期任务")
        } else {
            for t in upcoming {
                let timeStr = t.scheduledStart.map { df.string(from: $0) } ?? "待排期"
                lines.append("- [ ] **\(t.title)**（\(timeStr) · \(t.calibratedMinutes)m）")
            }
        }
        lines.append("")
        lines.append("## 每周课表（含晚自习/自习课）")
        for day in 1...7 {
            let dayCourses = timetable.filter { $0.weekday == day }.sorted { $0.startMinutesFromMidnight < $1.startMinutesFromMidnight }
            guard !dayCourses.isEmpty else { continue }
            lines.append("### \(CourseSlot.weekdayShortName(day))")
            for c in dayCourses {
                let tag = c.isStudyPeriod ? " [自习·可写作业]" : ""
                lines.append("- \(c.timeRangeString) \(c.name)\(tag)\(c.location.isEmpty ? "" : " @ \(c.location)")")
            }
        }

        let snapshotURL = activeDirectory.appendingPathComponent("ScheduleOverview.md")
        try? lines.joined(separator: "\n").write(to: snapshotURL, atomically: true, encoding: .utf8)
    }

    public func saveAttachmentImage(_ data: Data, id: UUID = UUID()) throws -> String {
        try ensureDirectories()
        let url = attachmentsDirectory.appendingPathComponent("\(id.uuidString).png")
        try data.write(to: url, options: .atomic)
        return url.path
    }

    private static func migrateLegacyDirectoryIfNeeded(from legacyDir: URL, to newDir: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyDir.path) else { return }
        let marker = newDir.appendingPathComponent("preferences.json")
        let tasksMarker = newDir.appendingPathComponent("tasks.json")
        guard !fm.fileExists(atPath: marker.path) && !fm.fileExists(atPath: tasksMarker.path) else { return }

        try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
        for filename in syncFilenames + ["storage_config.json", "apikeys.fallback.json"] {
            let src = legacyDir.appendingPathComponent(filename)
            let dst = newDir.appendingPathComponent(filename)
            if fm.fileExists(atPath: src.path) && !fm.fileExists(atPath: dst.path) {
                try? fm.copyItem(at: src, to: dst)
            }
        }
        let oldAtt = legacyDir.appendingPathComponent("attachments", isDirectory: true)
        let newAtt = newDir.appendingPathComponent("attachments", isDirectory: true)
        if fm.fileExists(atPath: oldAtt.path) {
            try? fm.createDirectory(at: newAtt, withIntermediateDirectories: true)
            if let files = try? fm.contentsOfDirectory(at: oldAtt, includingPropertiesForKeys: nil) {
                for f in files {
                    let dst = newAtt.appendingPathComponent(f.lastPathComponent)
                    if !fm.fileExists(atPath: dst.path) {
                        try? fm.copyItem(at: f, to: dst)
                    }
                }
            }
        }
    }

    private func syncFile(from src: URL, to dst: URL) {
        guard fileManager.fileExists(atPath: src.path) else { return }
        if !fileManager.fileExists(atPath: dst.path) {
            try? fileManager.copyItem(at: src, to: dst)
            return
        }
        let srcDate = (try? src.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let dstDate = (try? dst.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        if srcDate > dstDate {
            try? fileManager.removeItem(at: dst)
            try? fileManager.copyItem(at: src, to: dst)
        }
    }

    private func load<T: Decodable>(filename: String, in directory: URL? = nil) -> T? {
        let dir = directory ?? activeDirectory
        let url = dir.appendingPathComponent(filename)
        guard let data = coordinatedReadData(at: url) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, filename: String, in directory: URL? = nil) {
        let dir = directory ?? activeDirectory
        if directory == nil {
            try? ensureDirectories()
        } else {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let url = dir.appendingPathComponent(filename)
        guard let data = try? encoder.encode(value) else { return }
        coordinatedWriteData(data, to: url)
    }

    private func coordinatedReadData(at url: URL) -> Data? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        var readData: Data?
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            readData = try? Data(contentsOf: coordinatedURL)
        }
        if let readData {
            return readData
        }
        return try? Data(contentsOf: url)
    }

    private func coordinatedWriteData(_ data: Data, to url: URL) {
        var coordinatorError: NSError?
        var wrote = false
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            if (try? data.write(to: coordinatedURL, options: .atomic)) != nil {
                wrote = true
            }
        }
        if !wrote {
            try? data.write(to: url, options: .atomic)
        }
    }
}

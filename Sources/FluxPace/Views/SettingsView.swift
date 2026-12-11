import AppKit
import FluxPaceCore
import SwiftUI

struct SettingsView: View {
    @Bindable var appState: AppState

    @State private var draftPrefs: AppPreferences = AppPreferences()
    @State private var apiKeyInput: String = ""
    @State private var connectionStatus: String?
    @State private var isTestingConnection = false
    @State private var showResetAlert = false
    @State private var showClearCalendarAlert = false

    @State private var selectedOpenAIPreset: OpenAIEndpointPreset = .openai
    @State private var useCustomModelInput: Bool = false

    private static let customModelSentinel = "__custom_model__"

    var body: some View {
        TabView {
            aiTab
                .tabItem { Label("AI 引擎", systemImage: "sparkles") }

            scheduleAndCalendarTab
                .tabItem { Label("日程与校园同步", systemImage: "calendar") }

            hotkeyAndNotesTab
                .tabItem { Label("快捷键与笔记", systemImage: "keyboard") }

            dataTab
                .tabItem { Label("数据与 iCloud", systemImage: "icloud") }
        }
        .padding(16)
        .frame(width: 600, height: 520)
        .onAppear {
            syncFromPreferences()
        }
    }

    // MARK: - AI Tab

    private var aiTab: some View {
        Form {
            Picker("AI 服务提供方", selection: $draftPrefs.aiProvider) {
                ForEach(AIProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .onChange(of: draftPrefs.aiProvider) { _, newValue in
                if newValue == .openAICompatible {
                    selectedOpenAIPreset = .openai
                    draftPrefs.aiBaseURL = selectedOpenAIPreset.baseURL
                    draftPrefs.aiModel = selectedOpenAIPreset.recommendedModels.first ?? newValue.defaultModel
                } else {
                    draftPrefs.aiBaseURL = newValue.defaultBaseURL
                    draftPrefs.aiModel = newValue.defaultModel
                }
                apiKeyInput = appState.keychain.loadAPIKey(for: newValue) ?? ""
                useCustomModelInput = false
                connectionStatus = nil
                saveDraft()
            }

            if draftPrefs.aiProvider == .openAICompatible {
                Picker("接口服务商", selection: $selectedOpenAIPreset) {
                    ForEach(OpenAIEndpointPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .onChange(of: selectedOpenAIPreset) { _, preset in
                    if preset != .custom {
                        draftPrefs.aiBaseURL = preset.baseURL
                        if let first = preset.recommendedModels.first {
                            draftPrefs.aiModel = first
                            useCustomModelInput = false
                        }
                        saveDraft()
                    }
                }

                if selectedOpenAIPreset == .custom {
                    TextField("自定义接口地址 (Base URL)", text: $draftPrefs.aiBaseURL)
                        .textFieldStyle(.roundedBorder)
                } else {
                    LabeledContent("接口地址") {
                        Text(draftPrefs.aiBaseURL)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            } else if draftPrefs.aiProvider != .offlineOnly {
                TextField("接口地址 (Base URL)", text: $draftPrefs.aiBaseURL)
                    .textFieldStyle(.roundedBorder)
            }

            if draftPrefs.aiProvider.requiresAPIKey {
                SecureField("API Key（安全保存在系统钥匙串）", text: $apiKeyInput)
                    .textFieldStyle(.roundedBorder)
            }

            if draftPrefs.aiProvider != .offlineOnly {
                HStack(spacing: 8) {
                    Picker("模型名称", selection: modelPickerBinding) {
                        ForEach(availableModelOptions, id: \.self) { model in
                            Text(model).tag(model)
                        }
                        Divider()
                        Text("自定义...").tag(Self.customModelSentinel)
                    }

                    Button {
                        Task { await fetchModels() }
                    } label: {
                        if appState.isFetchingModels {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("拉取模型", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(appState.isFetchingModels)
                    .help("自动拉取当前接口与 Key 可用的全部模型列表")
                }

                if useCustomModelInput {
                    TextField("输入自定义模型名称", text: $draftPrefs.aiModel)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Button("保存配置") {
                    appState.keychain.saveAPIKey(apiKeyInput, for: draftPrefs.aiProvider)
                    saveDraft()
                    connectionStatus = "配置已保存"
                }
                .fluxGlassButton(prominent: true)

                Button {
                    Task { await testConnection() }
                } label: {
                    if isTestingConnection {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("测试连接")
                    }
                }
                .fluxGlassButton(prominent: false)
                .disabled(isTestingConnection)
            }

            if let connectionStatus {
                Text(connectionStatus)
                    .font(.caption)
                    .foregroundStyle(connectionStatus.contains("失败") || connectionStatus.contains("未") ? .orange : .green)
            }
        }
        .formStyle(.grouped)
    }

    private var availableModelOptions: [String] {
        var base: [String]
        if draftPrefs.aiProvider == .openAICompatible {
            base = selectedOpenAIPreset.recommendedModels
        } else {
            base = draftPrefs.aiProvider.recommendedModels
        }
        var merged = base
        for m in appState.fetchedModels where !merged.contains(m) {
            merged.append(m)
        }
        if !draftPrefs.aiModel.isEmpty && !useCustomModelInput && !merged.contains(draftPrefs.aiModel) {
            merged.insert(draftPrefs.aiModel, at: 0)
        }
        return merged
    }

    private var modelPickerBinding: Binding<String> {
        Binding(
            get: {
                if useCustomModelInput {
                    return Self.customModelSentinel
                }
                if availableModelOptions.contains(draftPrefs.aiModel) {
                    return draftPrefs.aiModel
                }
                return Self.customModelSentinel
            },
            set: { newValue in
                if newValue == Self.customModelSentinel {
                    useCustomModelInput = true
                } else {
                    useCustomModelInput = false
                    draftPrefs.aiModel = newValue
                    saveDraft()
                }
            }
        )
    }

    // MARK: - Schedule, Calendar & School Sync Tab

    private var scheduleAndCalendarTab: some View {
        Form {
            Section("作业排期模式") {
                Toggle("使用自定义作业可用时段 + 晚自习/自习课（推荐）", isOn: $draftPrefs.useCustomStudyWindows)
                Toggle("排期自动避开课表正式课程（含课间 \(draftPrefs.classBufferMinutes)m 缓冲）", isOn: $draftPrefs.avoidTimetableClasses)
                Toggle("自动将课表中的「晚自习 / 自习课」纳入可作业时间", isOn: $draftPrefs.includeStudyPeriodClasses)
                Stepper("任务块间缓冲：\(draftPrefs.bufferMinutes) 分钟", value: $draftPrefs.bufferMinutes, in: 0...30, step: 5)
            }

            Section("macOS 原生系统日历联动 (EventKit)") {
                HStack {
                    Text("权限状态：\(appState.calendarAuthState.displayName)")
                        .font(.caption)
                    Spacer()
                    if !appState.calendarAuthState.canReadAndWrite {
                        Button("请求日历权限") {
                            Task { await appState.requestCalendarPermission() }
                        }
                        .controlSize(.small)
                    }
                }
                Toggle("自动将排期写回系统日历", isOn: $draftPrefs.calendarSyncEnabled)
                Toggle(
                    "同时将课表写入系统日历（含晚自习标记）",
                    isOn: Binding(
                        get: { appState.preferences.syncTimetableToCalendar },
                        set: { newValue in
                            draftPrefs.syncTimetableToCalendar = newValue
                            appState.setSyncTimetableToCalendar(newValue)
                        }
                    )
                )
                TextField("专用日历名称", text: $draftPrefs.fluxPaceCalendarName)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("一键清空 FluxPace 写入的日历日程", role: .destructive) {
                        showClearCalendarAlert = true
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(!appState.calendarAuthState.canReadAndWrite)

                    Spacer()
                }
                .alert("确认清空 FluxPace 写入的系统日历日程？", isPresented: $showClearCalendarAlert) {
                    Button("取消", role: .cancel) {}
                    Button("确认清空", role: .destructive) {
                        appState.clearAllCalendarWrites()
                    }
                } message: {
                    Text("将仅删除由 FluxPace 写入系统日历的任务块和课表事件，你在其他日历中的个人日程不会受影响。")
                }
            }

            Section("ManageBac 与教务系统") {
                TextField("ManageBac 网址", text: $draftPrefs.manageBacSchoolURL)
                    .textFieldStyle(.roundedBorder)
                TextField("教务系统课表网址", text: $draftPrefs.academicPortalURL)
                    .textFieldStyle(.roundedBorder)
                TextField("ManageBac iCal (.ics / webcal://) 订阅链接", text: $draftPrefs.manageBacICSURL)
                    .textFieldStyle(.roundedBorder)
                Toggle("启动及后台定时自动拉取 ManageBac DDL", isOn: $draftPrefs.manageBacAutoSyncEnabled)
                Toggle("自动过滤 Class Performance / 平时表现等非任务评分项", isOn: $draftPrefs.filterNonTaskScores)

                if AppFlavor.edition == .campus {
                    Button("恢复校内默认域名") {
                        draftPrefs.manageBacSchoolURL = AppFlavor.defaultManageBacSchoolURL
                        draftPrefs.academicPortalURL = AppFlavor.defaultAcademicPortalURL
                        saveDraft()
                    }
                    .controlSize(.small)
                }
            }

            HStack {
                Spacer()
                Button("应用并重排") {
                    saveDraft()
                    appState.rescheduleAll(fromNow: true, showFeedback: true)
                }
                .fluxGlassButton(prominent: true)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Hotkey & Notes Tab

    private var hotkeyAndNotesTab: some View {
        Form {
            Picker("全局快速捕获快捷键", selection: $draftPrefs.hotKeyPreset) {
                ForEach(HotKeyPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .onChange(of: draftPrefs.hotKeyPreset) { _, _ in
                saveDraft()
            }

            Toggle("捕获任务后默认自动排期", isOn: $draftPrefs.autoScheduleOnCapture)
                .onChange(of: draftPrefs.autoScheduleOnCapture) { _, _ in saveDraft() }

            Toggle("到点提醒通知（仅 .app 包启用）", isOn: $draftPrefs.notificationsEnabled)
                .onChange(of: draftPrefs.notificationsEnabled) { _, newValue in
                    saveDraft()
                    if newValue {
                        Task { await appState.notifications.requestPermissionIfNeeded() }
                    }
                }

            HStack {
                TextField("Markdown 笔记归档目录", text: $draftPrefs.notesDirectoryPath)
                    .textFieldStyle(.roundedBorder)
                Button("选择文件夹...") {
                    chooseNotesFolder()
                }
            }
            Text("可直接选定你的 Obsidian Vault 收件箱目录，实现碎片灵感自动入库。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    // MARK: - Data & iCloud Tab

    private var dataTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("跨版本共享与 iCloud Drive 同步")
                        .font(.subheadline.weight(.semibold))

                    HStack {
                        Toggle(
                            "开启 iCloud Drive 同步（Mac 与 iPhone 文件/后续移动端共用）",
                            isOn: Binding(
                                get: { appState.isICloudSyncEnabled },
                                set: { appState.toggleICloudSync($0) }
                            )
                        )
                        Spacer()
                    }

                    Text(
                        PersistenceStore.isICloudDriveAvailable
                            ? "iCloud Drive 可用：校内版与对外版默认共用同一份本地数据；开启同步后数据会实时保存在 iCloud 云盘 `FluxPace` 目录，并自动生成 `ScheduleOverview.md` 供手机随时查看。"
                            : "未检测到本机 iCloud Drive（请确认系统设置已登录 Apple ID 并开启 iCloud 云盘）。当前使用本机共享目录。"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                    Text("当前存储路径：\(appState.storageDirectoryPath)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)

                    HStack(spacing: 10) {
                        Button("打开当前数据目录") {
                            NSWorkspace.shared.open(appState.persistence.activeDirectory)
                        }
                        .fluxGlassButton(prominent: false)

                        Button("从磁盘立即刷新") {
                            appState.reloadFromDisk()
                            syncFromPreferences()
                        }
                        .fluxGlassButton(prominent: false)
                    }
                    .controlSize(.small)
                }
                .padding(14)
                .fluxContentCard(cornerRadius: 14)

                VStack(alignment: .leading, spacing: 10) {
                    Text("示例数据与校准重置")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 10) {
                        Button("加载体验示例数据") {
                            appState.loadSampleDemoData()
                        }
                        .fluxGlassButton(prominent: false)

                        Button("加载示例课表（含晚自习）") {
                            appState.loadSampleTimetableData()
                        }
                        .fluxGlassButton(prominent: false)
                    }
                    .controlSize(.small)

                    Button("重置自适应时间校准历史", role: .destructive) {
                        showResetAlert = true
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .alert("确认重置校准历史？", isPresented: $showResetAlert) {
                        Button("取消", role: .cancel) {}
                        Button("确认重置", role: .destructive) {
                            appState.resetAllCalibration()
                        }
                    } message: {
                        Text("将清空已完成耗时样本，校准系数将恢复为初始 1.0×，现有任务与笔记保留不变。")
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fluxContentCard(cornerRadius: 14)
            }
            .padding(12)
        }
    }

    private func syncFromPreferences() {
        draftPrefs = appState.preferences
        apiKeyInput = appState.keychain.loadAPIKey(for: draftPrefs.aiProvider) ?? ""
        selectedOpenAIPreset = OpenAIEndpointPreset.matching(baseURL: draftPrefs.aiBaseURL)
        useCustomModelInput = !availableModelOptions.contains(draftPrefs.aiModel)
    }

    private func saveDraft() {
        appState.updatePreferences(draftPrefs)
    }

    private func fetchModels() async {
        appState.keychain.saveAPIKey(apiKeyInput, for: draftPrefs.aiProvider)
        saveDraft()
        do {
            let models = try await appState.fetchAvailableAIModels(for: draftPrefs, apiKey: apiKeyInput)
            connectionStatus = "已拉取 \(models.count) 个可用模型，请在上方「模型名称」下拉选择。"
            if !models.isEmpty && !models.contains(draftPrefs.aiModel) {
                useCustomModelInput = false
            }
        } catch {
            connectionStatus = "拉取模型失败：\(error.localizedDescription)"
        }
    }

    private func testConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }
        appState.keychain.saveAPIKey(apiKeyInput, for: draftPrefs.aiProvider)
        saveDraft()
        do {
            connectionStatus = try await appState.aiService.testConnection(preferences: draftPrefs, apiKey: apiKeyInput)
        } catch {
            connectionStatus = "连接失败：\(error.localizedDescription)"
        }
    }

    private func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            draftPrefs.notesDirectoryPath = url.path
            saveDraft()
        }
    }
}

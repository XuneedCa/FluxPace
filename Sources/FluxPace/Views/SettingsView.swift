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
    @State private var showClearSampleAlert = false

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
            appState.refreshCalendarState()
            appState.refreshRemindersState()
            syncFromPreferences()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.refreshCalendarState()
            appState.refreshRemindersState()
            syncFromPreferences()
        }
        .overlay(alignment: .bottom) {
            if let banner = appState.statusBanner {
                Text(banner.message)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .fluxGlassSurface(cornerRadius: 999)
                    .padding(.bottom, 12)
            }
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
                    selectedOpenAIPreset = .deepseek
                    draftPrefs.aiBaseURL = selectedOpenAIPreset.baseURL
                    draftPrefs.aiModel = selectedOpenAIPreset.recommendedModels.first ?? "deepseek-chat"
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
                SecureField("API Key", text: $apiKeyInput)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    Text("保存在系统钥匙串")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if draftPrefs.aiProvider == .openAICompatible,
                       let consoleURLString = selectedOpenAIPreset.apiKeysConsoleURL,
                       let consoleURL = URL(string: consoleURLString) {
                        Button(selectedOpenAIPreset == .deepseek ? "前往 DeepSeek 开放平台获取 Key ↗" : "前往平台获取 API Key ↗") {
                            NSWorkspace.shared.open(consoleURL)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                    }
                }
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
                    .help("拉取当前接口可用的模型列表")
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
                Toggle("提前完成时自动前移后续任务", isOn: $draftPrefs.autoPullForwardOnEarlyFinish)
                Stepper("提前完成后休息缓冲：\(draftPrefs.earlyFinishRestBufferMinutes) 分钟", value: $draftPrefs.earlyFinishRestBufferMinutes, in: 0...30, step: 5)
            }

            Section("番茄钟休息节律") {
                Toggle("连续专注后提醒休息", isOn: $draftPrefs.pomodoroBreakEnabled)
                    .onChange(of: draftPrefs.pomodoroBreakEnabled) { _, _ in saveDraft() }

                Stepper("单轮专注时长：\(draftPrefs.pomodoroFocusMinutes) 分钟", value: $draftPrefs.pomodoroFocusMinutes, in: 15...90, step: 5)
                    .onChange(of: draftPrefs.pomodoroFocusMinutes) { _, _ in saveDraft() }

                Stepper("每次休息时长：\(draftPrefs.pomodoroBreakMinutes) 分钟", value: $draftPrefs.pomodoroBreakMinutes, in: 3...30, step: 1)
                    .onChange(of: draftPrefs.pomodoroBreakMinutes) { _, _ in saveDraft() }

                Text("连续专注达到设定时长后，会在菜单栏与看板提示你起身休息，也可以继续当前任务。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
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

                if appState.calendarAuthState.canReadAndWrite {
                    HStack {
                        Text("读取忙碌日程（默认全部读取，取消勾选可排除）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("刷新日历") {
                            appState.refreshCalendarState()
                        }
                        .controlSize(.mini)
                    }

                    if appState.availableCalendars.isEmpty {
                        Text("没有读取到系统日历")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.availableCalendars) { cal in
                            Toggle(isOn: Binding(
                                get: { !draftPrefs.ignoredCalendarIDs.contains(cal.id) },
                                set: { included in
                                    if included {
                                        draftPrefs.ignoredCalendarIDs.removeAll { $0 == cal.id }
                                    } else if !draftPrefs.ignoredCalendarIDs.contains(cal.id) {
                                        draftPrefs.ignoredCalendarIDs.append(cal.id)
                                    }
                                    saveDraft()
                                }
                            )) {
                                HStack(spacing: 6) {
                                    Text(cal.title)
                                    Text(cal.sourceTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if !cal.isWritable {
                                        Text("只读")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                HStack {
                    Button("清空日历日程", role: .destructive) {
                        showClearCalendarAlert = true
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(!appState.calendarAuthState.canReadAndWrite)

                    Spacer()
                }
                .alert("清空 FluxPace 写入的日历日程？", isPresented: $showClearCalendarAlert) {
                    Button("取消", role: .cancel) {}
                    Button("清空日程", role: .destructive) {
                        appState.clearAllCalendarWrites()
                    }
                } message: {
                    Text("只删除 FluxPace 同步的任务和课表日程，不会影响你的其他日历。删除后可通过「重排剩余任务」重新写入。")
                }
            }

            Section("Apple 提醒事项双向同步 (EventKit)") {
                HStack {
                    Text("权限状态：\(appState.remindersAuthState.displayName)")
                        .font(.caption)
                    Spacer()
                    if !appState.remindersAuthState.canReadAndWrite {
                        Button("请求提醒权限") {
                            Task {
                                await appState.requestRemindersPermission()
                                syncFromPreferences()
                            }
                        }
                        .controlSize(.small)
                    } else {
                        HStack(spacing: 8) {
                            if appState.isSyncingReminders {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Button("立即同步") {
                                saveDraft()
                                Task { await appState.syncRemindersBidirectional(silent: false) }
                            }
                            .controlSize(.small)
                            .disabled(appState.isSyncingReminders)
                        }
                    }
                }
                Toggle("启用 Apple 提醒事项双向同步", isOn: $draftPrefs.remindersSyncEnabled)
                    .onChange(of: draftPrefs.remindersSyncEnabled) { _, newValue in
                        saveDraft()
                        if newValue && appState.remindersAuthState.canReadAndWrite {
                            Task { await appState.syncRemindersBidirectional(silent: false) }
                        }
                    }

                if appState.remindersAuthState.canReadAndWrite {
                    HStack {
                        Text("读取列表（默认全部读取，取消勾选可排除）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("刷新列表") {
                            appState.refreshRemindersState()
                        }
                        .controlSize(.mini)
                    }

                    if appState.availableReminderLists.isEmpty {
                        Text("没有读取到提醒事项列表")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.availableReminderLists) { list in
                            Toggle(isOn: Binding(
                                get: { !draftPrefs.ignoredReminderListIDs.contains(list.id) },
                                set: { included in
                                    if included {
                                        draftPrefs.ignoredReminderListIDs.removeAll { $0 == list.id }
                                    } else if !draftPrefs.ignoredReminderListIDs.contains(list.id) {
                                        draftPrefs.ignoredReminderListIDs.append(list.id)
                                    }
                                    saveDraft()
                                }
                            )) {
                                HStack(spacing: 6) {
                                    Text(list.title)
                                    Text(list.sourceTitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if !list.isWritable {
                                        Text("只读")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                TextField("FluxPace 新建任务写入列表", text: $draftPrefs.remindersListName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        saveDraft()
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
                Toggle("自动忽略 Class Performance 等非作业评分", isOn: $draftPrefs.filterNonTaskScores)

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

            Toggle("到点提醒通知", isOn: $draftPrefs.notificationsEnabled)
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
            Text("可直接选定你的 Obsidian Vault 收件箱目录，实现笔记自动归档。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Toggle("同步任务到 FluxPaceTasks.md（支持 Obsidian 打勾回读）", isOn: $draftPrefs.markdownTaskSyncEnabled)
                .onChange(of: draftPrefs.markdownTaskSyncEnabled) { _, _ in saveDraft() }

            HStack {
                Button("立即同步 Markdown 任务状态") {
                    saveDraft()
                    appState.syncMarkdownTasks(silent: false)
                }
                .controlSize(.small)
                Spacer()
            }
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
                            "开启 iCloud Drive 同步",
                            isOn: Binding(
                                get: { appState.isICloudSyncEnabled },
                                set: { appState.toggleICloudSync($0) }
                            )
                        )
                        Spacer()
                    }

                    Text(
                        PersistenceStore.isICloudDriveAvailable
                            ? "多台 Mac 共用同一份数据，并生成 ScheduleOverview.md 供随时查看。"
                            : "未检测到 iCloud Drive，请确认已登录 Apple ID 并开启 iCloud 云盘，当前使用本机目录。"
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
                    Text("应用更新与新手引导")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 10) {
                        Text("当前版本：\(appState.currentAppVersionString)")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button {
                            Task { await appState.checkForUpdates(manual: true) }
                        } label: {
                            if appState.isCheckingForUpdates {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("检查更新")
                            }
                        }
                        .fluxGlassButton(prominent: false)
                        .disabled(appState.isCheckingForUpdates)

                        Button("重新打开新手引导") {
                            appState.reopenOnboarding()
                        }
                        .fluxGlassButton(prominent: false)
                    }
                    .controlSize(.small)

                    if let skipped = appState.preferences.skippedUpdateVersion {
                        HStack(spacing: 8) {
                            Text("已跳过版本：\(skipped)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Button("恢复提醒") {
                                appState.resetSkippedUpdateVersion()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fluxContentCard(cornerRadius: 14)

                VStack(alignment: .leading, spacing: 10) {
                    Text("示例数据与校准重置")
                        .font(.subheadline.weight(.semibold))

                    HStack(spacing: 10) {
                        Button("加载示例数据") {
                            appState.loadSampleDemoData()
                        }
                        .fluxGlassButton(prominent: false)

                        Button("加载示例课表") {
                            appState.loadSampleTimetableData()
                        }
                        .fluxGlassButton(prominent: false)

                        Button("清除示例数据", role: .destructive) {
                            showClearSampleAlert = true
                        }
                        .fluxGlassButton(prominent: false)
                        .disabled(!appState.hasSampleData)
                    }
                    .controlSize(.small)
                    .alert("清除示例数据？", isPresented: $showClearSampleAlert) {
                        Button("取消", role: .cancel) {}
                        Button("清除示例", role: .destructive) {
                            appState.clearSampleData()
                        }
                    } message: {
                        Text("只移除内置示例任务、示例笔记、示例课表、IB 示例 DDL 和示例耗时记录，你的个人数据会全部保留。")
                    }

                    Button("重置时间校准记录", role: .destructive) {
                        showResetAlert = true
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .alert("重置时间校准记录？", isPresented: $showResetAlert) {
                        Button("取消", role: .cancel) {}
                        Button("重置记录", role: .destructive) {
                            appState.resetAllCalibration()
                        }
                    } message: {
                        Text("会清空所有已完成任务的耗时记录，耗时倍率恢复为 1.0×，且无法撤销。任务和笔记不受影响。")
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

import AppKit
import FluxPaceCore
import SwiftUI

struct OnboardingSheet: View {
    @Bindable var appState: AppState
    let onOpenQuickCapture: () -> Void

    @State private var step: Int = 0
    @State private var selectedAIMode: AIModeChoice = .deepseek
    @State private var apiKeyInput: String = ""
    @State private var icsURLInput: String = ""
    @State private var isTestingAI: Bool = false
    @State private var aiTestFeedback: String?
    @State private var sampleLoadedFeedback: String?

    enum AIModeChoice: String, CaseIterable, Identifiable {
        case deepseek = "DeepSeek（推荐）"
        case gemini = "Gemini"
        case offline = "先用离线规则"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case 0:
                        permissionsStep
                    case 1:
                        scheduleAndSampleStep
                    default:
                        aiAndFirstCaptureStep
                    }
                }
                .padding(20)
            }

            Divider()

            footerBar
        }
        .frame(width: 560, height: 470)
        .onAppear {
            icsURLInput = appState.preferences.manageBacICSURL
            if appState.preferences.aiProvider == .gemini {
                selectedAIMode = .gemini
                apiKeyInput = appState.keychain.loadAPIKey(for: .gemini) ?? ""
            } else if appState.preferences.aiProvider == .offlineOnly {
                selectedAIMode = .offline
            } else {
                selectedAIMode = .deepseek
                apiKeyInput = appState.keychain.loadAPIKey(for: .openAICompatible) ?? ""
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("快速上手 \(AppFlavor.displayName)")
                    .font(.headline)
                Text("3 步完成基础连接，之后随时可在「设置」调整")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(idx == step ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(width: idx == step ? 22 : 10, height: 6)
                }
            }

            Button("先跳过") {
                appState.completeOnboarding()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, 8)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Step 1: Calendar & Reminders

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("第 1 步 · 连接系统日程与提醒事项")
                .font(.title3.weight(.semibold))
            Text("用于自动避开你的已有日程，并同步未完成提醒。不授权也可以正常使用本地排期。")
                .font(.caption)
                .foregroundStyle(.secondary)

            permissionCard(
                title: "系统日历",
                subtitle: "读取忙碌日程避让冲突，并将任务块写回 FluxPace 专用日历",
                symbol: "calendar",
                granted: appState.calendarAuthState.canReadAndWrite,
                statusText: appState.calendarAuthState.displayName,
                actionTitle: "连接系统日历"
            ) {
                Task { await appState.requestCalendarPermission() }
            }

            permissionCard(
                title: "Apple 提醒事项",
                subtitle: "默认读取所有提醒事项列表（可在设置排除），完成状态双向同步",
                symbol: "checklist",
                granted: appState.remindersAuthState.canReadAndWrite,
                statusText: appState.remindersAuthState.displayName,
                actionTitle: "连接提醒事项"
            ) {
                Task { await appState.requestRemindersPermission() }
            }
        }
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        symbol: String,
        granted: Bool,
        statusText: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(granted ? .green : Color.accentColor)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                    Text(statusText)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background((granted ? Color.green : Color.secondary).opacity(0.14), in: Capsule())
                        .foregroundStyle(granted ? .green : .secondary)
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.title3)
            } else {
                Button(actionTitle, action: action)
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
            }
        }
        .padding(14)
        .fluxContentCard(cornerRadius: 14)
    }

    // MARK: - Step 2: Schedule & School / Sample Data

    private var scheduleAndSampleStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppFlavor.edition == .campus ? "第 2 步 · 设定可用时段与学业源" : "第 2 步 · 确认每日可专注时段")
                .font(.title3.weight(.semibold))

            Text("FluxPace 只会把任务排进你的空闲时段，自动避开正式上课与忙碌日程。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if AppFlavor.edition == .campus {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ManageBac 日历订阅链接（选填）")
                        .font(.subheadline.weight(.medium))
                    HStack(spacing: 8) {
                        TextField("粘贴 webcal:// 或 https://.../ical 链接", text: $icsURLInput)
                            .textFieldStyle(.roundedBorder)
                        Button("保存并拉取") {
                            var updated = appState.preferences
                            updated.manageBacICSURL = icsURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            appState.updatePreferences(updated)
                            Task { await appState.syncManageBacFromICS(silent: false) }
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                        .disabled(icsURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("没有订阅链接时，进入「ManageBac DDL」或「课表与时段」页登录网页即可导入")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .fluxContentCard(cornerRadius: 14)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("默认作业时段已准备就绪")
                        .font(.subheadline.weight(.medium))
                    Text("你可以在「课表与时段」自定义每周可用窗口，或导入课表让软件自动避开上课并利用晚自习。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fluxContentCard(cornerRadius: 14)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("想先看排期效果？")
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 10) {
                    Button("加载示例任务与 DDL") {
                        appState.loadSampleDemoData()
                        sampleLoadedFeedback = "已加入示例任务和 ManageBac DDL，完成引导后即可在时间轴查看"
                    }
                    .fluxGlassButton(prominent: false)

                    Button("加载示例课表") {
                        appState.loadSampleTimetableData()
                        sampleLoadedFeedback = "已加载示例周课表与晚自习时段"
                    }
                    .fluxGlassButton(prominent: false)

                    if appState.hasSampleData {
                        Button("清除示例数据", role: .destructive) {
                            appState.clearSampleData()
                            sampleLoadedFeedback = "已清除示例数据"
                        }
                        .fluxGlassButton(prominent: false)
                    }
                }
                .controlSize(.small)

                if let sampleLoadedFeedback {
                    Text(sampleLoadedFeedback)
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fluxContentCard(cornerRadius: 14)
        }
    }

    // MARK: - Step 3: DeepSeek / AI & First Capture

    private var aiAndFirstCaptureStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("第 3 步 · 配置 AI 拆解与首次捕获")
                .font(.title3.weight(.semibold))

            Picker("AI 模式", selection: $selectedAIMode) {
                ForEach(AIModeChoice.allCases) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: selectedAIMode) { _, mode in
                aiTestFeedback = nil
                switch mode {
                case .deepseek:
                    apiKeyInput = appState.keychain.loadAPIKey(for: .openAICompatible) ?? ""
                case .gemini:
                    apiKeyInput = appState.keychain.loadAPIKey(for: .gemini) ?? ""
                case .offline:
                    apiKeyInput = ""
                }
            }

            if selectedAIMode == .deepseek {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("推荐：DeepSeek 开放平台（deepseek-chat）")
                                .font(.subheadline.weight(.medium))
                            Text("国内直连、按量付费，粘贴截图时会自动通过本地 OCR 识别文字后交由 DeepSeek 拆解")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("前往 DeepSeek 开放平台获取 Key ↗") {
                            if let url = URL(string: OpenAIEndpointPreset.deepSeekConsoleURL) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                    }

                    Text("步骤：登录平台 → 进入「API keys」→ 创建 Key 并粘贴到下方")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        SecureField("粘贴 DeepSeek API Key (sk-...)", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            Task { await saveAndTestAI() }
                        } label: {
                            if isTestingAI {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("测试连接")
                            }
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTestingAI)
                    }
                }
                .padding(14)
                .fluxContentCard(cornerRadius: 14)
            } else if selectedAIMode == .gemini {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Google Gemini（支持直接理解截图与课表图片）")
                        .font(.subheadline.weight(.medium))
                    HStack(spacing: 8) {
                        SecureField("粘贴 Gemini API Key", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            Task { await saveAndTestAI() }
                        } label: {
                            if isTestingAI {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("测试连接")
                            }
                        }
                        .fluxGlassButton(prominent: false)
                        .controlSize(.small)
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTestingAI)
                    }
                }
                .padding(14)
                .fluxContentCard(cornerRadius: 14)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("纯离线本地规则模式")
                        .font(.subheadline.weight(.medium))
                    Text("不需要 API Key，使用本地 Vision OCR 与规则识别时长、截止时间与子步骤；之后可在「设置 > AI 引擎」随时切换。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fluxContentCard(cornerRadius: 14)
            }

            if let aiTestFeedback {
                Text(aiTestFeedback)
                    .font(.caption)
                    .foregroundStyle(aiTestFeedback.contains("成功") ? .green : .orange)
            }

            HStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(Color.accentColor)
                Text("记第一条任务：在任何应用按 \(appState.preferences.hotKeyPreset.displayName) 唤出快速捕获，回车即可自动排进时间轴。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
    }

    private var footerBar: some View {
        HStack {
            if step > 0 {
                Button("上一步") {
                    step -= 1
                }
                .fluxGlassButton(prominent: false)
            }

            Spacer()

            if step < 2 {
                Button("下一步") {
                    step += 1
                }
                .fluxGlassButton(prominent: true)
            } else {
                Button("记录第一条任务") {
                    applyAISettings()
                    appState.completeOnboarding()
                    onOpenQuickCapture()
                }
                .fluxGlassButton(prominent: false)

                Button("开始使用") {
                    applyAISettings()
                    appState.completeOnboarding()
                }
                .fluxGlassButton(prominent: true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func applyAISettings() {
        var updated = appState.preferences
        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        switch selectedAIMode {
        case .deepseek:
            updated.aiProvider = .openAICompatible
            updated.aiBaseURL = OpenAIEndpointPreset.deepseek.baseURL
            updated.aiModel = "deepseek-chat"
            if !trimmedKey.isEmpty {
                appState.keychain.saveAPIKey(trimmedKey, for: .openAICompatible)
            }
        case .gemini:
            updated.aiProvider = .gemini
            updated.aiBaseURL = AIProviderKind.gemini.defaultBaseURL
            updated.aiModel = AIProviderKind.gemini.defaultModel
            if !trimmedKey.isEmpty {
                appState.keychain.saveAPIKey(trimmedKey, for: .gemini)
            }
        case .offline:
            updated.aiProvider = .offlineOnly
            updated.aiBaseURL = ""
            updated.aiModel = AIProviderKind.offlineOnly.defaultModel
        }
        appState.updatePreferences(updated)
    }

    private func saveAndTestAI() async {
        isTestingAI = true
        defer { isTestingAI = false }
        applyAISettings()
        do {
            aiTestFeedback = try await appState.aiService.testConnection(
                preferences: appState.preferences,
                apiKey: apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch {
            aiTestFeedback = "连接失败：\(error.localizedDescription)"
        }
    }
}

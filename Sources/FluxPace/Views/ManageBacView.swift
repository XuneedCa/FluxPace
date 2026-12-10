import AppKit
import FluxPaceCore
import SwiftUI
import UniformTypeIdentifiers

struct ManageBacView: View {
    @Bindable var appState: AppState

    @State private var showWebLoginSheet = false
    @State private var showPasteExtractSheet = false
    @State private var showICSEditor = false
    @State private var showFilteredScores = false
    @State private var icsInput: String = ""
    @State private var selectedFilter: AcademicWorkType? = nil

    var body: some View {
        Group {
            if appState.upcomingManageBacItems.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        statusSummaryRow
                        kpiStrip
                        filterBar

                        if !filteredNonTaskItems.isEmpty {
                            filteredScoresDisclosure
                        }

                        if filteredItems.isEmpty {
                            Text("当前筛选分类下暂无 DDL。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 20)
                                .frame(maxWidth: .infinity, alignment: .center)
                        } else {
                            ForEach(filteredItems) { item in
                                ManageBacItemCard(appState: appState, item: item)
                            }
                        }
                    }
                    .padding(18)
                }
                .fluxScrollEdgeSoft()
            }
        }
        .navigationTitle("ManageBac DDL")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showWebLoginSheet = true
                } label: {
                    Label("网页登录 AI 抓取", systemImage: "globe")
                }

                Button {
                    Task { await appState.syncManageBacFromICS(silent: false) }
                } label: {
                    if appState.isSyncingManageBac {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("立即同步", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(appState.isSyncingManageBac)

                Menu {
                    Button {
                        showPasteExtractSheet = true
                    } label: {
                        Label("粘贴网页 / 截图 AI 提取", systemImage: "sparkles.rectangle.stack")
                    }

                    Button {
                        icsInput = appState.preferences.manageBacICSURL
                        showICSEditor = true
                    } label: {
                        Label("绑定 iCal 订阅链接", systemImage: "link")
                    }

                    Button {
                        importLocalICS()
                    } label: {
                        Label("导入本地 .ics 文件", systemImage: "square.and.arrow.down")
                    }

                    Divider()

                    Button {
                        appState.loadSampleManageBacData()
                    } label: {
                        Label("加载 IB 示例 DDL", systemImage: "wand.and.stars")
                    }
                } label: {
                    Label("更多导入方式", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showWebLoginSheet) {
            ManageBacWebSheet(appState: appState)
        }
        .sheet(isPresented: $showPasteExtractSheet) {
            ManageBacPasteExtractSheet(appState: appState)
        }
        .sheet(isPresented: $showICSEditor) {
            icsEditorSheet
        }
        .onAppear {
            icsInput = appState.preferences.manageBacICSURL
        }
    }

    // MARK: - Header & Controls

    private var statusSummaryRow: some View {
        HStack(spacing: 10) {
            Text("Exam / Quiz 自动考前多天分散复习；Project / Essay / Lab Report / Presentation 强制按天分散拆解。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if !appState.preferences.manageBacICSURL.isEmpty {
                Label("已绑定 iCal 自动同步", systemImage: "checkmark.circle.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.12), in: Capsule())
            }
        }
    }

    private var kpiStrip: some View {
        let items = appState.upcomingManageBacItems
        let examCount = items.filter { $0.workType == .examOrQuiz }.count
        let majorCount = items.filter { $0.workType == .majorDeliverable }.count
        let plannedBlocks = appState.tasks.filter { $0.externalSourceID != nil && $0.status != .completed }.count

        return HStack(spacing: 10) {
            kpiPill(title: "未来 DDL", value: "\(items.count) 项", tint: .blue)
            kpiPill(title: "考试/测验", value: "\(examCount) 场", tint: .orange)
            kpiPill(title: "长周期大作业", value: "\(majorCount) 项", tint: .purple)
            kpiPill(title: "已拆解学习块", value: "\(plannedBlocks) 块", tint: .green)

            Spacer()

            if let lastSync = appState.preferences.manageBacLastSyncAt {
                Text("上次同步：\(FlowFormatters.shortDateTime.string(from: lastSync))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if items.contains(where: { !$0.isPlanned && $0.workType != .generalEvent }) {
                Button("一键全部规划") {
                    appState.planAllUnplannedManageBacItems()
                }
                .fluxGlassButton(prominent: true)
                .controlSize(.small)
            }
        }
    }

    private func kpiPill(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Button("全部") { selectedFilter = nil }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(selectedFilter == nil ? .accentColor : .secondary)
                .controlSize(.small)

            ForEach([AcademicWorkType.examOrQuiz, .majorDeliverable, .homework, .generalEvent]) { type in
                Button {
                    selectedFilter = type
                } label: {
                    Label(type.shortName, systemImage: type.symbolName)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(selectedFilter == type ? type.tintColor : .secondary)
                .controlSize(.small)
            }

            Spacer()

            if let err = appState.manageBacSyncError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
    }

    private var filteredNonTaskItems: [ManageBacItem] {
        guard appState.preferences.filterNonTaskScores else { return [] }
        return appState.upcomingManageBacItems.filter { $0.workType == .nonTaskScore }
    }

    private var filteredItems: [ManageBacItem] {
        let base = appState.upcomingManageBacItems.filter { item in
            if appState.preferences.filterNonTaskScores && item.workType == .nonTaskScore {
                return false
            }
            return true
        }
        guard let selectedFilter else { return base }
        return base.filter { $0.workType == selectedFilter }
    }

    private var filteredScoresDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("已自动滤除 \(filteredNonTaskItems.count) 项非任务评分（如 Class Performance / 平时分）", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(showFilteredScores ? "收起" : "查看或恢复") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showFilteredScores.toggle()
                    }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            if showFilteredScores {
                ForEach(filteredNonTaskItems) { item in
                    HStack {
                        Text(item.subject)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(item.title)
                            .font(.caption)
                        Spacer()
                        Button("恢复为作业") {
                            appState.restoreNonTaskManageBacItem(id: item.id, as: .homework)
                        }
                        .font(.caption2)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "graduationcap.circle")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("尚未拉取 ManageBac 截止日期")
                .font(.title3.weight(.semibold))
            Text("点击上方「网页登录抓取」直接登录学校 ManageBac 自动提取订阅或任务，或粘贴你的 ManageBac Calendar iCal (.ics / webcal://) 链接。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            FluxGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button("网页登录 AI 抓取") {
                        showWebLoginSheet = true
                    }
                    .fluxGlassButton(prominent: true)

                    Button("粘贴网页/截图 AI 提取") {
                        showPasteExtractSheet = true
                    }
                    .fluxGlassButton(prominent: false)

                    Button("绑定 iCal 订阅链接") {
                        icsInput = appState.preferences.manageBacICSURL
                        showICSEditor = true
                    }
                    .fluxGlassButton(prominent: false)

                    Button("加载 IB 示例体验分散排期") {
                        appState.loadSampleManageBacData()
                    }
                    .fluxGlassButton(prominent: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private var icsEditorSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配置 ManageBac iCal (.ics) 订阅链接")
                .font(.headline)

            Text("在 ManageBac 网页端打开 Calendar → Subscribe to Calendar，复制 `webcal://` 或 `https://...ics` 链接粘贴到下方。配置后 FluxPace 会在启动和后台自动拉取最新 DDL。")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("https://yourschool.managebac.com/student/calendar/...ics", text: $icsInput)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("取消") { showICSEditor = false }
                Button("保存并立即同步") {
                    var prefs = appState.preferences
                    prefs.manageBacICSURL = icsInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    appState.updatePreferences(prefs)
                    showICSEditor = false
                    Task { await appState.syncManageBacFromICS(silent: false) }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func importLocalICS() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            appState.importManageBacFromLocalICS(url: url)
        }
    }
}

private struct ManageBacItemCard: View {
    @Bindable var appState: AppState
    let item: ManageBacItem

    var body: some View {
        let linkedTasks = appState.scheduledTasks(forGroupID: item.plannedGroupID)
        let daysLeft = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: item.dueDate)).day ?? 0)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Label(item.subject, systemImage: "book.closed")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())

                Picker("", selection: Binding(
                    get: { item.workType },
                    set: { newType in
                        appState.updateManageBacItemWorkType(id: item.id, workType: newType)
                    }
                )) {
                    ForEach(AcademicWorkType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .labelsHidden()
                .frame(width: 145)
                .controlSize(.small)

                Text(daysLeft == 0 ? "今天截止" : "还剩 \(daysLeft) 天")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((daysLeft <= 2 ? Color.red : Color.orange).opacity(0.14), in: Capsule())
                    .foregroundStyle(daysLeft <= 2 ? .red : .orange)

                Text("DDL: \(FlowFormatters.shortDateTime.string(from: item.dueDate))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                if item.workType != .generalEvent {
                    Button(item.isPlanned ? "重新分散排期" : "生成跨天计划") {
                        appState.planManageBacItem(id: item.id)
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                }

                Button(role: .destructive) {
                    appState.deleteManageBacItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            Text(item.title)
                .font(.headline)

            if !item.details.isEmpty {
                Text(item.details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !linkedTasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    let uniqueDayCount = Set(linkedTasks.compactMap { $0.scheduledStart.map { Calendar.current.startOfDay(for: $0) } }).count
                    let totalMinutes = linkedTasks.map(\.calibratedMinutes).reduce(0, +)
                    Text("已自动拆解为 \(linkedTasks.count) 个时段（分散在 \(max(1, uniqueDayCount)) 个不同日期 · 合计 \(totalMinutes)m）")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(item.workType.tintColor)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(linkedTasks) { t in
                                sessionChip(t)
                            }
                        }
                    }
                }
                .padding(10)
                .background(item.workType.tintColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(16)
        .fluxContentCard(cornerRadius: 16)
    }

    private func sessionChip(_ task: FlowTask) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let start = task.scheduledStart {
                    Text(FlowFormatters.shortMonthDay.string(from: start))
                        .font(.caption2.weight(.semibold))
                    Text(FlowFormatters.timeOnly.string(from: start))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("待排期")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Text("\(task.calibratedMinutes)m")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(task.title)
                .font(.caption2)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: 175, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(task.status == .completed ? Color.green.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}


private struct ManageBacPasteExtractSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var pastedText: String = ""
    @State private var imageData: Data?
    @State private var isAnalyzing: Bool = false
    @State private var result: ManageBacAIExtractionResult?
    @State private var drafts: [DraftManageBacItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("粘贴 ManageBac 网页内容或截图，AI 自动提取 DDL", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button("粘贴剪贴板") { pasteClipboard() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("选图") { pickImage() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            Text("如果在 Safari / Chrome 里已经登录了 ManageBac，只需全选复制 (⌘A ⌘C) 任务页文本或截张图粘贴到这里，AI 会自动识别所有 DDL 并跨天拆解。")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $pastedText)
                .font(.body)
                .frame(height: 120)
                .padding(6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let imageData, let img = NSImage(data: imageData) {
                HStack {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text("已附带截图")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("移除") { self.imageData = nil }
                        .font(.caption)
                        .buttonStyle(.borderless)
                }
            }

            if let result {
                Text(result.summaryNote)
                    .font(.caption)
                    .foregroundStyle(result.usedAI ? .green : .orange)

                List {
                    ForEach($drafts) { $draft in
                        HStack {
                            Toggle("", isOn: $draft.isSelected).labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(draft.item.title).font(.caption.weight(.semibold))
                                Text("\(draft.item.subject) · \(FlowFormatters.shortDateTime.string(from: draft.item.dueDate))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $draft.item.workType) {
                                ForEach(AcademicWorkType.allCases) { t in
                                    Text(t.shortName).tag(t)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 110)
                            .controlSize(.mini)
                        }
                    }
                }
                .frame(height: 170)
                .listStyle(.bordered)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                if drafts.isEmpty {
                    Button {
                        Task { await runExtract() }
                    } label: {
                        if isAnalyzing { ProgressView().controlSize(.small) } else { Text("AI 提取 DDL") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData == nil) || isAnalyzing)
                } else {
                    Button("导入选中项并跨天排期") {
                        let chosen = drafts.filter(\.isSelected).map(\.item)
                        appState.mergeManageBacItems(chosen, autoPlan: true, sourceLabel: "ManageBac 粘贴 AI 提取")
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(drafts.filter(\.isSelected).isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: 620)
    }

    private func runExtract() async {
        isAnalyzing = true
        defer { isAnalyzing = false }
        let res = await appState.extractManageBacDDLsWithAI(
            pageText: pastedText,
            pageURL: appState.preferences.manageBacSchoolURL,
            screenshotPNG: imageData
        )
        result = res
        drafts = res.items.map { DraftManageBacItem(item: $0, isSelected: $0.workType != .generalEvent) }
    }

    private func pasteClipboard() {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            self.imageData = png
        }
        if let str = pb.string(forType: .string), !str.isEmpty {
            pastedText = str
        }
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            self.imageData = data
        }
    }
}

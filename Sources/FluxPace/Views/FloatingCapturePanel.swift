import AppKit
import FluxPaceCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
public final class FloatingCapturePanelController {
    private var panel: NSPanel?
    private let appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public func toggle() {
        if let panel, panel.isVisible {
            close()
        } else {
            show()
        }
    }

    public func show() {
        if panel == nil {
            createPanel()
        }
        guard let panel else { return }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let screenFrame = screen.visibleFrame
            let width: CGFloat = 600
            let height: CGFloat = 460
            let x = screenFrame.midX - width / 2
            let y = screenFrame.midY + screenFrame.height * 0.12 - height / 2
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    public func close() {
        panel?.orderOut(nil)
    }

    private func createPanel() {
        let hostingView = NSHostingView(
            rootView: QuickCaptureView(appState: appState) { [weak self] in
                self?.close()
            }
        )

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 460),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = hostingView
        self.panel = panel
    }
}

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct QuickCaptureView: View {
    @Bindable var appState: AppState
    let onDismiss: () -> Void

    @State private var inputText: String = ""
    @State private var imageData: Data?
    @State private var modeHint: CaptureModeHint = .auto
    @State private var parsedResult: CaptureResult?
    @State private var autoSchedule: Bool = true
    @State private var isDropTargeted: Bool = false

    @State private var editableTitle: String = ""
    @State private var editableCategory: TaskCategory = .coding
    @State private var editablePriority: TaskPriority = .normal
    @State private var editableEnergy: EnergyLevel = .deep
    @State private var editableMinutes: Int = 30
    @State private var editableSteps: [String] = []
    @State private var newStepText: String = ""

    @State private var editableNoteCategory: NoteCategory = .memo
    @State private var editableTagsText: String = ""
    @State private var editableAmount: String = ""

    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            topToolbar
            inputBox
            if let imageData, let nsImage = NSImage(data: imageData) {
                attachmentPreview(nsImage)
            }
            if let parsedResult {
                parsedResultEditor(parsedResult)
            } else {
                quickHintBar
            }
            bottomActions
        }
        .padding(18)
        .frame(width: 600)
        .fluxGlassSurface(cornerRadius: 24)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .onAppear {
            autoSchedule = appState.preferences.autoScheduleOnCapture
            isInputFocused = true
        }
        .onDrop(of: [.image, .fileURL, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .onExitCommand {
            onDismiss()
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.circle.fill")
                .foregroundStyle(.tint)
                .font(.title3)
            Text("FluxPace 零摩擦捕获")
                .font(.headline)

            Spacer()

            Picker("", selection: $modeHint) {
                Text("AI 智能判定").tag(CaptureModeHint.auto)
                Text("强制任务").tag(CaptureModeHint.forceTask)
                Text("强制笔记").tag(CaptureModeHint.forceNote)
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            FluxGlassGroup(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        pasteFromClipboard()
                    } label: {
                        Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
                            .font(.caption)
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)

                    Button {
                        pickImageFile()
                    } label: {
                        Label("选图", systemImage: "photo")
                            .font(.caption)
                    }
                    .fluxGlassButton(prominent: false)
                    .controlSize(.small)
                }
            }
        }
    }

    private var inputBox: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $inputText)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($isInputFocused)
                .frame(minHeight: 74, maxHeight: 110)
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if inputText.isEmpty {
                Text("输入任务、想法、消费记录，或直接拖入/粘贴截图…（例：今天把登录 bug 修掉大概 45m / 咖啡花了 ¥32）")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
            }
        }
    }

    private func attachmentPreview(_ image: NSImage) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("已附带截图 / 图片")
                    .font(.caption.weight(.medium))
                Text("AI 多模态 & 本地 Vision OCR 将共同识别内容")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                self.imageData = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var quickHintBar: some View {
        HStack {
            Label(
                appState.preferences.aiProvider == .offlineOnly
                    ? "当前为纯离线本地规则解析（可在设置中配置 Gemini / OpenAI / Ollama）"
                    : "AI 引擎：\(appState.preferences.aiProvider.displayName) · \(appState.preferences.aiModel)",
                systemImage: "sparkles"
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()

            Text("⌘↩ 解析或快速入库 · Esc 关闭")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func parsedResultEditor(_ result: CaptureResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    result.kind == .task ? "识别为：行动任务" : "识别为：MemoDrop 笔记",
                    systemImage: result.kind == .task ? "checkmark.circle.fill" : "note.text"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(result.kind == .task ? Color.accentColor : Color.teal)

                Text(result.reasoning)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Button("重析") {
                    Task { await runAnalysis() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            TextField("标题", text: $editableTitle)
                .textFieldStyle(.roundedBorder)

            if result.kind == .task {
                HStack(spacing: 10) {
                    Picker("分类", selection: $editableCategory) {
                        ForEach(TaskCategory.allCases) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }
                    .frame(width: 120)

                    Picker("优先级", selection: $editablePriority) {
                        ForEach(TaskPriority.allCases) { prio in
                            Text(prio.displayName).tag(prio)
                        }
                    }
                    .frame(width: 120)

                    Stepper(value: $editableMinutes, in: 10...240, step: 5) {
                        Text("预估 \(editableMinutes)m")
                            .font(.caption.monospacedDigit())
                    }

                    let calibrated = AdaptiveEstimator.calibratedDuration(
                        rawMinutes: editableMinutes,
                        category: editableCategory,
                        bucket: nil,
                        snapshot: appState.calibration
                    )
                    if calibrated != editableMinutes {
                        Text("校准 \(calibrated)m")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("防拖延微步骤（降低启动阻力）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(Array(editableSteps.enumerated()), id: \.offset) { idx, step in
                        HStack(spacing: 6) {
                            Image(systemName: "circle")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(step)
                                .font(.caption)
                            Spacer()
                            Button {
                                editableSteps.remove(at: idx)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        TextField("补充一个小步骤...", text: $newStepText)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .onSubmit {
                                let trimmed = newStepText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                editableSteps.append(trimmed)
                                newStepText = ""
                            }
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                HStack(spacing: 10) {
                    Picker("归档分类", selection: $editableNoteCategory) {
                        ForEach(NoteCategory.allCases) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }
                    .frame(width: 140)

                    TextField("标签（逗号分隔）", text: $editableTagsText)
                        .textFieldStyle(.roundedBorder)

                    if editableNoteCategory == .expense || !editableAmount.isEmpty {
                        TextField("金额", text: $editableAmount)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                    }
                }
                Text("将自动写入 Markdown 文件夹：\(appState.preferences.notesDirectoryPath)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var bottomActions: some View {
        HStack {
            if parsedResult?.kind == .task || parsedResult == nil {
                Toggle("保存后自动排入今日空闲时段", isOn: $autoSchedule)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            Spacer()

            FluxGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button("取消") {
                        onDismiss()
                    }
                    .fluxGlassButton(prominent: false)
                    .keyboardShortcut(.cancelAction)

                    if parsedResult == nil {
                        Button {
                            Task { await runAnalysis() }
                        } label: {
                            if appState.isAnalyzingCapture {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.horizontal, 6)
                            } else {
                                Text("AI 拆解预览")
                            }
                        }
                        .fluxGlassButton(prominent: true)
                        .disabled((inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageData == nil) || appState.isAnalyzingCapture)
                        .keyboardShortcut(.return, modifiers: [.command])
                    } else {
                        Button(parsedResult?.kind == .task ? "确认排期入库" : "归档到 Markdown") {
                            commitParsedResult()
                        }
                        .fluxGlassButton(prominent: true)
                        .keyboardShortcut(.return, modifiers: [.command])
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func runAnalysis() async {
        let result = await appState.analyzeCapture(text: inputText, imageData: imageData, modeHint: modeHint)
        parsedResult = result
        editableTitle = result.title
        editableCategory = result.category
        editablePriority = result.priority
        editableEnergy = result.energyLevel
        editableMinutes = result.estimatedMinutes
        editableSteps = result.microSteps
        editableNoteCategory = result.noteCategory
        editableTagsText = result.tags.joined(separator: ", ")
        editableAmount = result.amount ?? ""
    }

    private func commitParsedResult() {
        guard var result = parsedResult else { return }
        result.title = editableTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? result.title : editableTitle
        result.category = editableCategory
        result.priority = editablePriority
        result.energyLevel = editableEnergy
        result.estimatedMinutes = editableMinutes
        result.microSteps = editableSteps
        result.noteCategory = editableNoteCategory
        result.tags = editableTagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        result.amount = editableAmount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editableAmount
        if result.notes.isEmpty {
            result.notes = inputText
        }

        if result.kind == .task {
            appState.commitTask(from: result, imageData: imageData, autoSchedule: autoSchedule)
        } else {
            appState.commitNote(from: result, imageData: imageData)
        }
        resetForm()
        onDismiss()
    }

    private func resetForm() {
        inputText = ""
        imageData = nil
        parsedResult = nil
        editableSteps = []
    }

    private func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            self.imageData = png
        }
        if let str = pb.string(forType: .string), !str.isEmpty {
            if inputText.isEmpty {
                inputText = str
            } else {
                inputText += "\n" + str
            }
        }
    }

    private func pickImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            self.imageData = data
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    if let data {
                        Task { @MainActor in
                            self.imageData = data
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                    if let urlData = item as? Data,
                       let url = URL(dataRepresentation: urlData, relativeTo: nil),
                       let data = try? Data(contentsOf: url) {
                        Task { @MainActor in
                            self.imageData = data
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { item, _ in
                    if let str = item as? String {
                        Task { @MainActor in
                            self.inputText = str
                        }
                    }
                }
            }
        }
        return handled
    }
}

import AppKit
import FlowBlockCore
import SwiftUI
import WebKit

struct TimetableWebSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var urlInput: String = ""
    @State private var statusText: String = "请先登录教务系统，打开你的「个人课表 / 课程表」页面，然后点击右上角「AI 识别当前课表」。"
    @State private var includeScreenshot: Bool = true
    @State private var webController = TimetableWebController()

    @State private var extractionResult: TimetableAIExtractionResult?
    @State private var draftSlots: [DraftCourseSlot] = []

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            statusBar
            Divider()

            HSplitView {
                TimetableWebViewRepresentable(controller: webController) { currentURL in
                    urlInput = currentURL
                }
                .frame(minWidth: 520, minHeight: 460)

                if let result = extractionResult {
                    previewSidebar(result)
                        .frame(minWidth: 340, idealWidth: 390, maxWidth: 450)
                }
            }
        }
        .frame(width: extractionResult == nil ? 980 : 1180, height: 700)
        .onAppear {
            let saved = appState.preferences.academicPortalURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let initial = saved.isEmpty ? AppFlavor.defaultAcademicPortalURL : saved
            if !initial.isEmpty {
                urlInput = initial
                webController.load(urlString: initial)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { webController.goBack() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button { webController.goForward() } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button { webController.reload() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.bordered)
                .controlSize(.small)

            TextField("输入学校教务系统网址（如 https://student.example.edu/）", text: $urlInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { navigateToInput() }

            Button("前往") { navigateToInput() }
                .buttonStyle(.bordered)
                .controlSize(.small)

            if AppFlavor.edition == .campus {
                Button("校内默认") {
                    urlInput = AppFlavor.defaultAcademicPortalURL
                    navigateToInput()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Toggle("附带截图", isOn: $includeScreenshot)
                .toggleStyle(.checkbox)
                .font(.caption)

            Button {
                Task { await extractTimetable() }
            } label: {
                if appState.isSyncingTimetable {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("AI 识别中...")
                    }
                } else {
                    Label("AI 识别当前课表", systemImage: "sparkles")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(appState.isSyncingTimetable)

            Button("关闭") { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(10)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "tablecells")
                .foregroundStyle(.secondary)
            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer()
            Text("当前模型：\(appState.preferences.aiProvider.displayName) · \(appState.preferences.aiModel)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.03))
    }

    private func previewSidebar(_ result: TimetableAIExtractionResult) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(
                        result.usedAI ? "AI 课表识别完成" : "本地规则回退识别",
                        systemImage: result.usedAI ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(result.usedAI ? .green : .orange)
                    Spacer()
                    if !result.usedAI {
                        Button("去配置 AI Key") {
                            NSApp.activate(ignoringOtherApps: true)
                            openWindow(id: "settings")
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                Text(result.summaryNote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.regularMaterial)

            Divider()

            if draftSlots.isEmpty {
                ContentUnavailableView(
                    "未识别到课程表",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("请点击进入教务系统的「个人课表」页面，待表格显示完整后再点击「AI 识别当前课表」。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach($draftSlots) { $draft in
                        HStack(alignment: .top, spacing: 8) {
                            Toggle("", isOn: $draft.isSelected)
                                .labelsHidden()
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.slot.name)
                                    .font(.caption.weight(.semibold))
                                HStack(spacing: 6) {
                                    Text(CourseSlot.weekdayShortName(draft.slot.weekday))
                                        .font(.caption2.weight(.medium))
                                    Text(draft.slot.timeRangeString)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    if !draft.slot.location.isEmpty {
                                        Text(draft.slot.location)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Toggle("自习课/晚自习（可用于写作业）", isOn: $draft.slot.isStudyPeriod)
                                    .toggleStyle(.checkbox)
                                    .font(.caption2)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                let selectedCount = draftSlots.filter(\.isSelected).count
                Text("已选 \(selectedCount)/\(draftSlots.count) 节")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("导入课表并重排作业") {
                    let chosen = draftSlots.filter(\.isSelected).map(\.slot)
                    appState.replaceTimetable(chosen)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftSlots.filter(\.isSelected).isEmpty)
            }
            .padding(12)
        }
    }

    private func navigateToInput() {
        var trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        urlInput = trimmed

        var prefs = appState.preferences
        prefs.academicPortalURL = trimmed
        appState.updatePreferences(prefs)

        webController.load(urlString: trimmed)
    }

    private func extractTimetable() async {
        let tableText = await webController.extractStructuredTableAndText()
        let screenshotPNG = includeScreenshot ? await webController.captureViewportPNG() : nil

        statusText = "正在调用 \(appState.preferences.aiProvider.displayName) 解析教务课表..."
        let result = await appState.extractTimetableWithAI(
            pageText: tableText,
            pageURL: urlInput,
            screenshotPNG: screenshotPNG
        )
        extractionResult = result
        draftSlots = result.slots.map { DraftCourseSlot(slot: $0, isSelected: true) }
        statusText = result.summaryNote
    }
}

struct DraftCourseSlot: Identifiable {
    var id: UUID { slot.id }
    var slot: CourseSlot
    var isSelected: Bool
}

@MainActor
private final class TimetableWebController: NSObject, WKNavigationDelegate {
    weak var webView: WKWebView?
    var onURLChange: ((String) -> Void)?

    func load(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        webView?.load(URLRequest(url: url))
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url?.absoluteString {
            onURLChange?(url)
        }
    }

    func extractStructuredTableAndText() async -> String {
        let script = """
        (() => {
          const collectFromDoc = (doc) => {
            const chunks = [];
            if (!doc) return '';
            const tables = doc.querySelectorAll('table');
            tables.forEach((tbl, idx) => {
              const rows = [];
              tbl.querySelectorAll('tr').forEach(tr => {
                const cells = [];
                tr.querySelectorAll('th, td').forEach(cell => {
                  const t = (cell.innerText || '').replace(/\\s+/g, ' ').trim();
                  if (t) cells.push(t);
                });
                if (cells.length > 0) rows.push(cells.join(' | '));
              });
              if (rows.length > 0) {
                chunks.push('--- Table ' + (idx + 1) + ' ---\\n' + rows.join('\\n'));
              }
            });
            if (chunks.length === 0 && doc.body && doc.body.innerText) {
              chunks.push(doc.body.innerText);
            }
            return chunks.join('\\n\\n');
          };

          const allParts = [];
          if (document.title) allParts.push('Page Title: ' + document.title);
          const mainText = collectFromDoc(document);
          if (mainText) allParts.push(mainText);

          document.querySelectorAll('iframe').forEach(frame => {
            try {
              const fText = collectFromDoc(frame.contentDocument);
              if (fText) allParts.push('--- IFrame Content ---\\n' + fText);
            } catch (e) {}
          });

          return allParts.join('\\n\\n');
        })();
        """
        guard let webView else { return "" }
        return (try? await webView.evaluateJavaScript(script) as? String) ?? ""
    }

    func captureViewportPNG() async -> Data? {
        guard let webView else { return nil }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: min(1440, max(800, Int(webView.bounds.width))))
        return await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: config) { image, _ in
                guard let image,
                      let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: png)
            }
        }
    }
}

private struct TimetableWebViewRepresentable: NSViewRepresentable {
    let controller: TimetableWebController
    let onURLChange: (String) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = controller
        controller.webView = webView
        controller.onURLChange = onURLChange
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

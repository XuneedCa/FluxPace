import AppKit
import FlowBlockCore
import SwiftUI
import WebKit

struct ManageBacWebSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var urlInput: String = ""
    @State private var statusText: String = "请登录学校 ManageBac（支持 SSO），进入「Tasks & Deadlines」或「Calendar」页面后点击右上角「AI 理解并抓取当前页」。"
    @State private var isExtracting: Bool = false
    @State private var includeScreenshot: Bool = true
    @State private var webViewController = ManageBacWebController()

    @State private var extractionResult: ManageBacAIExtractionResult?
    @State private var draftItems: [DraftManageBacItem] = []

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            statusBar
            Divider()

            HSplitView {
                ManageBacWebViewRepresentable(controller: webViewController) { currentURL in
                    urlInput = currentURL
                }
                .frame(minWidth: 520, minHeight: 460)

                if let result = extractionResult {
                    previewSidebar(result)
                        .frame(minWidth: 320, idealWidth: 370, maxWidth: 430)
                }
            }
        }
        .frame(width: extractionResult == nil ? 980 : 1160, height: 700)
        .onAppear {
            let saved = appState.preferences.manageBacSchoolURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let initial = saved.isEmpty ? "https://www.managebac.com/login" : saved
            urlInput = initial
            webViewController.load(urlString: initial)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                webViewController.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                webViewController.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                webViewController.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            TextField("输入学校 ManageBac 网址，如 https://yourschool.managebac.cn", text: $urlInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { navigateToInput() }

            Button("前往") { navigateToInput() }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Menu("快捷跳转") {
                if let hostBase = currentManageBacBaseURL() {
                    Button("Tasks & Deadlines 页") {
                        urlInput = "\(hostBase)/student/tasks_and_deadlines"
                        navigateToInput()
                    }
                    Button("Calendar 日历页") {
                        urlInput = "\(hostBase)/student/calendar"
                        navigateToInput()
                    }
                    Divider()
                }
                Button("ManageBac 国际版 (managebac.com)") {
                    urlInput = "https://www.managebac.com/login"
                    navigateToInput()
                }
                Button("ManageBac 中国区 (managebac.cn)") {
                    urlInput = "https://www.managebac.cn/login"
                    navigateToInput()
                }
            }
            .controlSize(.small)

            Toggle("附带截图", isOn: $includeScreenshot)
                .toggleStyle(.checkbox)
                .font(.caption)
                .help("同时截取当前页面图像发给多模态 AI（适合日历网格或复杂排版）")

            Button {
                Task { await extractFromCurrentPage() }
            } label: {
                if isExtracting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("AI 解析中...")
                    }
                } else {
                    Label("AI 理解并抓取当前页", systemImage: "sparkles")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isExtracting)

            Button("关闭") { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(10)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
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

    private func previewSidebar(_ result: ManageBacAIExtractionResult) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(
                        result.usedAI ? "AI 网页理解完成" : "本地规则回退解析",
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

            if draftItems.isEmpty {
                ContentUnavailableView(
                    "未识别到未来 DDL",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("请切换到包含作业列表或日历的 ManageBac 页面，再点击「AI 理解并抓取当前页」。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach($draftItems) { $draft in
                        HStack(alignment: .top, spacing: 8) {
                            Toggle("", isOn: $draft.isSelected)
                                .labelsHidden()
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.item.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)

                                HStack(spacing: 6) {
                                    Text(draft.item.subject)
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.07), in: Capsule())

                                    Text(FlowFormatters.shortDateTime.string(from: draft.item.dueDate))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                Picker("", selection: $draft.item.workType) {
                                    ForEach(AcademicWorkType.allCases) { type in
                                        Text(type.displayName).tag(type)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.mini)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack {
                let selectedCount = draftItems.filter(\.isSelected).count
                Text("已选 \(selectedCount)/\(draftItems.count) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("导入选中项并跨天排期") {
                    let chosen = draftItems.filter(\.isSelected).map(\.item)
                    appState.mergeManageBacItems(chosen, autoPlan: true, sourceLabel: "ManageBac AI 网页理解")
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftItems.filter(\.isSelected).isEmpty)
            }
            .padding(12)
        }
    }

    private func currentManageBacBaseURL() -> String? {
        guard let url = URL(string: urlInput),
              let scheme = url.scheme,
              let host = url.host,
              host.contains("managebac") else { return nil }
        return "\(scheme)://\(host)"
    }

    private func navigateToInput() {
        var trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        urlInput = trimmed

        if let host = URL(string: trimmed)?.host, host.contains("managebac") {
            var prefs = appState.preferences
            prefs.manageBacSchoolURL = trimmed
            appState.updatePreferences(prefs)
        }

        webViewController.load(urlString: trimmed)
    }

    private func extractFromCurrentPage() async {
        isExtracting = true
        defer { isExtracting = false }

        // 1. Check for .ics / webcal:// subscription URL first (best long-term auto sync).
        if let foundICS = await webViewController.discoverICSSubscriptionURL(), !foundICS.isEmpty {
            var prefs = appState.preferences
            prefs.manageBacICSURL = foundICS
            if let host = URL(string: urlInput)?.host, host.contains("managebac") {
                prefs.manageBacSchoolURL = urlInput
            }
            appState.updatePreferences(prefs)
            statusText = "发现 iCal 订阅链接，正在自动同步日历事件..."
            await appState.syncManageBacFromICS(silent: true)
            if appState.manageBacSyncError == nil && !appState.manageBacItems.isEmpty {
                dismiss()
                return
            }
        }

        // 2. Capture full rendered webpage text + optional viewport screenshot for AI understanding.
        let pageText = await webViewController.extractFullPageText()
        let screenshotPNG = includeScreenshot ? await webViewController.captureViewportPNG() : nil

        statusText = "正在调用 \(appState.preferences.aiProvider.displayName) 理解当前网页内容..."
        let result = await appState.extractManageBacDDLsWithAI(
            pageText: pageText,
            pageURL: urlInput,
            screenshotPNG: screenshotPNG
        )
        extractionResult = result
        draftItems = result.items.map { DraftManageBacItem(item: $0, isSelected: $0.workType != .generalEvent) }
        statusText = result.summaryNote
    }
}

struct DraftManageBacItem: Identifiable {
    var id: UUID { item.id }
    var item: ManageBacItem
    var isSelected: Bool
}

@MainActor
private final class ManageBacWebController: NSObject, WKNavigationDelegate {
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

    func discoverICSSubscriptionURL() async -> String? {
        let script = """
        (() => {
          const candidates = [];
          document.querySelectorAll('a[href], input[value], [data-clipboard-text]').forEach(el => {
            const vals = [el.getAttribute('href'), el.getAttribute('value'), el.getAttribute('data-clipboard-text')];
            vals.forEach(v => {
              if (!v) return;
              if (v.includes('.ics') || v.startsWith('webcal://') || v.startsWith('webcals://')) {
                candidates.push(v);
              }
            });
          });
          if (candidates.length === 0) {
            const html = document.documentElement ? document.documentElement.innerHTML : '';
            const match = html.match(/(?:https?:|webcal:|webcals:)\\/\\/[^"'\\s<>]+\\.ics[^"'\\s<>]*/i);
            if (match) candidates.push(match[0]);
          }
          return candidates[0] || '';
        })();
        """
        guard let webView else { return nil }
        guard let result = try? await webView.evaluateJavaScript(script) as? String else { return nil }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func extractFullPageText() async -> String {
        let script = """
        (() => {
          const parts = [];
          if (document.title) parts.push('Page Title: ' + document.title);
          if (document.body && document.body.innerText) {
            parts.push(document.body.innerText);
          }
          document.querySelectorAll('iframe').forEach(frame => {
            try {
              const doc = frame.contentDocument;
              if (doc && doc.body && doc.body.innerText) {
                parts.push(doc.body.innerText);
              }
            } catch (e) {}
          });
          const links = [];
          document.querySelectorAll('a[href*="/tasks/"], a[href*="/assignments/"], a[href*="/events/"]').forEach(a => {
            const txt = (a.innerText || '').replace(/\\s+/g, ' ').trim();
            if (txt) links.push(txt + ' -> ' + a.href);
          });
          if (links.length > 0) {
            parts.push('--- Relevant Task Links ---\\n' + links.slice(0, 60).join('\\n'));
          }
          return parts.join('\\n\\n');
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

private struct ManageBacWebViewRepresentable: NSViewRepresentable {
    let controller: ManageBacWebController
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

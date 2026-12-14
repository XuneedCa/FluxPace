import AppKit
import FluxPaceCore
import SwiftUI

struct UpdateSheet: View {
    @Bindable var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let update = appState.availableUpdate {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("发现新版本 \(update.tagName)")
                            .font(.headline)
                        Text("当前版本 \(appState.currentAppVersionString) → 新版本 \(update.version.normalizedString) · \(formattedSize(update.assetSize))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                if !update.releaseNotes.isEmpty {
                    ScrollView {
                        Text(update.releaseNotes)
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(height: 170)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if appState.isDownloadingUpdate {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: appState.updateDownloadProgress, total: 1.0)
                        HStack {
                            Text("正在下载更新包（\(update.assetName)）...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((appState.updateDownloadProgress * 100).rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let err = appState.updateErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 8) {
                    Button("在 GitHub 打开") {
                        NSWorkspace.shared.open(update.htmlURL)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    if appState.isDownloadingUpdate {
                        Button("取消下载") {
                            appState.cancelUpdateDownload()
                        }
                        .fluxGlassButton(prominent: false)
                    } else {
                        Button("跳过此版本") {
                            appState.skipAvailableUpdate()
                        }
                        .fluxGlassButton(prominent: false)

                        Button("稍后提醒") {
                            appState.remindUpdateLater()
                        }
                        .fluxGlassButton(prominent: false)

                        Button("立即更新") {
                            appState.startInstallingAvailableUpdate()
                        }
                        .fluxGlassButton(prominent: true)
                    }
                }
            } else {
                Text("当前没有可安装的更新。")
                    .font(.subheadline)
                HStack {
                    Spacer()
                    Button("关闭") {
                        appState.remindUpdateLater()
                    }
                    .fluxGlassButton(prominent: true)
                }
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private func formattedSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "大小未知" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }
}

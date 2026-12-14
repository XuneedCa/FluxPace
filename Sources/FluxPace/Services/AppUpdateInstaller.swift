import AppKit
import FluxPaceCore
import Foundation

public enum AppUpdateInstallOutcome: Sendable {
    case readyToRelaunch
    case openedManualInstaller(String)
}

public enum AppUpdateInstallError: LocalizedError, Sendable {
    case downloadFailed(Int)
    case downloadInterrupted(String)
    case extractionFailed
    case missingAppBundleInArchive
    case bundleIdentifierMismatch(expected: String, actual: String)
    case launchInstallerFailed(String)

    public var errorDescription: String? {
        switch self {
        case .downloadFailed(let code):
            return "下载更新包失败（HTTP \(code)）。"
        case .downloadInterrupted(let detail):
            return "下载中断：\(detail)"
        case .extractionFailed:
            return "解压更新压缩包失败。"
        case .missingAppBundleInArchive:
            return "更新压缩包里没有找到 .app 应用。"
        case .bundleIdentifierMismatch(let expected, let actual):
            return "更新包版本标识不匹配（期望 \(expected)，实际 \(actual)），已取消替换。"
        case .launchInstallerFailed(let detail):
            return "启动安装替换脚本失败：\(detail)"
        }
    }
}

private final class DownloadDelegateBridge: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let expectedSize: Int64
    private let onProgress: @MainActor (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private let lock = NSLock()
    private var finished = false

    init(
        destinationURL: URL,
        expectedSize: Int64,
        onProgress: @escaping @MainActor (Double) -> Void
    ) {
        self.destinationURL = destinationURL
        self.expectedSize = expectedSize
        self.onProgress = onProgress
    }

    func setContinuation(_ continuation: CheckedContinuation<URL, Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    private func resumeOnce(with result: Result<URL, Error>) {
        lock.lock()
        guard !finished, let cont = continuation else {
            lock.unlock()
            return
        }
        finished = true
        continuation = nil
        lock.unlock()
        cont.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = max(expectedSize, totalBytesExpectedToWrite)
        guard total > 0 else { return }
        let fraction = min(0.98, max(0, Double(totalBytesWritten) / Double(total)))
        Task { @MainActor in
            self.onProgress(fraction)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            resumeOnce(with: .failure(AppUpdateInstallError.downloadFailed(http.statusCode)))
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            resumeOnce(with: .success(destinationURL))
        } catch {
            resumeOnce(with: .failure(AppUpdateInstallError.downloadInterrupted(error.localizedDescription)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resumeOnce(with: .failure(error))
        }
    }
}

public enum AppUpdateInstaller {
    private static func downloadFile(
        from remoteURL: URL,
        to destinationURL: URL,
        expectedSize: Int64,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> URL {
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 300
        request.setValue("FluxPace-Updater", forHTTPHeaderField: "User-Agent")

        let bridge = DownloadDelegateBridge(
            destinationURL: destinationURL,
            expectedSize: expectedSize,
            onProgress: onProgress
        )
        let session = URLSession(configuration: .default, delegate: bridge, delegateQueue: nil)
        let downloadTask = session.downloadTask(with: request)

        defer { session.finishTasksAndInvalidate() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                bridge.setContinuation(continuation)
                downloadTask.resume()
            }
        } onCancel: {
            downloadTask.cancel()
        }
    }

    public static func downloadAndInstall(
        update: AvailableUpdate,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> AppUpdateInstallOutcome {
        let workDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("fluxpace-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        let destinationURL = workDir.appendingPathComponent(update.assetName)
        do {
            _ = try await downloadFile(
                from: update.downloadURL,
                to: destinationURL,
                expectedSize: update.assetSize,
                onProgress: onProgress
            )
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            throw error
        }

        await onProgress(1.0)

        if update.assetName.lowercased().hasSuffix(".dmg") {
            _ = await MainActor.run {
                NSWorkspace.shared.open(destinationURL)
            }
            return .openedManualInstaller("已下载并打开新版磁盘镜像，请将应用拖入「应用程序」文件夹完成更新")
        }

        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let extractedSuccessfully = try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-xk", destinationURL.path, extractDir.path]
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value

        guard extractedSuccessfully else {
            try? FileManager.default.removeItem(at: workDir)
            throw AppUpdateInstallError.extractionFailed
        }

        guard let newAppURL = findAppBundle(in: extractDir) else {
            try? FileManager.default.removeItem(at: workDir)
            throw AppUpdateInstallError.missingAppBundleInArchive
        }

        let expectedBundleID = Bundle.main.bundleIdentifier ?? (AppFlavor.edition == .campus ? "com.fluxpace.campus" : "com.fluxpace.app")
        let newInfoPlistURL = newAppURL.appendingPathComponent("Contents/Info.plist")
        if let plistData = try? Data(contentsOf: newInfoPlistURL),
           let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
           let actualBundleID = plist["CFBundleIdentifier"] as? String,
           actualBundleID != expectedBundleID {
            try? FileManager.default.removeItem(at: workDir)
            throw AppUpdateInstallError.bundleIdentifierMismatch(expected: expectedBundleID, actual: actualBundleID)
        }

        let currentAppURL = Bundle.main.bundleURL
        let canOverwriteInPlace = currentAppURL.pathExtension == "app"
            && !currentAppURL.path.hasPrefix("/Volumes/")
            && FileManager.default.isWritableFile(atPath: currentAppURL.deletingLastPathComponent().path)
            && FileManager.default.isWritableFile(atPath: currentAppURL.path)

        guard canOverwriteInPlace else {
            await MainActor.run {
                NSWorkspace.shared.activateFileViewerSelecting([newAppURL])
            }
            return .openedManualInstaller("当前运行目录没有覆写权限，已在访达中打开新版本，请拖入「应用程序」覆盖更新")
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptURL = workDir.appendingPathComponent("install.sh")
        let backupURL = workDir.appendingPathComponent("old-backup.app")
        let scriptContent = """
        #!/usr/bin/env bash
        set -euo pipefail
        PID="\(pid)"
        TARGET_APP='\(shellSingleQuoted(currentAppURL.path))'
        NEW_APP='\(shellSingleQuoted(newAppURL.path))'
        BACKUP_APP='\(shellSingleQuoted(backupURL.path))'
        WORK_DIR='\(shellSingleQuoted(workDir.path))'

        for _ in $(seq 1 60); do
          if ! kill -0 "$PID" 2>/dev/null; then
            break
          fi
          sleep 0.25
        done

        if [ -e "$TARGET_APP" ]; then
          mv "$TARGET_APP" "$BACKUP_APP"
        fi

        if ! /usr/bin/ditto --norsrc "$NEW_APP" "$TARGET_APP"; then
          if [ -e "$BACKUP_APP" ] && [ ! -e "$TARGET_APP" ]; then
            mv "$BACKUP_APP" "$TARGET_APP"
          fi
          exit 1
        fi

        /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
        rm -rf "$BACKUP_APP" "$WORK_DIR"
        /usr/bin/open -n "$TARGET_APP"
        """
        try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let launchProcess = Process()
        launchProcess.executableURL = URL(fileURLWithPath: "/bin/bash")
        launchProcess.arguments = [scriptURL.path]
        launchProcess.standardInput = FileHandle.nullDevice
        launchProcess.standardOutput = FileHandle.nullDevice
        launchProcess.standardError = FileHandle.nullDevice
        do {
            try launchProcess.run()
        } catch {
            throw AppUpdateInstallError.launchInstallerFailed(error.localizedDescription)
        }

        return .readyToRelaunch
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        if let direct = items.first(where: { $0.pathExtension == "app" }) {
            return direct
        }
        for sub in items {
            if let nested = try? FileManager.default.contentsOfDirectory(
                at: sub,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ).first(where: { $0.pathExtension == "app" }) {
                return nested
            }
        }
        return nil
    }

    private static func shellSingleQuoted(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\"'\"'")
    }
}

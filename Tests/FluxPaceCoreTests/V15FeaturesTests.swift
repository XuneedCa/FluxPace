import Foundation
import Testing
@testable import FluxPaceCore

private final class MockRouterURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: @Sendable (URLRequest) throws -> (Int, Data)] = [:]
    private static let lock = NSLock()

    static func register(host: String, handler: @escaping @Sendable (URLRequest) throws -> (Int, Data)) {
        lock.lock()
        routes[host] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        routes.removeValue(forKey: host)
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let host = request.url?.host ?? ""
        Self.lock.lock()
        let handler = Self.routes[host]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }

        do {
            let (statusCode, data) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func readBodyData(from request: URLRequest) -> Data {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else {
        return Data()
    }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 4096
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let read = stream.read(buffer, maxLength: bufferSize)
        if read > 0 {
            data.append(buffer, count: read)
        } else {
            break
        }
    }
    return data
}

@Suite("V1.5 Capabilities Tests")
struct V15FeaturesTests {

    @Test("SemanticVersion parses edition suffixes and compares release versions accurately")
    func semanticVersionComparison() {
        let v140Public = SemanticVersion(parsing: "1.4.0-public")
        let v140Campus = SemanticVersion(parsing: "1.4.0-campus")
        let v150 = SemanticVersion(parsing: "v1.5.0")
        let v1100 = SemanticVersion(parsing: "v1.10.0")
        let v199 = SemanticVersion(parsing: "1.9.9")

        #expect(v140Public == v140Campus)
        #expect(v140Public?.normalizedString == "1.4.0")
        #expect(v150! > v140Public!)
        #expect(v1100! > v199!)
        #expect(SemanticVersion(parsing: "invalid") == nil)
    }

    @Test("GitHubUpdaterService matches edition assets and respects skipped versions")
    func gitHubUpdaterSelectionAndSkipLogic() {
        let assets = [
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-public-source.tar.gz",
                browserDownloadURL: URL(string: "https://example.com/source.tar.gz")!,
                size: 2_000_000
            ),
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-public-source.zip",
                browserDownloadURL: URL(string: "https://example.com/source.zip")!,
                size: 2_200_000
            ),
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-public-macOS-universal.dmg",
                browserDownloadURL: URL(string: "https://example.com/public.dmg")!,
                size: 12_000_000
            ),
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-public-macOS-universal.zip",
                browserDownloadURL: URL(string: "https://example.com/public.zip")!,
                size: 10_000_000
            ),
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-campus-macOS-universal.dmg",
                browserDownloadURL: URL(string: "https://example.com/campus.dmg")!,
                size: 12_000_000
            ),
            GitHubReleaseAsset(
                name: "FluxPace-v1.5.0-campus-macOS-universal.zip",
                browserDownloadURL: URL(string: "https://example.com/campus.zip")!,
                size: 10_000_000
            )
        ]

        let publicPicked = GitHubUpdaterService.selectBestAsset(from: assets, edition: .publicRelease)
        #expect(publicPicked?.name == "FluxPace-v1.5.0-public-macOS-universal.zip")

        let campusPicked = GitHubUpdaterService.selectBestAsset(from: assets, edition: .campus)
        #expect(campusPicked?.name == "FluxPace-v1.5.0-campus-macOS-universal.zip")

        let sourceOnlyPicked = GitHubUpdaterService.selectBestAsset(
            from: [assets[0], assets[1]],
            edition: .publicRelease
        )
        #expect(sourceOnlyPicked == nil)

        let releaseURL = URL(string: "https://github.com/XuneedCa/FluxPace/releases/tag/v1.5.0")!

        // Auto check skips if user skipped 1.5.0
        let skippedOutcome = GitHubUpdaterService.evaluateRelease(
            tagName: "v1.5.0",
            name: "FluxPace v1.5.0",
            body: "Release notes",
            htmlURL: releaseURL,
            assets: assets,
            currentVersionString: "1.4.0-public",
            edition: .publicRelease,
            skippedVersion: "1.5.0",
            ignoreSkipped: false
        )
        if case .skipped(let update) = skippedOutcome {
            #expect(update.version.normalizedString == "1.5.0")
            #expect(update.assetName == "FluxPace-v1.5.0-public-macOS-universal.zip")
        } else {
            Issue.record("Expected .skipped outcome when ignoreSkipped == false")
        }

        // Manual check ignores skipped flag
        let manualOutcome = GitHubUpdaterService.evaluateRelease(
            tagName: "v1.5.0",
            name: "FluxPace v1.5.0",
            body: "Release notes",
            htmlURL: releaseURL,
            assets: assets,
            currentVersionString: "1.4.0-public",
            edition: .publicRelease,
            skippedVersion: "1.5.0",
            ignoreSkipped: true
        )
        if case .updateAvailable(let update) = manualOutcome {
            #expect(update.tagName == "v1.5.0")
        } else {
            Issue.record("Expected .updateAvailable when ignoreSkipped == true")
        }

        // Current == latest returns upToDate
        let upToDate = GitHubUpdaterService.evaluateRelease(
            tagName: "v1.4.0",
            name: "FluxPace v1.4.0",
            body: "",
            htmlURL: releaseURL,
            assets: assets,
            currentVersionString: "1.4.0-campus",
            edition: .campus,
            skippedVersion: nil,
            ignoreSkipped: false
        )
        if case .upToDate = upToDate {
            #expect(true)
        } else {
            Issue.record("Expected .upToDate when current matches latest")
        }
    }

    @Test("AppPreferences defaults to DeepSeek and decodes new onboarding/updater fields backwards-compatibly")
    func deepSeekDefaultsAndBackwardsCompat() throws {
        let fresh = AppPreferences()
        #expect(fresh.aiProvider == .openAICompatible)
        #expect(fresh.aiBaseURL == "https://api.deepseek.com/v1")
        #expect(fresh.aiModel == "deepseek-chat")
        #expect(fresh.hasCompletedOnboarding == false)
        #expect(fresh.dismissedGettingStartedCard == false)
        #expect(fresh.skippedUpdateVersion == nil)
        #expect(fresh.lastUpdateCheckAt == nil)

        let legacy = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(legacy.aiProvider == .openAICompatible)
        #expect(legacy.aiModel == "deepseek-chat")
        #expect(legacy.hasCompletedOnboarding == false)
        #expect(legacy.dismissedGettingStartedCard == false)
        #expect(legacy.skippedUpdateVersion == nil)
    }

    @Test("AIService sends text-only payload to DeepSeek and retries text-only on image HTTP 400 for text-only endpoints")
    func aiServiceTextOnlyImageFallback() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockRouterURLProtocol.self]
        let session = URLSession(configuration: config)
        let aiService = AIService(session: session)

        let dummyImageData = Data([0x89, 0x50, 0x4E, 0x47])
        let okJSON = """
        {"choices":[{"message":{"content":"{\\"kind\\":\\"task\\",\\"title\\":\\"整理物理笔记\\",\\"notes\\":\\"\\",\\"category\\":\\"learning\\",\\"priority\\":1,\\"energyLevel\\":\\"medium\\",\\"estimatedMinutes\\":30,\\"microSteps\\":[\\"打开笔记本\\"],\\"deadlineISO\\":null,\\"noteCategory\\":\\"memo\\",\\"tags\\":[],\\"amount\\":null,\\"summary\\":\\"\\",\\"reasoning\\":\\"OCR 识别\\"}"}}]}
        """

        // 1. DeepSeek endpoint avoids image_url upfront
        let dsHost = "api.deepseek.com"
        nonisolated(unsafe) var dsSawImageURL = false
        MockRouterURLProtocol.register(host: dsHost) { req in
            let bodyText = String(data: readBodyData(from: req), encoding: .utf8) ?? ""
            if bodyText.contains("image_url") {
                dsSawImageURL = true
            }
            return (200, Data(okJSON.utf8))
        }
        defer { MockRouterURLProtocol.unregister(host: dsHost) }

        let dsPrefs = AppPreferences(
            aiProvider: .openAICompatible,
            aiBaseURL: "https://api.deepseek.com/v1",
            aiModel: "deepseek-chat"
        )
        let dsResult = await aiService.analyzeCapture(
            text: "整理物理笔记",
            imageData: dummyImageData,
            calibration: .empty,
            preferences: dsPrefs,
            apiKey: "sk-test"
        )
        #expect(dsResult.usedAI == true)
        #expect(dsResult.title == "整理物理笔记")
        #expect(dsSawImageURL == false)

        // 2. Generic endpoint rejects image_url with 400, then succeeds on automatic text-only retry
        let retryHost = "mock-text-only.local"
        nonisolated(unsafe) var attemptCount = 0
        MockRouterURLProtocol.register(host: retryHost) { req in
            attemptCount += 1
            let bodyText = String(data: readBodyData(from: req), encoding: .utf8) ?? ""
            if bodyText.contains("image_url") {
                return (400, Data("{\"error\":\"model does not support image inputs\"}".utf8))
            }
            return (200, Data(okJSON.utf8))
        }
        defer { MockRouterURLProtocol.unregister(host: retryHost) }

        let retryPrefs = AppPreferences(
            aiProvider: .openAICompatible,
            aiBaseURL: "https://mock-text-only.local/v1",
            aiModel: "text-only-model"
        )
        let retryResult = await aiService.analyzeCapture(
            text: "整理物理笔记",
            imageData: dummyImageData,
            calibration: .empty,
            preferences: retryPrefs,
            apiKey: "sk-test"
        )
        #expect(attemptCount == 2)
        #expect(retryResult.usedAI == true)
        #expect(retryResult.title == "整理物理笔记")
    }
}

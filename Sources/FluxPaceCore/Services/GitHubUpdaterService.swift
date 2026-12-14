import Foundation

public struct SemanticVersion: Comparable, Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
    }

    /// Parses version strings such as "1.4.0", "v1.5.0", "1.4.0-public", "v1.4.0-campus+123".
    public init?(parsing raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let dash = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dash])
        }
        if let plus = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plus])
        }
        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        let major = parts[0]
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        self.init(major: major, minor: minor, patch: patch)
    }

    public var normalizedString: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubReleaseAsset: Codable, Hashable, Sendable {
    public let name: String
    public let browserDownloadURL: URL
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    public init(name: String, browserDownloadURL: URL, size: Int64 = 0) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }
}

public struct AvailableUpdate: Hashable, Sendable {
    public let version: SemanticVersion
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let htmlURL: URL
    public let downloadURL: URL
    public let assetName: String
    public let assetSize: Int64

    public init(
        version: SemanticVersion,
        tagName: String,
        title: String,
        releaseNotes: String,
        htmlURL: URL,
        downloadURL: URL,
        assetName: String,
        assetSize: Int64
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.downloadURL = downloadURL
        self.assetName = assetName
        self.assetSize = assetSize
    }
}

public enum UpdateCheckOutcome: Hashable, Sendable {
    case upToDate(currentVersion: String)
    case updateAvailable(AvailableUpdate)
    case skipped(AvailableUpdate)
}

public enum GitHubUpdaterError: LocalizedError, Sendable {
    case invalidEndpoint
    case httpError(Int)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "GitHub 更新接口地址无效。"
        case .httpError(let code):
            if code == 403 || code == 429 {
                return "GitHub 接口请求频率受限（\(code)），可点击链接前往 Releases 页面查看。"
            }
            return "检查更新请求失败（HTTP \(code)）。"
        case .invalidResponse:
            return "GitHub Release 返回格式解析失败。"
        }
    }
}

private struct GitHubLatestReleaseDTO: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }
}

public struct GitHubUpdaterService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func selectBestAsset(
        from assets: [GitHubReleaseAsset],
        edition: AppEdition
    ) -> GitHubReleaseAsset? {
        let lowerName: (GitHubReleaseAsset) -> String = { $0.name.lowercased() }
        let appAssets = assets.filter { asset in
            let name = lowerName(asset)
            if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") || name.contains("source") {
                return false
            }
            return name.hasSuffix(".zip") || name.hasSuffix(".dmg")
        }
        guard !appAssets.isEmpty else { return nil }

        let editionMatches: [GitHubReleaseAsset] = appAssets.filter { asset in
            let name = lowerName(asset)
            switch edition {
            case .campus:
                return name.contains("-campus-") || name.contains("campus")
            case .publicRelease:
                if name.contains("-public-") { return true }
                return !name.contains("campus")
            }
        }
        let pool = editionMatches.isEmpty ? appAssets : editionMatches

        if let universalZip = pool.first(where: { lowerName($0).hasSuffix("-universal.zip") }) {
            return universalZip
        }
        if let anyZip = pool.first(where: { lowerName($0).hasSuffix(".zip") }) {
            return anyZip
        }
        if let universalDMG = pool.first(where: { lowerName($0).hasSuffix("-universal.dmg") }) {
            return universalDMG
        }
        if let anyDMG = pool.first(where: { lowerName($0).hasSuffix(".dmg") }) {
            return anyDMG
        }
        return nil
    }

    public static func evaluateRelease(
        tagName: String,
        name: String,
        body: String,
        htmlURL: URL,
        assets: [GitHubReleaseAsset],
        currentVersionString: String,
        edition: AppEdition,
        skippedVersion: String?,
        ignoreSkipped: Bool
    ) -> UpdateCheckOutcome {
        guard let currentVer = SemanticVersion(parsing: currentVersionString),
              let remoteVer = SemanticVersion(parsing: tagName),
              remoteVer > currentVer,
              let bestAsset = selectBestAsset(from: assets, edition: edition) else {
            return .upToDate(currentVersion: currentVersionString)
        }

        let update = AvailableUpdate(
            version: remoteVer,
            tagName: tagName,
            title: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tagName : name,
            releaseNotes: body.trimmingCharacters(in: .whitespacesAndNewlines),
            htmlURL: htmlURL,
            downloadURL: bestAsset.browserDownloadURL,
            assetName: bestAsset.name,
            assetSize: bestAsset.size
        )

        if !ignoreSkipped,
           let skippedRaw = skippedVersion,
           let skippedVer = SemanticVersion(parsing: skippedRaw),
           skippedVer == remoteVer {
            return .skipped(update)
        }

        return .updateAvailable(update)
    }

    public func checkLatestRelease(
        currentVersionString: String,
        edition: AppEdition,
        skippedVersion: String?,
        ignoreSkipped: Bool,
        owner: String = "XuneedCa",
        repo: String = "FluxPace"
    ) async throws -> UpdateCheckOutcome {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            throw GitHubUpdaterError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("FluxPace/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GitHubUpdaterError.httpError(http.statusCode)
        }

        let dto: GitHubLatestReleaseDTO
        do {
            dto = try JSONDecoder().decode(GitHubLatestReleaseDTO.self, from: data)
        } catch {
            throw GitHubUpdaterError.invalidResponse
        }

        if dto.draft == true || dto.prerelease == true {
            return .upToDate(currentVersion: currentVersionString)
        }

        return Self.evaluateRelease(
            tagName: dto.tagName,
            name: dto.name ?? dto.tagName,
            body: dto.body ?? "",
            htmlURL: dto.htmlURL,
            assets: dto.assets,
            currentVersionString: currentVersionString,
            edition: edition,
            skippedVersion: skippedVersion,
            ignoreSkipped: ignoreSkipped
        )
    }
}

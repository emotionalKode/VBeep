import Foundation

public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let components: [Int]

    public var description: String {
        components.map(String.init).joined(separator: ".")
    }

    public init?(_ rawValue: String) {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        if let suffixStart = value.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            value = String(value[..<suffixStart])
        }

        let pieces = value.split(
            separator: ".",
            omittingEmptySubsequences: false
        )
        guard !pieces.isEmpty else {
            return nil
        }

        var components: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty,
                  piece.allSatisfy(\.isNumber),
                  let component = Int(piece),
                  component >= 0 else {
                return nil
            }
            components.append(component)
        }
        self.components = components
    }

    public static func == (left: AppVersion, right: AppVersion) -> Bool {
        compare(left, right) == 0
    }

    public static func < (left: AppVersion, right: AppVersion) -> Bool {
        compare(left, right) < 0
    }

    public func isNewer(than other: AppVersion) -> Bool {
        self > other
    }

    private static func compare(_ left: AppVersion, _ right: AppVersion) -> Int {
        let count = max(left.components.count, right.components.count)
        for index in 0..<count {
            let leftValue = index < left.components.count
                ? left.components[index]
                : 0
            let rightValue = index < right.components.count
                ? right.components[index]
                : 0
            if leftValue != rightValue {
                return leftValue < rightValue ? -1 : 1
            }
        }
        return 0
    }
}

public struct GitHubReleaseAsset: Decodable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: URL
    public let digest: String?

    public init(
        name: String,
        browserDownloadURL: URL,
        digest: String? = nil
    ) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.digest = digest
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case digest
    }
}

public struct GitHubReleaseInfo: Decodable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let isDraft: Bool
    public let isPrerelease: Bool
    public let assets: [GitHubReleaseAsset]

    public var version: AppVersion? {
        AppVersion(tagName)
    }

    public init(
        tagName: String,
        name: String?,
        body: String?,
        htmlURL: URL,
        isDraft: Bool,
        isPrerelease: Bool,
        assets: [GitHubReleaseAsset]
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.isDraft = isDraft
        self.isPrerelease = isPrerelease
        self.assets = assets
    }

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
        case assets
    }
}

public struct ReleasePackageAssets: Equatable, Sendable {
    public let archive: GitHubReleaseAsset
    public let checksum: GitHubReleaseAsset?

    public init(
        archive: GitHubReleaseAsset,
        checksum: GitHubReleaseAsset?
    ) {
        self.archive = archive
        self.checksum = checksum
    }
}

public enum ReleasePackageSelector {
    public static func packageAssets(
        for release: GitHubReleaseInfo
    ) -> ReleasePackageAssets? {
        guard !release.isDraft,
              !release.isPrerelease,
              let archive = release.assets.first(where: {
                  $0.name.hasPrefix("VBeep-")
                      && $0.name.hasSuffix("-macOS-arm64.zip")
              }) else {
            return nil
        }

        let archiveStem = String(archive.name.dropLast(4))
        let checksumNames: Set<String> = [
            archive.name + ".sha256",
            archiveStem + ".sha256"
        ]
        let checksum = release.assets.first {
            checksumNames.contains($0.name)
        }
        return ReleasePackageAssets(
            archive: archive,
            checksum: checksum
        )
    }
}

public enum ReleaseChecksum {
    public static func expectedSHA256(
        from text: String,
        expectedFileName: String
    ) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let fields = rawLine.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2 else {
                continue
            }

            let hash = String(fields[0]).lowercased()
            let fileName = String(fields[1])
                .trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            guard hash.count == 64,
                  hash.allSatisfy(\.isHexDigit),
                  fileName == expectedFileName else {
                continue
            }
            return hash
        }
        return nil
    }
}

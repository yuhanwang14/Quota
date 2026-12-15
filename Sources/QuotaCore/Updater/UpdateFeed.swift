import Foundation
import QuotaShared
import Security

public struct AppVersion: Comparable, Hashable, Codable, Sendable {
    public let rawString: String
    public let components: [Int]

    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var parsed: [Int] = []
        parsed.reserveCapacity(parts.count)
        for part in parts {
            guard !part.isEmpty,
                  part.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
                  let number = Int(part),
                  number >= 0
            else {
                return nil
            }
            parsed.append(number)
        }
        self.rawString = trimmed
        self.components = parsed
    }

    public init?(tagName: String) {
        let trimmed = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
        self.init(string: stripped)
    }

    public var displayString: String {
        rawString
    }

    private var normalizedComponents: [Int] {
        var result = components
        while result.count > 1, result.last == 0 {
            result.removeLast()
        }
        return result
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.normalizedComponents == rhs.normalizedComponents
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(normalizedComponents)
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let l = lhs.normalizedComponents
        let r = rhs.normalizedComponents
        let count = max(l.count, r.count)
        for index in 0..<count {
            let lv = index < l.count ? l[index] : 0
            let rv = index < r.count ? r[index] : 0
            if lv != rv {
                return lv < rv
            }
        }
        return false
    }
}

public enum UpdateURLPolicy {
    public static let latestReleaseURLString = "https://api.github.com/repos/yuhanwang14/Quota/releases/latest"
    public static let latestReleaseURL = URL(string: latestReleaseURLString)!
    public static let assetDownloadURLPrefix = "https://github.com/yuhanwang14/Quota/releases/download/"
    public static let allowedRedirectHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]

    public static func isValidAssetURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "github.com",
              components.port == nil,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil
        else {
            return false
        }

        let path = components.percentEncodedPath
        let requiredPathPrefix = "/yuhanwang14/Quota/releases/download/"
        guard path.hasPrefix(requiredPathPrefix),
              !path.contains("//"),
              !path.contains("\\")
        else {
            return false
        }

        let tail = String(path.dropFirst(requiredPathPrefix.count))
        let segments = tail.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count >= 2,
              !segments.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else {
            return false
        }

        let decodedSegments = url.pathComponents
        guard !decodedSegments.contains(".."), !decodedSegments.contains(".") else {
            return false
        }
        return true
    }

    public static func isAllowedRedirectURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              allowedRedirectHosts.contains(host),
              components.port == nil,
              components.user == nil,
              components.password == nil
        else {
            return false
        }
        return true
    }
}

public struct RemoteRelease: Equatable, Sendable {
    public let version: AppVersion
    public let tagName: String
    public let dmgAssetName: String
    public let sha256AssetName: String
    public let dmgURL: URL
    public let sha256URL: URL

    public init(
        version: AppVersion,
        tagName: String,
        dmgAssetName: String,
        sha256AssetName: String,
        dmgURL: URL,
        sha256URL: URL
    ) {
        self.version = version
        self.tagName = tagName
        self.dmgAssetName = dmgAssetName
        self.sha256AssetName = sha256AssetName
        self.dmgURL = dmgURL
        self.sha256URL = sha256URL
    }
}

public enum ReleaseIgnoredReason: Equatable, Sendable {
    case draft
    case prerelease
}

public enum InvalidReleaseReason: Equatable, Sendable {
    case invalidJSON
    case invalidTagName
    case missingDMGAsset
    case missingSHA256Asset
    case duplicateAsset
    case invalidAssetURL
}

public enum ReleaseFeedParseOutcome: Equatable, Sendable {
    case release(RemoteRelease)
    case ignored(ReleaseIgnoredReason)
    case invalid(InvalidReleaseReason)
}

public enum ReleaseFeedParser {
    private struct ReleaseDTO: Decodable {
        let tag_name: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [AssetDTO]?
    }

    private struct AssetDTO: Decodable {
        let name: String?
        let browser_download_url: String?
    }

    public static func parse(jsonData: Data) -> ReleaseFeedParseOutcome {
        guard let dto = try? JSONDecoder().decode(ReleaseDTO.self, from: jsonData) else {
            return .invalid(.invalidJSON)
        }
        if dto.draft == true {
            return .ignored(.draft)
        }
        if dto.prerelease == true {
            return .ignored(.prerelease)
        }
        guard let rawTag = dto.tag_name,
              let version = AppVersion(tagName: rawTag)
        else {
            return .invalid(.invalidTagName)
        }

        let expectedDMGName = "Quota-\(version.rawString).dmg"
        let expectedSHA256Name = "Quota-\(version.rawString).dmg.sha256"

        let assets = dto.assets ?? []
        let dmgMatches = assets.filter { $0.name == expectedDMGName }
        let shaMatches = assets.filter { $0.name == expectedSHA256Name }

        if dmgMatches.count > 1 || shaMatches.count > 1 {
            return .invalid(.duplicateAsset)
        }
        guard let dmgAsset = dmgMatches.first else {
            return .invalid(.missingDMGAsset)
        }
        guard let shaAsset = shaMatches.first else {
            return .invalid(.missingSHA256Asset)
        }

        guard let rawDMGURL = dmgAsset.browser_download_url,
              let dmgURL = URL(string: rawDMGURL),
              UpdateURLPolicy.isValidAssetURL(dmgURL),
              let rawSHAURL = shaAsset.browser_download_url,
              let shaURL = URL(string: rawSHAURL),
              UpdateURLPolicy.isValidAssetURL(shaURL)
        else {
            return .invalid(.invalidAssetURL)
        }

        return .release(
            RemoteRelease(
                version: version,
                tagName: rawTag.trimmingCharacters(in: .whitespacesAndNewlines),
                dmgAssetName: expectedDMGName,
                sha256AssetName: expectedSHA256Name,
                dmgURL: dmgURL,
                sha256URL: shaURL
            )
        )
    }
}

public enum SHA256FileParser {
    public static let maximumFileSize = 4096

    public static func parse(_ data: Data, expectedAssetName: String) -> String? {
        guard data.count <= maximumFileSize,
              let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }

        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        guard lines.count == 1, let line = lines.first else {
            return nil
        }

        guard let match = line.wholeMatch(of: /^([0-9A-Fa-f]{64})[ \t]+(.+?)[ \t]*$/) else {
            return nil
        }

        let digest = String(match.1).lowercased()
        let fileName = String(match.2)
        guard fileName == expectedAssetName else {
            return nil
        }
        return digest
    }
}

public enum UpdateSigningPolicy {
    public static let bundleIdentifier = "com.yuhanwang.quota"
    public static let teamIdentifier = "H757XFW8A9"
    public static let requirementString = #"anchor apple generic and identifier "com.yuhanwang.quota" and certificate leaf[subject.OU] = "H757XFW8A9""#

    public static func verifyCodeSignature(at bundleURL: URL) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode
        else {
            return false
        }

        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementString as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else {
            return false
        }

        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess
    }
}

public enum UpdateInstallEligibility: Equatable, Sendable {
    case eligible
    case notAppBundle
    case runningFromVolumes
    case appTranslocated
    case localBuild
    case parentNotWritable

    public var isEligible: Bool {
        self == .eligible
    }
}

public enum UpdateEligibility {
    public static func evaluate(
        bundlePath: String,
        resolvedBundlePath: String,
        isAppBundle: Bool,
        satisfiesSigningRequirement: Bool,
        isParentWritable: Bool
    ) -> UpdateInstallEligibility {
        guard isAppBundle else {
            return .notAppBundle
        }
        if isVolumesPath(bundlePath) || isVolumesPath(resolvedBundlePath) {
            return .runningFromVolumes
        }
        if isAppTranslocationPath(bundlePath) || isAppTranslocationPath(resolvedBundlePath) {
            return .appTranslocated
        }
        guard satisfiesSigningRequirement else {
            return .localBuild
        }
        guard isParentWritable else {
            return .parentNotWritable
        }
        return .eligible
    }

    public static func current(bundle: Bundle = .main, fileManager: FileManager = .default) -> UpdateInstallEligibility {
        let bundleURL = bundle.bundleURL
        let standardizedPath = bundleURL.standardizedFileURL.path
        let resolvedPath = bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        let isApp = bundleURL.pathExtension == "app"
            && bundle.bundleIdentifier == UpdateSigningPolicy.bundleIdentifier
        let isSigned = isApp && UpdateSigningPolicy.verifyCodeSignature(at: bundleURL)
        let parentPath = bundleURL.deletingLastPathComponent().path
        let parentWritable = fileManager.isWritableFile(atPath: parentPath)

        return evaluate(
            bundlePath: standardizedPath,
            resolvedBundlePath: resolvedPath,
            isAppBundle: isApp,
            satisfiesSigningRequirement: isSigned,
            isParentWritable: parentWritable
        )
    }

    private static func isVolumesPath(_ path: String) -> Bool {
        path == "/Volumes" || path.hasPrefix("/Volumes/")
    }

    private static func isAppTranslocationPath(_ path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }
}

public enum UpdateSchedulePolicy {
    public static let initialCheckDelaySeconds: TimeInterval = 60
    public static let checkIntervalSeconds: TimeInterval = 6 * 60 * 60
    public static let minimumAutomaticCheckIntervalSeconds: TimeInterval = 30 * 60
    public static let installRetryIntervalSeconds: TimeInterval = 60

    public static func nextAutomaticCheckDate(
        automaticallyChecksForUpdates: Bool,
        launchedAt: Date,
        lastInSessionCheckAt: Date?,
        lastPersistedCheckAt: Date?,
        now: Date
    ) -> Date? {
        guard automaticallyChecksForUpdates else {
            return nil
        }

        let launchEarliest = launchedAt.addingTimeInterval(initialCheckDelaySeconds)
        let validPersisted = lastPersistedCheckAt.flatMap { $0 <= now ? $0 : nil }
        let effectiveLastCheck = [lastInSessionCheckAt, validPersisted].compactMap { $0 }.max()
        let floorEarliest = effectiveLastCheck?.addingTimeInterval(minimumAutomaticCheckIntervalSeconds)
        let intervalEarliest = lastInSessionCheckAt?.addingTimeInterval(checkIntervalSeconds)

        return [launchEarliest, floorEarliest, intervalEarliest].compactMap { $0 }.max()
    }

    public static func shouldCheckAutomatically(
        automaticallyChecksForUpdates: Bool,
        launchedAt: Date,
        lastInSessionCheckAt: Date?,
        lastPersistedCheckAt: Date?,
        now: Date
    ) -> Bool {
        guard let nextDate = nextAutomaticCheckDate(
            automaticallyChecksForUpdates: automaticallyChecksForUpdates,
            launchedAt: launchedAt,
            lastInSessionCheckAt: lastInSessionCheckAt,
            lastPersistedCheckAt: lastPersistedCheckAt,
            now: now
        ) else {
            return false
        }
        return now >= nextDate
    }

    public static func shouldInstallAutomatically(
        automaticallyChecksForUpdates: Bool,
        automaticallyInstallsUpdates: Bool,
        eligibility: UpdateInstallEligibility,
        hasVerifiedUpdate: Bool,
        isPanelVisible: Bool,
        isDetailWindowVisible: Bool
    ) -> Bool {
        automaticallyChecksForUpdates
            && automaticallyInstallsUpdates
            && eligibility.isEligible
            && hasVerifiedUpdate
            && !isPanelVisible
            && !isDetailWindowVisible
    }
}

public enum AppUpdateError: Error, Equatable, Sendable {
    case httpError(statusCode: Int)
    case invalidRelease(InvalidReleaseReason)
    case invalidSHA256File
    case checksumMismatch
    case downloadFailed(String)
    case invalidResponse
    case notEligible(UpdateInstallEligibility)
    case mountFailed(String)
    case invalidAppBundle(String)
    case signatureVerificationFailed
    case versionMismatch
    case replaceFailed(String)
    case relaunchFailed(String)

    public var localizedShortDescription: LocalizedStringResource {
        switch self {
        case .httpError(let statusCode):
            return CoreL10n.resource("updater.error.http", defaultValue: "Request failed (HTTP \(statusCode))")
        case .invalidRelease:
            return CoreL10n.resource("updater.error.invalid_release", defaultValue: "Invalid release info")
        case .invalidSHA256File:
            return CoreL10n.resource("updater.error.invalid_sha256", defaultValue: "Invalid checksum file")
        case .checksumMismatch:
            return CoreL10n.resource("updater.error.checksum_mismatch", defaultValue: "Checksum verification failed")
        case .downloadFailed(let summary):
            let clean = TextSanitizer.sanitizeErrorSummary(summary)
            if clean.isEmpty {
                return CoreL10n.resource("updater.error.download_failed", defaultValue: "Download failed")
            }
            return CoreL10n.resource("updater.error.download_failed_with_reason", defaultValue: "Download failed: \(clean)")
        case .invalidResponse:
            return CoreL10n.resource("updater.error.invalid_response", defaultValue: "Invalid response")
        case .notEligible:
            return CoreL10n.resource("updater.error.not_eligible", defaultValue: "Local build")
        case .mountFailed:
            return CoreL10n.resource("updater.error.mount_failed", defaultValue: "Failed to mount update DMG")
        case .invalidAppBundle:
            return CoreL10n.resource("updater.error.invalid_bundle", defaultValue: "Invalid update bundle")
        case .signatureVerificationFailed:
            return CoreL10n.resource("updater.error.signature_verification_failed", defaultValue: "Signature verification failed")
        case .versionMismatch:
            return CoreL10n.resource("updater.error.version_mismatch", defaultValue: "Version verification failed")
        case .replaceFailed:
            return CoreL10n.resource("updater.error.replace_failed", defaultValue: "Failed to replace app")
        case .relaunchFailed:
            return CoreL10n.resource("updater.error.relaunch_failed", defaultValue: "Failed to relaunch app")
        }
    }

    public func shortDescription(locale: Locale = .current) -> String {
        AppLocalization.string(localizedShortDescription, locale: locale)
    }
}

public struct StagedUpdateDownload: Equatable, Sendable {
    public let release: RemoteRelease
    public let directoryURL: URL
    public let dmgURL: URL
    public let expectedSHA256: String

    public init(release: RemoteRelease, directoryURL: URL, dmgURL: URL, expectedSHA256: String) {
        self.release = release
        self.directoryURL = directoryURL
        self.dmgURL = dmgURL
        self.expectedSHA256 = expectedSHA256
    }
}

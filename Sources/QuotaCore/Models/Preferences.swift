import CryptoKit
import Foundation
import QuotaShared

public enum PanelTabKind: String, CaseIterable, Codable, Sendable {
    case quota
    case usage

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .quota: return CoreL10n.resource("panel.tab.quota", defaultValue: "Quota")
        case .usage: return CoreL10n.resource("panel.tab.usage", defaultValue: "Usage")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "quota":
            self = .quota
        case "usage", "history":
            self = .usage
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported PanelTabKind: \(raw)"
            )
        }
    }
}

public enum SourceError: Error, Equatable, Codable, Sendable {
    case binaryNotFound(tool: String)
    case daemonOffline(tool: String)
    case networkUnavailable
    case timeout(seconds: Int)
    case nonZeroExit(code: Int32, summary: String)
    case decodeFailed(summary: String)
    case databaseBusy
    case fileMissing
    case databaseOpenFailed(summary: String)
    case partialRead(failedDatabases: Int, failedDirectories: Int, summary: String)

    private static let networkUnavailableMarkers: [String] = [
        "no route to host",
        "network is unreachable",
        "network is down",
        "i/o timeout",
        "context deadline exceeded",
        "no such host",
        "connection reset by peer",
        "tls handshake timeout",
        "temporary failure in name resolution",
        "could not resolve host"
    ]

    public static func isNetworkFailure(_ text: String) -> Bool {
        let lower = text.lowercased()
        return networkUnavailableMarkers.contains { lower.contains($0) }
    }

    static let codexFileFailurePrefix = "Codex rollout skipped partial files ("

    public var isPartialRead: Bool {
        if case .partialRead = self { return true }
        return false
    }

    public var localizedShortDescription: LocalizedStringResource {
        switch self {
        case .binaryNotFound(let tool):
            return CoreL10n.resource("error.source.binary_not_found", defaultValue: "\(tool) not found")
        case .daemonOffline(let tool):
            return CoreL10n.resource("error.source.daemon_offline", defaultValue: "\(tool) is not running")
        case .networkUnavailable:
            return CoreL10n.resource("error.source.network_unavailable", defaultValue: "Network Unavailable")
        case .timeout(let seconds):
            return CoreL10n.resource("error.source.timeout", defaultValue: "Request timed out (\(seconds)s)")
        case .nonZeroExit(let code, _):
            let exitCode = Int(code)
            return CoreL10n.resource("error.source.non_zero_exit", defaultValue: "Command Failed (\(exitCode))")
        case .decodeFailed:
            return CoreL10n.resource("error.source.decode_failed", defaultValue: "Parse failed")
        case .databaseBusy:
            return CoreL10n.resource("error.source.database_busy", defaultValue: "Database busy")
        case .fileMissing:
            return CoreL10n.resource("error.source.file_missing", defaultValue: "Local file not found")
        case .databaseOpenFailed:
            return CoreL10n.resource("error.source.database_open_failed", defaultValue: "Database read failed")
        case .partialRead(let failedDatabases, let failedDirectories, let summary):
            if failedDatabases > 0, failedDirectories == 0, summary.hasPrefix(Self.codexFileFailurePrefix) {
                if summary == Self.codexFileFailurePrefix + "over limit \(failedDatabases))" {
                    return CoreL10n.resource("error.source.partial_read.session_size", defaultValue: "\(failedDatabases) session files exceeded the size limit")
                }
                return CoreL10n.resource("error.source.partial_read.session_files", defaultValue: "Skipped \(failedDatabases) session files")
            }
            if failedDatabases > 0 && failedDirectories > 0 {
                return CoreL10n.resource("error.source.partial_read.both", defaultValue: "Failed \(failedDatabases) DBs (\(failedDirectories) dirs)")
            }
            if failedDatabases > 0 {
                return CoreL10n.resource("error.source.partial_read.databases", defaultValue: "Failed \(failedDatabases) DBs")
            }
            if failedDirectories > 0 {
                return CoreL10n.resource("error.source.partial_read.directories", defaultValue: "Failed \(failedDirectories) dirs")
            }
            return CoreL10n.resource("error.source.partial_read.generic", defaultValue: "Partial read")
        }
    }

    public func shortDescription(locale: Locale = .current) -> String {
        AppLocalization.string(localizedShortDescription, locale: locale)
    }

    public func sanitized() -> SourceError {
        switch self {
        case .binaryNotFound(let tool):
            return .binaryNotFound(tool: TextSanitizer.sanitize(tool))
        case .daemonOffline(let tool):
            return .daemonOffline(tool: TextSanitizer.sanitize(tool))
        case .networkUnavailable:
            return .networkUnavailable
        case .timeout(let seconds):
            return .timeout(seconds: seconds)
        case .nonZeroExit(let code, let summary):
            return .nonZeroExit(code: code, summary: TextSanitizer.sanitize(summary))
        case .decodeFailed(let summary):
            return .decodeFailed(summary: TextSanitizer.sanitize(summary))
        case .databaseBusy:
            return .databaseBusy
        case .fileMissing:
            return .fileMissing
        case .databaseOpenFailed(let summary):
            return .databaseOpenFailed(summary: TextSanitizer.sanitize(summary))
        case .partialRead(let failedDatabases, let failedDirectories, let summary):
            return .partialRead(
                failedDatabases: failedDatabases,
                failedDirectories: failedDirectories,
                summary: TextSanitizer.sanitize(summary)
            )
        }
    }
}

public enum DataFreshness: Equatable, Sendable {
    case fresh
    case stale(age: TimeInterval)
    case errorWithCache(SourceError)
    case errorEmpty(SourceError)
    case empty
}

public struct SourceVersionStamp: Equatable, Sendable {
    public let hasValue: Bool
    public let valueVersion: UInt64
    public let fetchedAt: Date?
    public let lastDurationMs: Int?

    public init(hasValue: Bool, valueVersion: UInt64, fetchedAt: Date?, lastDurationMs: Int?) {
        self.hasValue = hasValue
        self.valueVersion = valueVersion
        self.fetchedAt = fetchedAt
        self.lastDurationMs = lastDurationMs
    }
}

public protocol VersionContentComparable {
    func isVersionContentEqual(to other: Self) -> Bool
}

extension Array: VersionContentComparable where Element: VersionContentComparable {
    public func isVersionContentEqual(to other: [Element]) -> Bool {
        count == other.count && zip(self, other).allSatisfy { $0.isVersionContentEqual(to: $1) }
    }
}

public struct SourceFetchState<Value: Equatable & Codable & Sendable>: Equatable, Codable, Sendable {
    public var value: Value? {
        didSet {
            if !Self.areVersionContentsEqual(oldValue, value) {
                valueVersion &+= 1
            }
        }
    }
    public var fetchedAt: Date?
    public var isRefreshing: Bool
    public var lastError: SourceError?
    public var lastDurationMs: Int?
    public var staleAfterSeconds: TimeInterval
    public private(set) var valueVersion: UInt64

    public init(
        value: Value? = nil,
        fetchedAt: Date? = nil,
        isRefreshing: Bool = false,
        lastError: SourceError? = nil,
        lastDurationMs: Int? = nil,
        staleAfterSeconds: TimeInterval = 240,
        valueVersion: UInt64? = nil
    ) {
        self.value = value
        self.fetchedAt = fetchedAt
        self.isRefreshing = isRefreshing
        self.lastError = lastError
        self.lastDurationMs = lastDurationMs
        self.staleAfterSeconds = staleAfterSeconds
        self.valueVersion = valueVersion ?? (value != nil ? 1 : 0)
    }

    private enum CodingKeys: String, CodingKey {
        case value
        case fetchedAt
        case isRefreshing
        case lastError
        case lastDurationMs
        case staleAfterSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedValue = try c.decodeIfPresent(Value.self, forKey: .value)
        self.value = decodedValue
        self.fetchedAt = try c.decodeIfPresent(Date.self, forKey: .fetchedAt)
        self.isRefreshing = try c.decodeIfPresent(Bool.self, forKey: .isRefreshing) ?? false
        self.lastError = try c.decodeIfPresent(SourceError.self, forKey: .lastError)
        self.lastDurationMs = try c.decodeIfPresent(Int.self, forKey: .lastDurationMs)
        self.staleAfterSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .staleAfterSeconds) ?? 240
        self.valueVersion = decodedValue != nil ? 1 : 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(value, forKey: .value)
        try c.encodeIfPresent(fetchedAt, forKey: .fetchedAt)
        try c.encode(isRefreshing, forKey: .isRefreshing)
        try c.encodeIfPresent(lastError, forKey: .lastError)
        try c.encodeIfPresent(lastDurationMs, forKey: .lastDurationMs)
        try c.encode(staleAfterSeconds, forKey: .staleAfterSeconds)
    }

    public static func == (lhs: SourceFetchState<Value>, rhs: SourceFetchState<Value>) -> Bool {
        lhs.value == rhs.value
            && lhs.fetchedAt == rhs.fetchedAt
            && lhs.isRefreshing == rhs.isRefreshing
            && lhs.lastError == rhs.lastError
            && lhs.lastDurationMs == rhs.lastDurationMs
            && lhs.staleAfterSeconds == rhs.staleAfterSeconds
    }

    public var versionStamp: SourceVersionStamp {
        SourceVersionStamp(
            hasValue: value != nil,
            valueVersion: valueVersion,
            fetchedAt: fetchedAt,
            lastDurationMs: lastDurationMs
        )
    }

    public func freshness(now: Date = Date()) -> DataFreshness {
        if let lastError {
            return value != nil ? .errorWithCache(lastError) : .errorEmpty(lastError)
        }
        guard value != nil, let fetchedAt else {
            return .empty
        }
        let age = max(0, now.timeIntervalSince(fetchedAt))
        if age > staleAfterSeconds {
            return .stale(age: age)
        }
        return .fresh
    }

    public func isPastStaleLimit(now: Date) -> Bool {
        guard let fetchedAt else { return false }
        return now.timeIntervalSince(fetchedAt) > staleAfterSeconds
    }

    public func mapValue(_ transform: (Value) -> Value) -> SourceFetchState<Value> {
        let mapped = value.map(transform)
        return SourceFetchState(
            value: mapped,
            fetchedAt: fetchedAt,
            isRefreshing: isRefreshing,
            lastError: lastError?.sanitized(),
            lastDurationMs: lastDurationMs,
            staleAfterSeconds: staleAfterSeconds,
            valueVersion: valueVersion
        )
    }

    private static func areVersionContentsEqual(_ lhs: Value?, _ rhs: Value?) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none):
            return true
        case let (.some(l), .some(r)):
            return areValuesVersionContentEqual(l, r)
        default:
            return false
        }
    }

    private static func areValuesVersionContentEqual(_ lhs: Value, _ rhs: Value) -> Bool {
        func compare<T: VersionContentComparable>(_ a: T, _ b: Value) -> Bool {
            guard let typedB = b as? T else { return false }
            return a.isVersionContentEqual(to: typedB)
        }
        if let comparable = lhs as? any VersionContentComparable {
            return compare(comparable, rhs)
        }
        return lhs == rhs
    }
}

public enum DataSourceAvailability: String, Equatable, Codable, Sendable {
    case installed
    case notInstalled
    case disabled
}

public struct SourceInstallationState: Equatable, Codable, Sendable {
    public var availability: [DataSourceKind: DataSourceAvailability]
    public var agyQuotaToolInstalled: Bool
    public var agyHistoryRootInstalled: Bool

    public init(
        availability: [DataSourceKind: DataSourceAvailability] = Dictionary(
            uniqueKeysWithValues: DataSourceKind.allCases.map { ($0, .installed) }
        ),
        agyQuotaToolInstalled: Bool = true,
        agyHistoryRootInstalled: Bool = true
    ) {
        self.availability = availability
        self.agyQuotaToolInstalled = agyQuotaToolInstalled
        self.agyHistoryRootInstalled = agyHistoryRootInstalled
    }

    public func state(for source: DataSourceKind) -> DataSourceAvailability {
        availability[source] ?? .installed
    }

    public func isActive(_ source: DataSourceKind) -> Bool {
        state(for: source) == .installed
    }

    public func isQuotaActive(_ source: DataSourceKind) -> Bool {
        guard isActive(source) else { return false }
        switch source {
        case .ocx:
            return true
        case .agy:
            return agyQuotaToolInstalled
        case .codex, .claude, .cursor, .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch:
            return false
        }
    }
}

public enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case system
    case english
    case simplifiedChinese

    public static func resolveSystemLanguageCode(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        AppLocalization.resolveLanguageCode(preferredLanguages: preferredLanguages)
    }

    public func resolvedLanguageCode(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        switch self {
        case .system:
            return Self.resolveSystemLanguageCode(preferredLanguages: preferredLanguages)
        case .english:
            return "en"
        case .simplifiedChinese:
            return "zh-Hans"
        }
    }

    public func resolvedLocale(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> Locale {
        Locale(identifier: resolvedLanguageCode(preferredLanguages: preferredLanguages))
    }

    public func displayTitle(in languageCode: String) -> String {
        switch self {
        case .system:
            return AppLocalization.string("settings.language.system", bundle: .module, languageCode: languageCode)
        case .english:
            return AppLocalization.string("settings.language.english", bundle: .module, languageCode: languageCode)
        case .simplifiedChinese:
            return AppLocalization.string("settings.language.simplified_chinese", bundle: .module, languageCode: languageCode)
        }
    }
}

public enum QuotaDisplayDirection: String, CaseIterable, Codable, Sendable {
    case remaining
    case used

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .remaining: return CoreL10n.resource("direction.remaining", defaultValue: "Remaining")
        case .used: return CoreL10n.resource("direction.used", defaultValue: "Used")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }
}

public enum MenuBarMode: String, CaseIterable, Codable, Sendable {
    case providerRings
    case numberedRings
    case dualRings
    case logoAndTokens

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .providerRings: return CoreL10n.resource("menubar.mode.provider_rings", defaultValue: "Three-Color Rings")
        case .numberedRings: return CoreL10n.resource("menubar.mode.numbered_rings", defaultValue: "Numbers in Rings")
        case .dualRings: return CoreL10n.resource("menubar.mode.dual_rings", defaultValue: "Dual Rings")
        case .logoAndTokens: return CoreL10n.resource("menubar.mode.logo_and_tokens", defaultValue: "Logo & Tokens")
        }
    }

    public func displayTitle(locale: Locale) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }

    public var displayTitle: String {
        displayTitle(locale: .current)
    }
}

public struct UserPreferences: Equatable, Codable, Sendable {
    public static let allowedPollIntervals: [TimeInterval] = [5, 10, 30]
    public static let defaultOcxPollIntervalSeconds: TimeInterval = 10
    public static let defaultAgyPollIntervalSeconds: TimeInterval = 30

    public var displayDirection: QuotaDisplayDirection
    public var menuBarMode: MenuBarMode
    public var hasCustomizedPins: Bool
    public var pinnedAccountIDs: Set<String>
    public var customOcxPath: String?
    public var customAgyPath: String?
    public var ocxPollIntervalSeconds: TimeInterval
    public var agyPollIntervalSeconds: TimeInterval
    public var launchAtLogin: Bool
    public var capacityMultiplierOverrides: [String: Double]
    public var automaticallyChecksForUpdates: Bool
    public var automaticallyInstallsUpdates: Bool
    public var disabledSources: Set<DataSourceKind>
    public var companionSyncEnabled: Bool
    public var companionDeviceID: String?
    public var appLanguage: AppLanguage

    public init(
        displayDirection: QuotaDisplayDirection = .remaining,
        menuBarMode: MenuBarMode = .providerRings,
        hasCustomizedPins: Bool = false,
        pinnedAccountIDs: Set<String> = [],
        customOcxPath: String? = nil,
        customAgyPath: String? = nil,
        ocxPollIntervalSeconds: TimeInterval = UserPreferences.defaultOcxPollIntervalSeconds,
        agyPollIntervalSeconds: TimeInterval = UserPreferences.defaultAgyPollIntervalSeconds,
        launchAtLogin: Bool = false,
        capacityMultiplierOverrides: [String: Double] = [:],
        automaticallyChecksForUpdates: Bool = true,
        automaticallyInstallsUpdates: Bool = true,
        disabledSources: Set<DataSourceKind> = [],
        companionSyncEnabled: Bool = true,
        companionDeviceID: String? = nil,
        appLanguage: AppLanguage = .system
    ) {
        self.displayDirection = displayDirection
        self.menuBarMode = menuBarMode
        self.hasCustomizedPins = hasCustomizedPins
        self.pinnedAccountIDs = pinnedAccountIDs
        self.customOcxPath = customOcxPath
        self.customAgyPath = customAgyPath
        self.ocxPollIntervalSeconds = ocxPollIntervalSeconds
        self.agyPollIntervalSeconds = agyPollIntervalSeconds
        self.launchAtLogin = launchAtLogin
        self.capacityMultiplierOverrides = capacityMultiplierOverrides
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.automaticallyInstallsUpdates = automaticallyInstallsUpdates
        self.disabledSources = disabledSources
        self.companionSyncEnabled = companionSyncEnabled
        self.companionDeviceID = companionDeviceID.flatMap(Self.normalizedCompanionDeviceID)
        self.appLanguage = appLanguage
    }

    private enum CodingKeys: String, CodingKey {
        case displayDirection
        case menuBarMode
        case hasCustomizedPins
        case pinnedAccountIDs
        case customOcxPath
        case customAgyPath
        case ocxPollIntervalSeconds
        case agyPollIntervalSeconds
        case launchAtLogin
        case capacityMultiplierOverrides
        case automaticallyChecksForUpdates
        case automaticallyInstallsUpdates
        case disabledSources
        case companionSyncEnabled
        case companionDeviceID
        case appLanguage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.displayDirection = (try? c.decodeIfPresent(QuotaDisplayDirection.self, forKey: .displayDirection)) ?? .remaining
        self.menuBarMode = (try? c.decodeIfPresent(MenuBarMode.self, forKey: .menuBarMode)) ?? .providerRings
        self.hasCustomizedPins = (try? c.decodeIfPresent(Bool.self, forKey: .hasCustomizedPins)) ?? false
        self.pinnedAccountIDs = (try? c.decodeIfPresent(Set<String>.self, forKey: .pinnedAccountIDs)) ?? []
        self.customOcxPath = (try? c.decodeIfPresent(String.self, forKey: .customOcxPath)) ?? nil
        self.customAgyPath = (try? c.decodeIfPresent(String.self, forKey: .customAgyPath)) ?? nil
        self.ocxPollIntervalSeconds = (try? c.decodeIfPresent(TimeInterval.self, forKey: .ocxPollIntervalSeconds)) ?? Self.defaultOcxPollIntervalSeconds
        self.agyPollIntervalSeconds = (try? c.decodeIfPresent(TimeInterval.self, forKey: .agyPollIntervalSeconds)) ?? Self.defaultAgyPollIntervalSeconds
        self.launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? false
        self.capacityMultiplierOverrides = ((try? c.decodeIfPresent([String: Double].self, forKey: .capacityMultiplierOverrides)) ?? [:])
            .filter { PlanCapacity.isValidMultiplier($0.value) }
        self.automaticallyChecksForUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .automaticallyChecksForUpdates)) ?? true
        self.automaticallyInstallsUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .automaticallyInstallsUpdates)) ?? true
        self.disabledSources = Set((try? c.decodeIfPresent(LossyDecodableArray<DataSourceKind>.self, forKey: .disabledSources))?.elements ?? [])
        self.companionSyncEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .companionSyncEnabled)) ?? true
        self.companionDeviceID = ((try? c.decodeIfPresent(String.self, forKey: .companionDeviceID)) ?? nil)
            .flatMap(Self.normalizedCompanionDeviceID)
        if c.contains(.appLanguage) {
            self.appLanguage = (try? c.decodeIfPresent(AppLanguage.self, forKey: .appLanguage)) ?? .system
        } else {
            self.appLanguage = .simplifiedChinese
        }
    }

    public func editablePinnedIDs(focus: FocusStatus) -> Set<String> {
        hasCustomizedPins ? pinnedAccountIDs : focus.resolvedPinnedIDs
    }

    public func visiblePinnedIDs(focus: FocusStatus) -> Set<String> {
        focus.resolvedPinnedIDs.intersection(editablePinnedIDs(focus: focus))
    }

    public mutating func setPinned(_ accountID: String, pinned: Bool, focus: FocusStatus) {
        pinnedAccountIDs = editablePinnedIDs(focus: focus)
        hasCustomizedPins = true
        if pinned {
            pinnedAccountIDs.insert(accountID)
        } else {
            pinnedAccountIDs.remove(accountID)
        }
    }

    public var companionRecordName: String? {
        companionDeviceID.map { "mac-\($0)" }
    }

    public mutating func ensureCompanionDeviceID() {
        if companionDeviceID == nil {
            companionDeviceID = UUID().uuidString.lowercased()
        }
    }

    private static func normalizedCompanionDeviceID(_ raw: String) -> String? {
        UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines))?.uuidString.lowercased()
    }

    public static func isAllowedPollInterval(_ value: TimeInterval) -> Bool {
        value.isFinite && allowedPollIntervals.contains(value)
    }

    @discardableResult
    public mutating func migratePollIntervals() -> Bool {
        var didMigrate = false
        if !Self.isAllowedPollInterval(ocxPollIntervalSeconds) {
            ocxPollIntervalSeconds = Self.defaultOcxPollIntervalSeconds
            didMigrate = true
        }
        if !Self.isAllowedPollInterval(agyPollIntervalSeconds) {
            agyPollIntervalSeconds = Self.defaultAgyPollIntervalSeconds
            didMigrate = true
        }
        return didMigrate
    }

    public mutating func setCustomPath(_ path: String?, for tool: ManagedTool) {
        switch tool {
        case .ocx: customOcxPath = path
        case .agy: customAgyPath = path
        case .zstd: break
        }
    }
}

public struct HistoryFileStamp: Equatable, Codable, Sendable {
    public let path: String?
    public let modificationDate: Date?

    public init(path: String? = nil, modificationDate: Date? = nil) {
        self.path = path.map(Self.pathDigest(for:))
        self.modificationDate = modificationDate
    }

    private init(digest: String?, modificationDate: Date?) {
        self.path = digest
        self.modificationDate = modificationDate
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case modificationDate
        case modificationReferenceTimestamp
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.path = try c.decodeIfPresent(String.self, forKey: .path)
        if let referenceTime = try c.decodeIfPresent(Double.self, forKey: .modificationReferenceTimestamp),
           referenceTime.isFinite {
            self.modificationDate = Date(timeIntervalSinceReferenceDate: referenceTime)
        } else {
            self.modificationDate = try c.decodeIfPresent(Date.self, forKey: .modificationDate)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(path, forKey: .path)
        try c.encodeIfPresent(modificationDate, forKey: .modificationDate)
        if let modificationDate, modificationDate.timeIntervalSinceReferenceDate.isFinite {
            try c.encode(modificationDate.timeIntervalSinceReferenceDate, forKey: .modificationReferenceTimestamp)
        }
    }

    public static func pathDigest(for rawPath: String) -> String {
        let digest = SHA256.hash(data: Data(rawPath.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func sanitized() -> HistoryFileStamp {
        guard let path else { return self }
        if Self.isValidSHA256Hex(path) {
            return self
        }
        return HistoryFileStamp(digest: nil, modificationDate: modificationDate)
    }

    private static func isValidSHA256Hex(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy { byte in
            (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
        }
    }
}

public struct AppSnapshotCache: Equatable, Codable, Sendable {
    public static let currentSchemaVersion = 9

    public let schemaVersion: Int
    public let savedAt: Date
    public let ocxAccounts: SourceFetchState<[QuotaAccount]>
    public let agyAccounts: SourceFetchState<[QuotaAccount]>
    public let agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>]
    public let ocxUsageToday: SourceFetchState<UsageReport>
    public let ocxUsage7d: SourceFetchState<UsageReport>
    public let ocxUsage30d: SourceFetchState<UsageReport>
    public let ocxUsageAll: SourceFetchState<UsageReport>
    public let codexHistory: SourceFetchState<CodexLegacySummary>
    public let codexTokenHistory: SourceFetchState<CodexRolloutHistorySummary>
    public let claudeHistory: SourceFetchState<ClaudeArchiveSummary>
    public let agyHistory: SourceFetchState<AntigravityArchiveSummary>
    public let agyTokenHistory: SourceFetchState<AgyTokenHistorySummary>
    public let cursorHistory: SourceFetchState<CursorLocalSummary>
    public let historyFileStamps: [String: HistoryFileStamp]
    public let codexRolloutFileCache: [String: CodexRolloutFileCacheEntry]
    public let codexRolloutReaderVersion: Int
    public let codexRolloutCutoffDate: Date?
    public let codexRolloutTimeZoneIdentifier: String?
    public let codexRolloutPriceCatalogVersion: String
    public let agyTokenFileCache: [String: AgyTokenFileCacheEntry]
    public let agyTokenReaderVersion: Int
    public let agyTokenTimeZoneIdentifier: String?
    public let agyTokenPriceCatalogVersion: String
    public let ocxDerivedCostVersion: Int
    public let ocxPriceCatalogVersion: String
    public let claudeAllocationVersion: Int
    public let claudePriceCatalogVersion: String

    public init(
        schemaVersion: Int = AppSnapshotCache.currentSchemaVersion,
        savedAt: Date,
        ocxAccounts: SourceFetchState<[QuotaAccount]>,
        agyAccounts: SourceFetchState<[QuotaAccount]>,
        agyExtraAccounts: [String: SourceFetchState<[QuotaAccount]>] = [:],
        ocxUsageToday: SourceFetchState<UsageReport>,
        ocxUsage7d: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 600),
        ocxUsage30d: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 600),
        ocxUsageAll: SourceFetchState<UsageReport> = SourceFetchState(staleAfterSeconds: 1200),
        codexHistory: SourceFetchState<CodexLegacySummary> = SourceFetchState(staleAfterSeconds: 1800),
        codexTokenHistory: SourceFetchState<CodexRolloutHistorySummary> = SourceFetchState(staleAfterSeconds: 1800),
        claudeHistory: SourceFetchState<ClaudeArchiveSummary> = SourceFetchState(staleAfterSeconds: 1800),
        agyHistory: SourceFetchState<AntigravityArchiveSummary> = SourceFetchState(staleAfterSeconds: 1800),
        agyTokenHistory: SourceFetchState<AgyTokenHistorySummary> = SourceFetchState(staleAfterSeconds: 600),
        cursorHistory: SourceFetchState<CursorLocalSummary> = SourceFetchState(staleAfterSeconds: 1800),
        historyFileStamps: [String: HistoryFileStamp] = [:],
        codexRolloutFileCache: [String: CodexRolloutFileCacheEntry] = [:],
        codexRolloutReaderVersion: Int = CodexRolloutReader.currentReaderVersion,
        codexRolloutCutoffDate: Date? = nil,
        codexRolloutTimeZoneIdentifier: String? = nil,
        codexRolloutPriceCatalogVersion: String = ModelPriceCatalog.version,
        agyTokenFileCache: [String: AgyTokenFileCacheEntry] = [:],
        agyTokenReaderVersion: Int = AgyTokenHistoryReader.currentReaderVersion,
        agyTokenTimeZoneIdentifier: String? = nil,
        agyTokenPriceCatalogVersion: String = ModelPriceCatalog.version,
        ocxDerivedCostVersion: Int = OcxUsageMapper.derivedCostAlgorithmVersion,
        ocxPriceCatalogVersion: String = ModelPriceCatalog.version,
        claudeAllocationVersion: Int = ClaudeHistoryReader.allocationAlgorithmVersion,
        claudePriceCatalogVersion: String = ModelPriceCatalog.version
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.ocxAccounts = ocxAccounts
        self.agyAccounts = agyAccounts
        self.agyExtraAccounts = agyExtraAccounts
        self.ocxUsageToday = ocxUsageToday
        self.ocxUsage7d = ocxUsage7d
        self.ocxUsage30d = ocxUsage30d
        self.ocxUsageAll = ocxUsageAll
        self.codexHistory = codexHistory
        self.codexTokenHistory = codexTokenHistory
        self.claudeHistory = claudeHistory
        self.agyHistory = agyHistory
        self.agyTokenHistory = agyTokenHistory
        self.cursorHistory = cursorHistory
        self.historyFileStamps = historyFileStamps
        self.codexRolloutFileCache = codexRolloutFileCache
        self.codexRolloutReaderVersion = codexRolloutReaderVersion
        self.codexRolloutCutoffDate = codexRolloutCutoffDate
        self.codexRolloutTimeZoneIdentifier = codexRolloutTimeZoneIdentifier
        self.codexRolloutPriceCatalogVersion = codexRolloutPriceCatalogVersion
        self.agyTokenFileCache = agyTokenFileCache
        self.agyTokenReaderVersion = agyTokenReaderVersion
        self.agyTokenTimeZoneIdentifier = agyTokenTimeZoneIdentifier
        self.agyTokenPriceCatalogVersion = agyTokenPriceCatalogVersion
        self.ocxDerivedCostVersion = ocxDerivedCostVersion
        self.ocxPriceCatalogVersion = ocxPriceCatalogVersion
        self.claudeAllocationVersion = claudeAllocationVersion
        self.claudePriceCatalogVersion = claudePriceCatalogVersion
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case savedAt
        case ocxAccounts
        case agyAccounts
        case agyExtraAccounts
        case ocxUsageToday
        case ocxUsage7d
        case ocxUsage30d
        case ocxUsageAll
        case codexHistory
        case codexTokenHistory
        case claudeHistory
        case agyHistory
        case agyTokenHistory
        case cursorHistory
        case historyFileStamps
        case codexRolloutFileCache
        case codexRolloutReaderVersion
        case codexRolloutCutoffDate
        case codexRolloutTimeZoneIdentifier
        case codexRolloutPriceCatalogVersion
        case agyTokenFileCache
        case agyTokenReaderVersion
        case agyTokenTimeZoneIdentifier
        case agyTokenPriceCatalogVersion
        case ocxDerivedCostVersion
        case ocxPriceCatalogVersion
        case claudeAllocationVersion
        case claudePriceCatalogVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        self.savedAt = try c.decode(Date.self, forKey: .savedAt)
        self.ocxAccounts = try c.decode(SourceFetchState<[QuotaAccount]>.self, forKey: .ocxAccounts)
        self.agyAccounts = try c.decode(SourceFetchState<[QuotaAccount]>.self, forKey: .agyAccounts)
        self.agyExtraAccounts = try c.decodeIfPresent([String: SourceFetchState<[QuotaAccount]>].self, forKey: .agyExtraAccounts) ?? [:]
        self.ocxUsageToday = try c.decode(SourceFetchState<UsageReport>.self, forKey: .ocxUsageToday)
        self.ocxUsage7d = try c.decode(SourceFetchState<UsageReport>.self, forKey: .ocxUsage7d)
        self.ocxUsage30d = try c.decode(SourceFetchState<UsageReport>.self, forKey: .ocxUsage30d)
        self.ocxUsageAll = try c.decode(SourceFetchState<UsageReport>.self, forKey: .ocxUsageAll)
        self.codexHistory = try c.decode(SourceFetchState<CodexLegacySummary>.self, forKey: .codexHistory)
        self.codexTokenHistory = try c.decodeIfPresent(SourceFetchState<CodexRolloutHistorySummary>.self, forKey: .codexTokenHistory) ?? SourceFetchState(staleAfterSeconds: 1800)
        self.claudeHistory = try c.decode(SourceFetchState<ClaudeArchiveSummary>.self, forKey: .claudeHistory)
        self.agyHistory = try c.decode(SourceFetchState<AntigravityArchiveSummary>.self, forKey: .agyHistory)
        self.agyTokenHistory = try c.decode(SourceFetchState<AgyTokenHistorySummary>.self, forKey: .agyTokenHistory)
        self.cursorHistory = try c.decode(SourceFetchState<CursorLocalSummary>.self, forKey: .cursorHistory)
        self.historyFileStamps = try c.decode([String: HistoryFileStamp].self, forKey: .historyFileStamps)
        self.codexRolloutFileCache = try c.decodeIfPresent([String: CodexRolloutFileCacheEntry].self, forKey: .codexRolloutFileCache) ?? [:]
        self.codexRolloutReaderVersion = try c.decodeIfPresent(Int.self, forKey: .codexRolloutReaderVersion) ?? 0
        self.codexRolloutCutoffDate = try c.decodeIfPresent(Date.self, forKey: .codexRolloutCutoffDate)
        self.codexRolloutTimeZoneIdentifier = try c.decodeIfPresent(String.self, forKey: .codexRolloutTimeZoneIdentifier)
        self.codexRolloutPriceCatalogVersion = try c.decodeIfPresent(String.self, forKey: .codexRolloutPriceCatalogVersion) ?? ""
        self.agyTokenFileCache = try c.decode([String: AgyTokenFileCacheEntry].self, forKey: .agyTokenFileCache)
        self.agyTokenReaderVersion = try c.decode(Int.self, forKey: .agyTokenReaderVersion)
        self.agyTokenTimeZoneIdentifier = try c.decodeIfPresent(String.self, forKey: .agyTokenTimeZoneIdentifier)
        self.agyTokenPriceCatalogVersion = try c.decodeIfPresent(String.self, forKey: .agyTokenPriceCatalogVersion) ?? ""
        self.ocxDerivedCostVersion = try c.decodeIfPresent(Int.self, forKey: .ocxDerivedCostVersion) ?? 0
        self.ocxPriceCatalogVersion = try c.decodeIfPresent(String.self, forKey: .ocxPriceCatalogVersion) ?? ""
        self.claudeAllocationVersion = try c.decodeIfPresent(Int.self, forKey: .claudeAllocationVersion) ?? 0
        self.claudePriceCatalogVersion = try c.decodeIfPresent(String.self, forKey: .claudePriceCatalogVersion) ?? ""
    }
}

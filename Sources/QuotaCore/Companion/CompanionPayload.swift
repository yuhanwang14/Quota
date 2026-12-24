import Foundation

public struct CompanionPayload: Equatable, Sendable {
    public let data: Data
    public let signature: Data
    public let generatedAt: Date
    public let schemaVersion: Int
    public let alertLevel: CompanionAlertLevel

    public init(snapshot: CompanionSnapshot) throws {
        let unstamped = CompanionSnapshot(
            schemaVersion: snapshot.schemaVersion,
            generatedAt: Date(timeIntervalSince1970: 0),
            timeZoneIdentifier: snapshot.timeZoneIdentifier,
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: snapshot.rings,
            overallAlertLevel: snapshot.overallAlertLevel,
            groups: snapshot.groups,
            usage: snapshot.usage
        )
        self.data = try CompanionSnapshotCodec.encode(snapshot)
        self.signature = try CompanionSnapshotCodec.encode(unstamped)
        self.generatedAt = snapshot.generatedAt
        self.schemaVersion = snapshot.schemaVersion
        self.alertLevel = snapshot.overallAlertLevel
    }
}

public struct CompanionStateFingerprint: Equatable, Sendable {
    private struct UsageStateStamp: Equatable, Sendable {
        let hasValue: Bool
        let valueVersion: UInt64

        init(_ stamp: SourceVersionStamp) {
            self.hasValue = stamp.hasValue
            self.valueVersion = stamp.valueVersion
        }
    }

    public let alertLevel: CompanionAlertLevel
    private let quotaAccounts: [QuotaAccount]
    private let starredAccountIDs: Set<String>
    private let usageStamps: [UsageStateStamp]
    private let localHistory: LocalModelHistory?
    private let clientHistory: ClientUsageHistory?
    private let sourceAvailability: SourceInstallationState
    private let disabledSources: Set<DataSourceKind>
    private let capacityMultiplierOverrides: [String: Double]
    private let localDay: String
    private let timeZoneIdentifier: String

    public init(snapshot: CoordinatorSnapshot, preferences: UserPreferences, now: Date, timeZone: TimeZone) {
        let focus = snapshot.focusStatus(preferences: preferences)
        self.alertLevel = CompanionAlertLevel(focus.alertLevel)
        self.localHistory = snapshot.companionLocalHistory(disabled: preferences.disabledSources)
        self.clientHistory = snapshot.companionClients(disabled: preferences.disabledSources)
        self.quotaAccounts = CompanionSnapshotProjector.activeQuotaAccounts(in: snapshot, preferences: preferences)
            .map { $0.withoutFetchTimestamp() }
        self.starredAccountIDs = focus.resolvedPinnedIDs
        self.usageStamps = UsageRange.allCases.map { UsageStateStamp(snapshot.usageState(for: $0).versionStamp) } + [
            UsageStateStamp(snapshot.codexTokenHistory.versionStamp),
            UsageStateStamp(snapshot.claudeHistory.versionStamp),
            UsageStateStamp(snapshot.agyTokenHistory.versionStamp)
        ]
        self.sourceAvailability = snapshot.sourceAvailability
        self.disabledSources = preferences.disabledSources
        self.capacityMultiplierOverrides = preferences.capacityMultiplierOverrides
        self.localDay = TimestampNormalizer.dayString(from: now, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
    }
}

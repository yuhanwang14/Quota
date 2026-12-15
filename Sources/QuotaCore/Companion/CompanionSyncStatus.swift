import Foundation
import QuotaShared

public enum CompanionSyncFailure: Equatable, Sendable {
    case network
    case notAuthenticated
    case quotaExceeded
    case temporarilyUnavailable
    case accountRestricted
    case configuration
    case zoneDeletedByUser
    case payloadRejected
    case other(code: Int)

    public var localizedShortDescription: LocalizedStringResource {
        switch self {
        case .network:
            return CoreL10n.resource("companion.sync.failure.network", defaultValue: "Network Unavailable")
        case .notAuthenticated:
            return CoreL10n.resource("companion.sync.failure.not_authenticated", defaultValue: "Not signed in to iCloud")
        case .quotaExceeded:
            return CoreL10n.resource("companion.sync.failure.quota_exceeded", defaultValue: "iCloud storage full")
        case .temporarilyUnavailable:
            return CoreL10n.resource("companion.sync.failure.temporarily_unavailable", defaultValue: "iCloud temporarily unavailable")
        case .accountRestricted:
            return CoreL10n.resource("companion.sync.failure.account_restricted", defaultValue: "iCloud restricted")
        case .configuration:
            return CoreL10n.resource("companion.sync.failure.configuration", defaultValue: "iCloud configuration error")
        case .zoneDeletedByUser:
            return CoreL10n.resource("companion.sync.failure.zone_deleted", defaultValue: "Cloud data deleted in iCloud settings")
        case .payloadRejected:
            return CoreL10n.resource("companion.sync.failure.payload_rejected", defaultValue: "Invalid sync data")
        case .other(let code):
            return CoreL10n.resource("companion.sync.failure.other", defaultValue: "Sync failed (\(code))")
        }
    }

    public func shortDescription(locale: Locale = .current) -> String {
        AppLocalization.string(localizedShortDescription, locale: locale)
    }
}

public struct CompanionSyncError: Error, Equatable, Sendable {
    public let failure: CompanionSyncFailure
    public let retryAfterSeconds: TimeInterval?

    public init(failure: CompanionSyncFailure, retryAfterSeconds: TimeInterval? = nil) {
        self.failure = failure
        self.retryAfterSeconds = retryAfterSeconds
    }
}

public enum CompanionSyncStatus: Equatable, Sendable {
    case off
    case localBuild
    case waiting
    case notSignedIn
    case synced(Date)
    case failed(CompanionSyncFailure)
    case deleting
    case deletionFailed(CompanionSyncFailure)

    public var isError: Bool {
        switch self {
        case .failed, .deletionFailed:
            return true
        case .off, .localBuild, .waiting, .notSignedIn, .synced, .deleting:
            return false
        }
    }

    public func displayText(now: Date, locale: Locale = .current) -> String {
        switch self {
        case .off:
            return CoreL10n.string("companion.sync.status.off", locale: locale)
        case .localBuild:
            return CoreL10n.string("companion.sync.status.local_build", locale: locale)
        case .waiting:
            return CoreL10n.string("companion.sync.status.waiting", locale: locale)
        case .notSignedIn:
            return CoreL10n.string("companion.sync.status.not_signed_in", locale: locale)
        case .synced(let date):
            let age = MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale)
            return CoreL10n.format("companion.sync.status.synced", locale: locale, age)
        case .failed(let failure):
            return failure.shortDescription(locale: locale)
        case .deleting:
            return CoreL10n.string("companion.sync.status.deleting", locale: locale)
        case .deletionFailed(let failure):
            return CoreL10n.format("companion.sync.status.deletion_failed", locale: locale, failure.shortDescription(locale: locale))
        }
    }
}

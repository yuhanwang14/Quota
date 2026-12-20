import Foundation

public enum CompanionPublishDecision: Equatable, Sendable {
    case publish
    case skipUnchanged
}

public struct CompanionSyncPolicy: Equatable, Sendable {
    public static let debounceInterval: TimeInterval = 60
    public static let heartbeatInterval: TimeInterval = 15 * 60
    public static let usageRefreshInterval: TimeInterval = 5 * 60
    public static let initialUsageRefreshDelay: TimeInterval = 15
    public static let initialRetryDelay: TimeInterval = 30
    public static let maximumRetryDelay: TimeInterval = 30 * 60

    public private(set) var pendingChangeSince: Date?
    public private(set) var latestChangeAt: Date?
    private var urgentChangeAt: Date?
    public private(set) var currentAlertLevel: CompanionAlertLevel = .none
    public private(set) var lastPublishedAt: Date?
    public private(set) var lastPublishedSignature: Data?
    public private(set) var lastPublishedAlertLevel: CompanionAlertLevel = .none
    public private(set) var retryNotBefore: Date?
    public private(set) var consecutiveFailures = 0
    public private(set) var isSourceAvailabilityConfirmed = false

    public init() {}

    public var hasAlertEscalation: Bool {
        currentAlertLevel > lastPublishedAlertLevel
    }

    public mutating func confirmSourceAvailability() {
        isSourceAvailabilityConfirmed = true
    }

    public mutating func recordStateChange(alertLevel: CompanionAlertLevel, at now: Date, immediate: Bool = false) {
        if immediate { urgentChangeAt = now }
        currentAlertLevel = alertLevel
        latestChangeAt = now
        if pendingChangeSince == nil {
            pendingChangeSince = now
        }
    }

    public func nextBuildDate() -> Date? {
        guard isSourceAvailabilityConfirmed,
              let due = [changeDueDate, heartbeatDueDate].compactMap({ $0 }).min()
        else {
            return nil
        }
        guard let retryNotBefore else {
            return due
        }
        return max(due, retryNotBefore)
    }

    public func isBuildDue(at now: Date) -> Bool {
        guard let next = nextBuildDate() else { return false }
        return next <= now
    }

    public func decision(forSignature signature: Data, at now: Date) -> CompanionPublishDecision {
        guard signature == lastPublishedSignature,
              let heartbeatDueDate,
              now < heartbeatDueDate
        else {
            return .publish
        }
        return .skipUnchanged
    }

    public mutating func recordSkip(builtAt: Date) {
        clearPendingChange(ifNotAfter: builtAt)
    }

    public mutating func recordSuccess(
        signature: Data,
        alertLevel: CompanionAlertLevel,
        builtAt: Date,
        at now: Date
    ) {
        lastPublishedAt = now
        lastPublishedSignature = signature
        lastPublishedAlertLevel = alertLevel
        retryNotBefore = nil
        consecutiveFailures = 0
        clearPendingChange(ifNotAfter: builtAt)
    }

    public mutating func recordFailure(retryAfter: TimeInterval?, at now: Date) {
        consecutiveFailures += 1
        lastPublishedSignature = nil
        let exponent = Double(min(consecutiveFailures - 1, 16))
        let backoff = min(Self.initialRetryDelay * pow(2, exponent), Self.maximumRetryDelay)
        let serverDelay = retryAfter.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
        retryNotBefore = now.addingTimeInterval(max(backoff, serverDelay))
        if pendingChangeSince == nil {
            pendingChangeSince = now
        }
    }

    private var changeDueDate: Date? {
        guard let pendingChangeSince else { return nil }
        if urgentChangeAt != nil || hasAlertEscalation || consecutiveFailures > 0 {
            return pendingChangeSince
        }
        return pendingChangeSince.addingTimeInterval(Self.debounceInterval)
    }

    private var heartbeatDueDate: Date? {
        lastPublishedAt?.addingTimeInterval(Self.heartbeatInterval)
    }

    private mutating func clearPendingChange(ifNotAfter builtAt: Date) {
        if let urgentChangeAt, urgentChangeAt <= builtAt { self.urgentChangeAt = nil }
        if let latestChangeAt, latestChangeAt > builtAt {
            pendingChangeSince = latestChangeAt
        } else {
            pendingChangeSince = nil
        }
    }
}

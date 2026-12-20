import Foundation

public enum LocalModelState: String, Codable, Equatable, Sendable {
    case off, starting, ready, idle, unavailable

    public var isEnabled: Bool {
        switch self {
        case .starting, .ready, .idle: true
        case .off, .unavailable: false
        }
    }
}

public enum LocalModelResult: String, Codable, Equatable, Sendable {
    case accepted, busy, unavailable, expired, offline
}

public struct LocalModelMetrics: Codable, Hashable, Sendable {
    public let requests: Int
    public let inputTokens: Int64
    public let outputTokens: Int64
    public let cacheReadTokens: Int64
    public let timedOutputTokens: Int64
    public let timedDurationMs: Int64

    public init(
        requests: Int = 0,
        inputTokens: Int64 = 0,
        outputTokens: Int64 = 0,
        cacheReadTokens: Int64 = 0,
        timedOutputTokens: Int64 = 0,
        timedDurationMs: Int64 = 0
    ) {
        self.requests = max(0, requests)
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.cacheReadTokens = min(max(0, cacheReadTokens), self.inputTokens)
        let hasTiming = timedOutputTokens > 0 && timedDurationMs > 0 && outputTokens > 0
        self.timedOutputTokens = hasTiming ? min(timedOutputTokens, outputTokens) : 0
        self.timedDurationMs = hasTiming ? timedDurationMs : 0
    }

    public var totalTokens: Int64 { SaturatingMath.add(inputTokens, outputTokens) }

    public var throughputTokensPerSec: Double? {
        guard timedDurationMs > 0, timedOutputTokens > 0 else { return nil }
        return Double(timedOutputTokens) * 1000 / Double(timedDurationMs)
    }

    public func adding(_ other: LocalModelMetrics) -> LocalModelMetrics {
        LocalModelMetrics(
            requests: SaturatingMath.addInt(requests, other.requests),
            inputTokens: SaturatingMath.add(inputTokens, other.inputTokens),
            outputTokens: SaturatingMath.add(outputTokens, other.outputTokens),
            cacheReadTokens: SaturatingMath.add(cacheReadTokens, other.cacheReadTokens),
            timedOutputTokens: SaturatingMath.add(timedOutputTokens, other.timedOutputTokens),
            timedDurationMs: SaturatingMath.add(timedDurationMs, other.timedDurationMs)
        )
    }

    var isValid: Bool {
        requests >= 0 && inputTokens >= 0 && outputTokens >= 0
            && cacheReadTokens >= 0 && cacheReadTokens <= inputTokens
            && timedOutputTokens >= 0 && timedOutputTokens <= outputTokens && timedDurationMs >= 0
            && (timedOutputTokens == 0) == (timedDurationMs == 0)
    }
}

public struct LocalModelSummary: Codable, Equatable, Sendable {
    public static let displayName = "Qwen4 35B"
    public let state: LocalModelState
    public let revision: UUID
    public let remoteControlEnabled: Bool
    public let acknowledgedID: UUID?
    public let result: LocalModelResult?
    public let today: LocalModelMetrics?
    private let sevenDays: LocalModelMetrics?
    private let thirtyDays: LocalModelMetrics?
    private let all: LocalModelMetrics?

    public init(
        state: LocalModelState,
        revision: UUID,
        remoteControlEnabled: Bool,
        acknowledgedID: UUID? = nil,
        result: LocalModelResult? = nil,
        usage: [CompanionUsageRange: LocalModelMetrics] = [:]
    ) {
        self.state = state
        self.revision = revision
        self.remoteControlEnabled = remoteControlEnabled
        self.acknowledgedID = acknowledgedID
        self.result = result
        self.today = usage[.today]
        self.sevenDays = usage[.sevenDays]
        self.thirtyDays = usage[.thirtyDays]
        self.all = usage[.all]
    }

    public func usage(for range: CompanionUsageRange) -> LocalModelMetrics? {
        switch range {
        case .today: today
        case .sevenDays: sevenDays
        case .thirtyDays: thirtyDays
        case .all: all
        }
    }

    var isValid: Bool {
        (acknowledgedID == nil) == (result == nil)
            && CompanionUsageRange.allCases.allSatisfy { usage(for: $0)?.isValid != false }
    }

    var watchProjection: Self {
        Self(
            state: state, revision: revision, remoteControlEnabled: remoteControlEnabled,
            acknowledgedID: acknowledgedID, result: result, usage: today.map { [.today: $0] } ?? [:]
        )
    }
}

public struct LocalModelCommand: Codable, Sendable, Equatable {
    public static let lifetime: TimeInterval = 60
    public static let maximumBytes = 512
    public let id: UUID
    public let revision: UUID
    public let enabled: Bool
    public let issuedAt: Date

    public init(revision: UUID, enabled: Bool, now: Date = Date()) {
        id = UUID()
        self.revision = revision
        self.enabled = enabled
        issuedAt = now
    }

    public func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(issuedAt)
        return age >= -5 && age < Self.lifetime
    }

    public func matches(_ model: LocalModelSummary?, at now: Date) -> Bool {
        guard let model, model.remoteControlEnabled, model.state != .unavailable, model.state != .starting,
              model.revision == revision, model.acknowledgedID != id else { return false }
        return isFresh(at: now)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximumBytes,
              let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(fields.keys) == ["id", "revision", "enabled", "issuedAt"],
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.issuedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw CompanionSnapshotError.invalidContent(field: "localModelCommand")
        }
        return value
    }
}

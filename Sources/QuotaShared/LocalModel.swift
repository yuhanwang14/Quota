import Foundation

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
}

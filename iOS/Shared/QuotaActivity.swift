#if os(iOS)
import ActivityKit
import AppIntents
import Foundation
import QuotaShared

struct QuotaActivity: ActivityAttributes, Sendable {
    let example: Bool

    struct ContentState: Codable, Hashable, Sendable {
        let generatedAt: Date
        let claude: Double?
        let gpt: Double?
        let gemini: Double?
        let tokens: Int64?
        let requests: Int?

        init(_ snapshot: CompanionSnapshot, at now: Date) {
            generatedAt = snapshot.generatedAt
            claude = snapshot.ring(for: .claude)?.remainingFraction
            gpt = snapshot.ring(for: .gpt)?.remainingFraction
            gemini = snapshot.ring(for: .gemini)?.remainingFraction
            let today = snapshot.currentDay(at: now)
            tokens = today?.totalTokens
            requests = today?.requests
        }

        func remaining(_ family: CompanionModelFamily) -> Double? {
            switch family {
            case .claude: claude
            case .gpt: gpt
            case .gemini: gemini
            case .other: nil
            }
        }
    }

    static func content(_ snapshot: CompanionSnapshot, at now: Date = Date()) -> ActivityContent<ContentState> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .gmt
        let nextDay = calendar.dateInterval(of: .day, for: now)?.end
        let oldest = [snapshot.generatedAt, snapshot.quotaUpdatedAt, snapshot.usageUpdatedAt].compactMap { $0 }.min() ?? now
        let stale = oldest.addingTimeInterval(CompanionSnapshot.staleAge)
        return ActivityContent(state: ContentState(snapshot, at: now), staleDate: min(stale, nextDay ?? stale))
    }
}

struct StopQuotaActivity: LiveActivityIntent {
    static let title: LocalizedStringResource = "结束额度实时活动"

    func perform() async throws -> some IntentResult {
        for activity in Activity<QuotaActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
#endif

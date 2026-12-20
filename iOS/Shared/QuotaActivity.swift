#if os(iOS)
import ActivityKit
import AppIntents
import Foundation
import QuotaShared

struct QuotaActivity: ActivityAttributes, Sendable {
    let example: Bool

    struct ContentState: Codable, Hashable, Sendable {
        let generatedAt: Date
        let updatedAt: Date?
        let claude: Double?
        let gpt: Double?
        let gemini: Double?
        let tokens: Int64?
        let requests: Int?
        let claudeFiveHour: Double?
        let claudeWeekly: Double?
        let gptFiveHour: Double?
        let gptWeekly: Double?
        let geminiFiveHour: Double?
        let geminiWeekly: Double?

        init(_ snapshot: CompanionSnapshot, at now: Date) {
            generatedAt = snapshot.generatedAt
            updatedAt = [snapshot.generatedAt, snapshot.quotaUpdatedAt, snapshot.usageUpdatedAt].compactMap { $0 }.min()
            let claudeRing = snapshot.ring(for: .claude)
            let gptRing = snapshot.ring(for: .gpt)
            let geminiRing = snapshot.ring(for: .gemini)
            claude = claudeRing?.remainingFraction
            gpt = gptRing?.remainingFraction
            gemini = geminiRing?.remainingFraction
            let claudeDual = claudeRing?.dualLayerRemaining
            let gptDual = gptRing?.dualLayerRemaining
            let geminiDual = geminiRing?.dualLayerRemaining
            claudeFiveHour = claudeDual?.fiveHour
            claudeWeekly = claudeDual?.weekly
            gptFiveHour = gptDual?.fiveHour
            gptWeekly = gptDual?.weekly
            geminiFiveHour = geminiDual?.fiveHour
            geminiWeekly = geminiDual?.weekly
            let today = snapshot.currentDay(at: now)
            tokens = today?.totalTokens
            requests = today?.requests
        }

        func remaining(_ family: CompanionModelFamily) -> Double? {
            switch family {
            case .claude: claude
            case .gpt: gpt
            case .gemini: gemini
            case .other, .qwen, .glm, .kimi, .minimax, .grok: nil
            }
        }

        func dualLayerRemaining(_ family: CompanionModelFamily) -> (fiveHour: Double, weekly: Double)? {
            switch family {
            case .claude:
                guard let claudeFiveHour, let claudeWeekly else { return nil }
                return (claudeFiveHour, claudeWeekly)
            case .gpt:
                guard let gptFiveHour, let gptWeekly else { return nil }
                return (gptFiveHour, gptWeekly)
            case .gemini:
                guard let geminiFiveHour, let geminiWeekly else { return nil }
                return (geminiFiveHour, geminiWeekly)
            case .other, .qwen, .glm, .kimi, .minimax, .grok:
                return nil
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
    static let title: LocalizedStringResource = LocalizedStringResource("intent.stop_activity.title", table: "Shared")

    func perform() async throws -> some IntentResult {
        for activity in Activity<QuotaActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
#endif

import Foundation
import QuotaDesign
import QuotaShared

struct RankedWindow: Identifiable {
    let group: CompanionProviderGroup
    let account: CompanionAccount
    let window: CompanionWindow
    let remainingFraction: Double

    var id: String { "\(group.rawValue)/\(account.id)/\(window.label)" }
}

extension CompanionSnapshot {
    static let staleAge: TimeInterval = 30 * 60

    func ring(for family: CompanionModelFamily) -> CompanionRing? {
        rings.first { $0.family == family }
    }

    var lowestRing: CompanionRing? {
        CompanionModelFamily.ringFamilies
            .compactMap { ring(for: $0) }
            .min { $0.remainingFraction < $1.remainingFraction }
    }

    func lowestWindows(limit: Int) -> [RankedWindow] {
        let ranked = groups.flatMap { group in
            group.accounts.flatMap { account in
                account.windows.compactMap { window -> RankedWindow? in
                    guard !window.isDisabled, let remainingFraction = window.remainingFraction else {
                        return nil
                    }
                    return RankedWindow(group: group.group, account: account, window: window, remainingFraction: remainingFraction)
                }
            }
        }
        return Array(ranked.sorted { $0.remainingFraction < $1.remainingFraction }.prefix(limit))
    }

    var staleAt: Date {
        generatedAt.addingTimeInterval(Self.staleAge)
    }

    func isStale(now: Date) -> Bool {
        now >= staleAt
    }

    func freshnessText(now: Date) -> String {
        if now.timeIntervalSince(generatedAt) < 60 {
            return "刚刚更新"
        }
        return "更新于 \(MetricFormatters.formatRelativeAge(since: generatedAt, now: now))"
    }
}

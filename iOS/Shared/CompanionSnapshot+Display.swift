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
                    guard account.status == .normal, window.isDisplayOnly != true, !window.isDisabled,
                          window.value == nil, let remainingFraction = window.remainingFraction,
                          remainingFraction.isFinite else {
                        return nil
                    }
                    return RankedWindow(group: group.group, account: account, window: window, remainingFraction: remainingFraction)
                }
            }
        }
        return Array(ranked.sorted { $0.remainingFraction < $1.remainingFraction }.prefix(limit))
    }
}

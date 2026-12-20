import Foundation
import Testing
@testable import QuotaCore

@Suite("OpenCodex USD credit normalization")
struct OcxCreditNormalizationTests {
    private func account(_ quota: String) throws -> QuotaAccount {
        let json = """
        {"accounts":[{"provider":"a6api","id":"fixture","active":true,"quota":{\(quota)}}]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        return try #require(accounts.first)
    }

    @Test(arguments: [
        "null",
        "{}",
        #"{"remaining":0.4}"#,
        #"{"remaining":0.4,"limit":0,"percent":0}"#,
        #"{"limit":10,"percent":96}"#,
        #"{"used":9.6,"limit":10,"remaining":0.4,"percent":96}"#
    ])
    func cappedCreditsRetainOneBalanceAndOneActivePercentage(_ structured: String) throws {
        let row = try account("""
        "creditsUsd":\(structured),
        "customWindows":[{"label":"API credits ($0.40 of $10.00 remaining)","percent":96}]
        """)
        let windows = row.primaryWindows
        #expect(windows.count == 2)
        #expect(Set(windows.map(\.id)).count == 2)
        #expect(windows.map(\.metric).contains(.balance(
            displayAmount: "$0.40", isZero: false, currency: "USD", amount: 0.4, grantedAmount: nil
        )))
        #expect(windows.compactMap(\.metric.usedFraction) == [0.96])
        let remaining = try #require(row.bottleneckRemainingFraction)
        #expect(abs(remaining - 0.04) < 1e-12)
        #expect(!row.isBalanceOrUnlimitedOrDisabledOnly)
        #expect(row.secondaryWindows.isEmpty)
    }

    @Test func malformedPercentageKeepsStructuredZeroAndCustomReset() throws {
        let row = try account("""
        "creditsUsd":{"remaining":0,"limit":10,"percent":"invalid","expiresAt":1700000000000},
        "customWindows":[{"label":"API credits ($0.40 of $10.00 remaining)","percent":96,"resetAt":1700100000000}],
        "displayWindows":[{"label":"API credits ($0.50 of $10.00 remaining)","percent":95}]
        """)
        #expect(row.primaryWindows.count == 2)
        let balance = try #require(row.primaryWindows.first { $0.kind == .balance })
        #expect(balance.metric == .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil))
        #expect(balance.isExpiry)
        #expect(balance.resetAt == Date(timeIntervalSince1970: 1_700_000_000))
        let usage = try #require(row.primaryWindows.first { $0.metric.usedFraction != nil })
        #expect(usage.metric == .utilization(usedFraction: 0.96))
        #expect(!usage.isExpiry)
        #expect(usage.resetAt == Date(timeIntervalSince1970: 1_700_100_000))
        #expect(row.secondaryWindows.isEmpty)
    }

    @Test func malformedBalanceKeepsStructuredZeroUsage() throws {
        let row = try account("""
        "creditsUsd":{"remaining":false,"limit":10,"percent":0},
        "customWindows":[{"label":"API credits ($0.40 of $10.00 remaining)","percent":96}]
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .utilization(usedFraction: 0),
            .balance(displayAmount: "$0.40", isZero: false, currency: "USD", amount: 0.4, grantedAmount: nil)
        ])
        #expect(row.bottleneckRemainingFraction == 1)
    }

    @Test func balanceDoesNotMaskUnlimitedAccessOrIndependentWallets() throws {
        let row = try account("""
        "creditsUsd":{"remaining":0.4},
        "customWindows":[{"label":"Unlimited API credits","percent":0},{"label":"API balance (¥5.00)"}],
        "displayWindows":[{"label":"UNLIMITED API CREDITS"}]
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "$0.40", isZero: false, currency: "USD", amount: 0.4, grantedAmount: nil),
            .unlimited(label: "Unlimited API credits"),
            .balance(displayAmount: "¥5.00", isZero: false, currency: "CNY", amount: 5, grantedAmount: nil)
        ])
        #expect(row.bottleneckRemainingFraction == nil)
        #expect(row.secondaryWindows.isEmpty)
    }

    @Test(arguments: [
        #""creditsUsd":{"remaining":0.4}"#,
        #""customWindows":[{"label":"API credits ($0.40 of $10.00 remaining)"}]"#
    ])
    func displayFallbackNeverBecomesAnActiveReading(_ balance: String) throws {
        let row = try account("""
        \(balance),
        "displayWindows":[{"label":"API credits ($0.40 of $10.00 remaining)","percent":96}]
        """)
        #expect(row.primaryWindows.map(\.kind) == [.balance])
        #expect(row.secondaryWindows.map(\.metric) == [.utilization(usedFraction: 0.96)])
        #expect(row.secondaryWindows.first?.isDisplayOnly == true)
        #expect(row.bottleneckRemainingFraction == nil)
    }
}

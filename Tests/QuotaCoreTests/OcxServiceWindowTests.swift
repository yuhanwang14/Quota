import Foundation
import Testing
@testable import QuotaCore

@Suite("OpenCodex service windows")
struct OcxServiceWindowTests {
    private func account(_ provider: String, _ quota: String) throws -> QuotaAccount {
        let json = """
        {"accounts":[{"provider":"\(provider)","id":"fixture","quota":{\(quota)}}]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        return try #require(accounts.first)
    }

    @Test func shortWindowUsesDeclaredDuration() throws {
        let codex = try account("openai", """
        "shortPercent":0,"shortWindowSeconds":18000,"shortResetAt":1700000000000,"weeklyPercent":50
        """)
        #expect(codex.primaryWindows.map(\.kind) == [.fiveHour, .weekly])
        #expect(codex.primaryWindows.first?.metric.usedFraction == 0)
        #expect(codex.primaryWindows.first?.resetAt == Date(timeIntervalSince1970: 1_700_000_000))

        let burst = try account("openai", #""shortPercent":25,"shortWindowSeconds":5400"#)
        #expect(burst.primaryWindows.first?.kind == .custom)
        #expect(burst.primaryWindows.first?.label == "90m")
        #expect(burst.bottleneckRemainingFraction == 0.75)
        let overlap = try account("openai", #""shortPercent":80,"shortWindowSeconds":18000,"fiveHourPercent":0"#)
        #expect(overlap.primaryWindows.map(\.metric) == [.utilization(usedFraction: 0)])
    }

    @Test func structuredCreditsTakePrecedenceOverRepeatedLabels() throws {
        let row = try account("a6api", """
        "creditsUsd":{"used":7.5,"limit":10,"remaining":2.5,"percent":75,"expiresAt":1700000000000},
        "customWindows":[{"label":"API credits ($2.50 of $10.00 remaining)","percent":75}]
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .utilization(usedFraction: 0.75),
            .balance(displayAmount: "$2.50", isZero: false, currency: "USD", amount: 2.5, grantedAmount: nil)
        ])
        #expect(row.primaryWindows.last?.resetAt == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(row.primaryWindows.allSatisfy { $0.isExpiry })
        #expect(row.secondaryWindows.isEmpty)

        let unlimited = try account("a6api", """
        "creditsUsd":{"used":0,"limit":0,"remaining":0,"percent":0,"unlimited":true},
        "customWindows":[{"label":"Unlimited API credits","percent":0}]
        """)
        #expect(unlimited.primaryWindows.map(\.metric) == [.unlimited(label: "Unlimited API credits")])
        #expect(unlimited.primaryWindows.first?.isExpiry == false)
        #expect(unlimited.secondaryWindows.isEmpty)
    }

    @Test func creditExpiryIsDistinctFromQuotaReset() throws {
        let row = try account("a6api", """
        "weeklyPercent":40,"weeklyResetAt":1700000000000,
        "creditsUsd":{"unlimited":true,"expiresAt":1700000000000}
        """)
        #expect(row.primaryWindows.first?.isExpiry == false)
        #expect(row.secondaryWindows.first?.isExpiry == true)
        #expect(row.secondaryWindows.first?.resetAt == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func zeroBalanceIsDifferentFromZeroUsage() throws {
        let empty = try account("command-code", #""creditsUsd":{"used":0,"limit":0,"remaining":0,"percent":0}"#)
        #expect(empty.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil)
        ])
        #expect(!empty.quotaUnavailable)
        let full = try account("commandcode", #""creditsUsd":{"used":0,"limit":10,"remaining":10,"percent":0}"#)
        #expect(full.bottleneckRemainingFraction == 1)
        let unknown = try account("commandcode", #""creditsUsd":{}"#)
        #expect(unknown.quotaUnavailable)
        #expect(unknown.primaryWindows.isEmpty)
    }

    @Test func includedCreditsStaySeparateFromSharedUsage() throws {
        let row = try account("ollama-cloud", """
        "weeklyPercent":25,"creditsUsd":{"used":10,"limit":10,"remaining":0,"percent":100}
        """)
        #expect(row.bottleneckRemainingFraction == 0.75)
        #expect(row.secondaryWindows.map(\.metric) == [
            .utilization(usedFraction: 1),
            .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil)
        ])
    }

    @Test func workBuddyUsesReportedRemainingAndOnlyKnownGroups() throws {
        let row = try account("workbuddy-ai", """
        "workbuddyCredits":{"total":20,"used":7,"frozen":2.5,"remaining":10.5,"groups":[
          {"kind":"plan_base","total":10,"used":7,"frozen":2.5,"remaining":0.5},
          {"kind":"addon","total":10,"used":0,"frozen":0,"remaining":10},
          {"kind":"private-package","remaining":100}
        ]}
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "10.5", isZero: false, currency: "credits", amount: 10.5, grantedAmount: nil)
        ])
        #expect(row.secondaryWindows.map(\.label) == ["Plan", "Add-on"])
        #expect(row.bottleneckRemainingFraction == nil)
        #expect(!row.quotaUnavailable)
    }

    @Test func kiroKeepsPooledPercentageAndPlanBalanceSeparate() throws {
        let row = try account("kiro", """
        "monthlyPercent":80,"kiroCreditsUsed":100,"kiroCreditsLimit":100,
        "customWindows":[{"label":"Bonus credits","percent":0}]
        """)
        #expect(row.primaryWindows.map(\.metric) == [.utilization(usedFraction: 0.8)])
        #expect(row.secondaryWindows.map(\.metric) == [
            .balance(displayAmount: "0", isZero: true, currency: "credits", amount: 0, grantedAmount: nil),
            .utilization(usedFraction: 0)
        ])
    }

    @Test func walletComponentsAreNeverConcatenated() throws {
        let deepseek = try account("deepseek", """
        "customWindows":[{"label":"API balance (¥13.50 total, ¥2.25 granted)","percent":0}]
        """)
        #expect(deepseek.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "¥13.50", isZero: false, currency: "CNY", amount: 13.5, grantedAmount: 2.25)
        ])
        let moonshot = try account("moonshot", """
        "customWindows":[{"label":"Balance ($4.50 USD available, $1.25 voucher)","percent":0}]
        """)
        #expect(moonshot.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "$4.50", isZero: false, currency: "USD", amount: 4.5, grantedAmount: 1.25)
        ])
        #expect(moonshot.bottleneckRemainingFraction == nil)
    }

    @Test func veniceDoesNotApplyDiemUsageToTheDollarWallet() throws {
        let row = try account("venice", """
        "customWindows":[{"label":"DIEM balance (4.00)","percent":75},{"label":"USD balance ($0.00)","percent":0}]
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "4.00", isZero: false, currency: "credits", amount: 4, grantedAmount: nil),
            .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil)
        ])
        #expect(row.secondaryWindows.map(\.metric) == [.utilization(usedFraction: 0.75)])
        #expect(row.bottleneckRemainingFraction == nil)
    }

    @Test func legacyWalletLabelsNeverTurnPlaceholderZerosIntoFullQuota() throws {
        let row = try account("deepseek", """
        "customWindows":[
          {"label":"API Balance ($0.00)","percent":0},
          {"label":"API BALANCE (unknown)","percent":0},
          {"label":"Prepaid Balance","percent":0}
        ]
        """)
        #expect(row.primaryWindows.map(\.metric) == [
            .balance(displayAmount: "$0.00", isZero: true, currency: "USD", amount: 0, grantedAmount: nil),
            .unavailable, .unavailable
        ])
        #expect(row.bottleneckRemainingFraction == nil)
    }

    @Test func percentageOnlyAndCappedCreditWindows() throws {
        let prepaid = try account("neuralwatt", #""customWindows":[{"label":"Prepaid credits","percent":0}]"#)
        #expect(prepaid.primaryWindows.map(\.metric) == [.utilization(usedFraction: 0)])
        let capped = try account("openrouter", """
        "customWindows":[{"label":"API credits ($3.00 of $12.00 remaining)","percent":75}]
        """)
        #expect(capped.primaryWindows.map(\.metric) == [
            .utilization(usedFraction: 0.75),
            .balance(displayAmount: "$3.00", isZero: false, currency: "USD", amount: 3, grantedAmount: nil)
        ])
        #expect(Set(capped.primaryWindows.map(\.id)).count == 2)
    }

    @Test func modelAndDisplayOnlyWindowsNeverBecomeShared() throws {
        let row = try account("anthropic", """
        "customWindows":[{"scope":"model","label":"  Fable  ","percent":75,"weeklyAllowancePercent":50}],
        "displayWindows":[{"scope":"model","label":"Opus","percent":0,"weeklyAllowancePercent":25}]
        """)
        #expect(row.primaryWindows.isEmpty)
        #expect(row.secondaryWindows.map(\.kind) == [.modelScoped, .modelScoped])
        #expect(row.secondaryWindows.map(\.label) == ["Fable", "Opus"])
        #expect(row.secondaryWindows.compactMap(\.weeklyAllowanceFraction) == [0.5, 0.25])
        #expect(!row.quotaUnavailable)

        let cursor = try account("cursor", """
        "customWindows":[{"label":"First-party models","percent":100},{"label":"API usage","percent":10}]
        """)
        #expect(cursor.primaryWindows.isEmpty)
        #expect(cursor.secondaryWindows.count == 2)
        #expect(cursor.bottleneckRemainingFraction == nil)
    }

    @Test func customReadingsWinOverDisplayOnlyDuplicates() throws {
        let row = try account("anthropic", """
        "customWindows":[{"label":" Fable ","scope":"model","percent":25}],
        "displayWindows":[
          {"label":"Fable","scope":"model","percent":100},
          {"label":"Opus","scope":"model","percent":0},
          {"percent":50}
        ]
        """)
        #expect(row.secondaryWindows.map(\.label) == ["Fable", "Opus", "subwindow-3"])
        #expect(row.secondaryWindows.map(\.isDisplayOnly) == [false, true, true])
        #expect(row.secondaryWindows.first?.metric == .utilization(usedFraction: 0.25))
    }

    @Test func rejectionWithoutAReadingDoesNotInventExhaustion() throws {
        let row = try account("anthropic", """
        "customWindows":[
          {"label":"Fable","scope":"model","rejected":true,"percent":100},
          {"label":"Opus","scope":"model","rejected":true},
          {"label":"Sonnet","scope":"model","rejected":true,"percent":35},
          {"label":"Measured","scope":"model","percent":100}
        ]
        """)
        #expect(row.secondaryWindows.map(\.metric) == [
            .disabled(reason: nil), .disabled(reason: nil),
            .utilization(usedFraction: 0.35), .utilization(usedFraction: 1)
        ])
    }

    @Test func displayDescriptionsAreSanitizedWithoutCopyingIdentifiers() throws {
        let row = try account("google-antigravity", """
        "customWindows":[
          {"label":"Argon","modelId":"private-model","sourceId":"private-source","percent":25},
          {"label":"private-model · tier","modelId":"private-model","percent":50}
        ],
        "displayWindows":[{"label":"Opus","displayLabel":"Usage for reader@example.invalid","percent":10}]
        """)
        #expect(row.secondaryWindows.first?.label == "Argon")
        #expect(row.secondaryWindows.first?.kind == .modelScoped)
        #expect(row.secondaryWindows.last?.humanDescription?.contains("Usage for") == true)
        let encoded = String(decoding: try JSONEncoder().encode(row), as: UTF8.self)
        #expect(!encoded.contains("private-"))
        #expect(!encoded.contains("@"))

        let budget = try account("mistral", """
        "customWindows":[{"label":"API budget","displayLabel":"API budget (USD 1.00 of USD 5.00 used)","percent":20}]
        """)
        #expect(budget.secondaryWindows.first?.label == "API budget")
        #expect(budget.secondaryWindows.first?.humanDescription == "API budget (USD 1.00 of USD 5.00 used)")
    }

    @Test func malformedExtrasCannotEraseValidSharedWindows() throws {
        let row = try account("opencode-go", """
        "fiveHourPercent":0,"weeklyPercent":25,"monthlyPercent":50,"creditsUsd":{"remaining":"invalid"},
        "customWindows":[null,{"label":"bad","percent":"invalid"}]
        """)
        #expect(row.primaryWindows.map(\.kind) == [.fiveHour, .weekly, .monthly])
        #expect(row.secondaryWindows.isEmpty)
    }

    @Test func apiAccountTagsDoNotExposeIDPrefixes() throws {
        let json = """
        {"accounts":[
          {"provider":"opencode-go","type":"api-key","id":"prefix-one"},
          {"provider":"opencode-go","type":"api-key","id":"prefix-two"},
          {"provider":"cursor","type":"oauth","id":"abcdef1"},
          {"provider":"cursor","type":"oauth","id":"1234562"}
        ]}
        """
        let rows = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        try #require(rows.count == 4)
        let tag = TextSanitizer.providerAccountTag(provider: rows[0].provider, id: "prefix-one")
        #expect(rows[0].displayName.hasSuffix(" #\(tag)"))
        #expect(rows[0].displayName != rows[1].displayName)
        #expect(rows[0].disambiguator == nil)
        #expect(rows[2].disambiguator == "abcdef")
        #expect(rows[3].disambiguator == "123456")
    }
}

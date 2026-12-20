import Foundation
import Testing
@testable import QuotaCore

@Suite("Normalization & Mapping")
struct NormalizationTests {
    @Test("ocx 9 accounts mapping, timestamps, disambiguation, and credential redaction")
    func ocxQuotaMapping() throws {
        let data = try FixtureLoader.loadData("ocx-account-list-quota.json")
        let accounts = try OcxQuotaMapper.map(jsonData: data)

        #expect(accounts.count == 9)

        let codexMain = try #require(accounts.first { $0.id == "ocx:openai:__main__" })
        #expect(codexMain.accountKind == .codexNative)
        #expect(codexMain.slotKind == .native)
        #expect(codexMain.localizedSlotTag(locale: Locale(identifier: "zh-Hans")) == "原生")
        #expect(codexMain.localizedSlotTag(locale: Locale(identifier: "en")) == "Native")
        #expect(codexMain.displayName == "a***1")
        #expect(codexMain.disambiguator == nil)
        #expect(codexMain.autoSwitchUsedThreshold == 0.80)
        #expect(codexMain.upstreamUpdatedAt == nil)
        #expect(codexMain.primaryWindows.count == 1)
        #expect(codexMain.primaryWindows[0].kind == .weekly)
        #expect(codexMain.primaryWindows[0].metric.usedFraction == 0.42)
        #expect(codexMain.primaryWindows[0].resetAt == Date(timeIntervalSince1970: 1_700_500_000))

        let codexDemoPool = try #require(accounts.first { $0.id == "ocx:openai:chatgpt-1" })
        #expect(codexDemoPool.accountKind == .codexPool)
        #expect(codexDemoPool.slotKind == .pool)
        #expect(codexDemoPool.localizedSlotTag(locale: Locale(identifier: "zh-Hans")) == "池")
        #expect(codexDemoPool.localizedSlotTag(locale: Locale(identifier: "en")) == "Pool")
        #expect(codexDemoPool.isActive == true)
        #expect(codexDemoPool.displayName == "b***2")
        #expect(codexDemoPool.disambiguator == nil)
        #expect(abs((codexDemoPool.bottleneckRemainingFraction ?? 0) - 0.85) < 1e-9)

        let codexPoolProlite = try #require(accounts.first { $0.id == "ocx:openai:chatgpt-2" })
        #expect(codexPoolProlite.displayName == "c***3")
        #expect(codexPoolProlite.disambiguator == nil)
        #expect(codexPoolProlite.slotKind == .pool)
        #expect(codexPoolProlite.localizedSlotTag(locale: Locale(identifier: "zh-Hans")) == "池")
        #expect(codexPoolProlite.localizedSlotTag(locale: Locale(identifier: "en")) == "Pool")

        let anthropic1 = try #require(accounts.first { $0.provider == .anthropic })
        #expect(anthropic1.slotKind == .slot(1))
        #expect(anthropic1.localizedSlotTag(locale: Locale(identifier: "zh-Hans")) == "槽1")
        #expect(anthropic1.localizedSlotTag(locale: Locale(identifier: "en")) == "Slot 1")
        #expect(anthropic1.displayName == "d***4")
        #expect(anthropic1.upstreamUpdatedAt == Date(timeIntervalSince1970: 1_700_000_000.123))
        let fiveHour = try #require(anthropic1.primaryWindows.first { $0.kind == .fiveHour })
        #expect(fiveHour.metric.usedFraction == 0.12)
        #expect(fiveHour.resetAt == Date(timeIntervalSince1970: 1_700_018_000.0))
        let weekly = try #require(anthropic1.primaryWindows.first { $0.kind == .weekly })
        #expect(weekly.metric.usedFraction == 0.34)
        #expect(weekly.resetAt == Date(timeIntervalSince1970: 1_700_400_000.0))
        let fable = try #require(anthropic1.secondaryWindows.first { $0.label == "Fable" })
        #expect(fable.kind == .modelScoped)
        #expect(fable.weeklyAllowanceFraction == 0.50)
        #expect(fable.metric == .utilization(usedFraction: 0.0))

        let raven = try #require(accounts.first { $0.plan == "default_raven" })
        #expect(raven.slotKind == .slot(2))
        #expect(raven.localizedSlotTag(locale: Locale(identifier: "zh-Hans")) == "槽2")
        let raven5h = try #require(raven.primaryWindows.first { $0.kind == .fiveHour })
        #expect(raven5h.resetAt == nil)

        let cursor = try #require(accounts.first { $0.provider == .cursor })
        let monthly = try #require(cursor.primaryWindows.first { $0.kind == .monthly })
        let monthlyUsed = try #require(monthly.metric.usedFraction)
        #expect(abs(monthlyUsed - 0.72345) < 1e-9)
        #expect(cursor.secondaryWindows.count == 2)
        #expect(cursor.secondaryWindows[0].label == "First-party models")
        #expect(cursor.secondaryWindows[1].label == "API usage")

        let deepseek = try #require(accounts.first { $0.provider == .deepseek })
        #expect(deepseek.accountKind == .apiKey)
        #expect(deepseek.displayName == "DeepSeek API")
        #expect(deepseek.isBalanceOrUnlimitedOnly == true)
        #expect(deepseek.bottleneckRemainingFraction == nil)
        #expect(deepseek.primaryWindows.first?.metric == .balance(
            displayAmount: "$0.00",
            isZero: true,
            currency: "USD",
            amount: 0.0,
            grantedAmount: nil
        ))

        let zai = try #require(accounts.first { $0.provider == .zai })
        #expect(zai.accountKind == .apiKey)
        #expect(zai.displayName == "Z.ai API")
        let encoded = String(data: try JSONEncoder().encode(accounts), encoding: .utf8) ?? ""
        #expect(!encoded.contains("sk-"))
        #expect(!encoded.contains("0****0000"))
        #expect(!encoded.contains("@example.com"))
    }

    @Test("ocx multi-key disambiguation, unlimited metric, and lossy single-account fault tolerance")
    func ocxEdgeCases() throws {
        let json = """
        {
          "accounts": [
            {
              "provider": "deepseek",
              "type": "api-key",
              "id": "1111aaaa",
              "label": "sk-secret1",
              "masked": "sk-secret1",
              "active": true,
              "quota": { "customWindows": [{ "label": "Unlimited API credits", "percent": 0 }] }
            },
            {
              "provider": "deepseek",
              "type": "api-key",
              "id": "2222bbbb",
              "label": "sk-secret2",
              "masked": "sk-secret2",
              "active": false,
              "quota": { "customWindows": [{ "label": "Prepaid balance ($12.50)", "percent": 0 }] }
            },
            {
              "provider": "future-vendor",
              "type": "oauth",
              "id": "fv1",
              "label": "alice.smith@example.com",
              "active": true,
              "quota": { "fiveHourPercent": 105 }
            },
            {
              "provider": 12345,
              "id": "broken"
            }
          ]
        }
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        #expect(accounts.count == 3)
        #expect(accounts[0].displayName == "DeepSeek API #" + TextSanitizer.providerAccountTag(provider: .deepseek, id: "1111aaaa"))
        #expect(accounts[0].displayName != accounts[1].displayName)
        #expect(accounts[0].primaryWindows.first?.metric == .unlimited(label: "Unlimited API credits"))
        #expect(accounts[0].isBalanceOrUnlimitedOnly == true)

        #expect(accounts[1].displayName == "DeepSeek API #" + TextSanitizer.providerAccountTag(provider: .deepseek, id: "2222bbbb"))
        #expect(accounts[1].primaryWindows.first?.metric == .balance(
            displayAmount: "$12.50",
            isZero: false,
            currency: "USD",
            amount: 12.5,
            grantedAmount: nil
        ))

        #expect(accounts[2].provider == ProviderID(rawValue: "future-vendor"))
        #expect(accounts[2].displayName == "a***h")
        #expect(accounts[2].primaryWindows.first?.metric.rawUsedFraction == 1.05)
        #expect(accounts[2].primaryWindows.first?.metric.usedFraction == 1.0)
    }

    @Test("agy quota mapping for Gemini and disabled Claude/GPT")
    func agyQuotaMapping() throws {
        let data = try FixtureLoader.loadData("agy-usage.json")
        let accounts = try AgyQuotaMapper.map(jsonData: data)

        #expect(accounts.count == 2)

        let gemini = try #require(accounts.first { $0.id == "agy:Gemini Models" })
        #expect(gemini.displayName == "agy")
        #expect(gemini.disambiguator == "Gemini")
        #expect(gemini.primaryWindows.count == 2)
        let gemini5h = gemini.primaryWindows[0]
        let geminiWeekly = gemini.primaryWindows[1]
        #expect(gemini5h.kind == .fiveHour)
        #expect(geminiWeekly.kind == .weekly)
        #expect(abs((gemini5h.metric.remainingFraction ?? 0) - 0.25) < 1e-6)
        #expect(abs((geminiWeekly.metric.remainingFraction ?? 0) - 0.75) < 1e-6)
        #expect(gemini5h.resetAt != nil)
        #expect(geminiWeekly.resetAt != nil)

        let claudeGpt = try #require(accounts.first { $0.id == "agy:Claude and GPT models" })
        #expect(claudeGpt.displayName == "agy")
        #expect(claudeGpt.poolKind == .claudeAndGPT)
        #expect(claudeGpt.localizedDisambiguator(locale: Locale(identifier: "zh-Hans")) == "Claude 与 GPT")
        #expect(claudeGpt.localizedDisambiguator(locale: Locale(identifier: "en")) == "Claude & GPT")
        let cg5h = try #require(claudeGpt.primaryWindows.first { $0.kind == .fiveHour })
        let cgWeekly = try #require(claudeGpt.primaryWindows.first { $0.kind == .weekly })
        if case .disabled = cg5h.metric {
        } else {
            Issue.record("Expected 3p-5h to map to .disabled")
        }
        #expect(cg5h.metric.remainingFraction == nil)
        #expect(cgWeekly.metric.remainingFraction == 0.0)
    }

    @Test("ocx usage decoding for today, 7d, all, optional cost, and pre-070 exclusive rows")
    func ocxUsageDecoding() throws {
        let today = try OcxUsageMapper.map(jsonData: try FixtureLoader.loadData("ocx-usage-today.json"), expectedRange: .today)
        #expect(today.summary.requests == 10)
        #expect(today.summary.totalTokens == 7_000)
        #expect(today.hasLowCoverage == true)
        #expect(today.mayBeTruncated == false)
        #expect(abs((today.summary.cacheHitRate ?? 0) - (2_500.0 / 4_000.0)) < 1e-9)

        let contextHistory = try #require(today.models.first { $0.model == "context_history" })
        #expect(contextHistory.isUnclassified == true)
        #expect(contextHistory.estimatedCostUsd == nil)

        let luna = try #require(today.models.first { $0.model == "gpt-6-luna" })
        #expect(luna.cacheHitRate == nil)
        #expect(luna.estimatedCostUsd != nil)

        let sevenDays = try OcxUsageMapper.map(jsonData: try FixtureLoader.loadData("ocx-usage-7d.json"), expectedRange: .sevenDays)
        #expect(sevenDays.range == .sevenDays)
        #expect(sevenDays.days.count == 7)
        #expect(sevenDays.summary.requests == 21)

        let allReport = try OcxUsageMapper.map(jsonData: try FixtureLoader.loadData("ocx-usage-all.json"), expectedRange: .all)
        #expect(allReport.summary.requests == 77)
        #expect(allReport.summary.totalTokens == 4_870_000)
        #expect(allReport.days.count == 12)
        #expect(allReport.providers.count == 8)
        #expect(allReport.days.first?.date == "2026-10-15")

        let pre070 = UsageModelRow(
            provider: .anthropic,
            model: "legacy-claude",
            requests: 1,
            inputTokens: 1_000,
            outputTokens: 500,
            cacheReadInputTokens: 9_000,
            cacheCreationInputTokens: 500,
            totalTokens: 11_000
        )
        #expect(pre070.nonCachedInputTokens == 1_000)
        #expect(pre070.nonCachedTotalTokens == 1_500)
        #expect(pre070.cacheHitRate == nil)
    }

    @Test("TextSanitizer and mapper redaction cover accountLogLabel, health, descriptions, raw IDs, and CLI errors")
    func sanitizationAcrossModelsAndCLIErrors() throws {
        #expect(TextSanitizer.sanitize("Contact alice.smith@example.com with sk-0****0000 or tok1234567890abcdefghij1234") ==
            "Contact a***h with [已隐藏] or [已隐藏]")
        #expect(TextSanitizer.sanitize("masked 0****0000 and a***1@example.com") ==
            "masked [已隐藏] and a***1")

        let longPrefix = String(repeating: "err ", count: 29)
        let truncatedError = TextSanitizer.sanitizeErrorSummary(longPrefix + "alice@example.com extra")
        #expect(truncatedError.count <= 120)
        #expect(!truncatedError.contains("@"))

        let ocxJSON = """
        {
          "accounts": [
            { "provider": 12345, "id": "bad-first" },
            {
              "provider": "openai",
              "type": "codex",
              "id": "alice@example.com",
              "label": "sk-secret99",
              "plan": "plan-0****0000",
              "health": "error for bob@example.org using ABCDEFGHIJKLMNOPQRSTUVWXYZ12",
              "active": true,
              "quota": {
                "fiveHourPercent": 20,
                "fiveHourResetAt": "2026-12-06T22:53:24Z",
                "weeklyPercent": 40,
                "weeklyResetAt": "not-a-timestamp",
                "updatedAt": { "unexpected": true }
              }
            }
          ]
        }
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(ocxJSON.utf8))
        #expect(accounts.count == 1)
        let acct = accounts[0]
        #expect(!acct.id.contains("@"))
        #expect(acct.displayName == "OpenAI")
        #expect(acct.plan == "[已隐藏]")
        #expect(acct.health == .error("error for b***b using [已隐藏]"))
        #expect(acct.upstreamUpdatedAt == nil)
        #expect(acct.primaryWindows[0].resetAt != nil)
        #expect(acct.primaryWindows[1].resetAt == nil)

        let agyJSON = """
        {
          "status": "SUCCESS",
          "command": {
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "description": "Owner carol@example.com key sk-live123456",
                  "buckets": [
                    {
                      "id": "b1",
                      "window": "5h",
                      "disabled": true,
                      "description": "Locked for 0****0000 token1234567890abcdefghijklm",
                      "reset_time": "bad-time"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        let agyAccounts = try AgyQuotaMapper.map(jsonData: Data(agyJSON.utf8))
        #expect(agyAccounts.count == 1)
        let encodedAgy = String(data: try JSONEncoder().encode(agyAccounts), encoding: .utf8) ?? ""
        #expect(!encodedAgy.contains("@"))
        #expect(!encodedAgy.contains("sk-"))
        #expect(!encodedAgy.contains("****"))
        #expect(!encodedAgy.contains("token1234567890abcdefghijklm"))
        #expect(agyAccounts[0].detailNote == "Owner c***l key [已隐藏]")

        let usageJSON = """
        {
          "range": "today",
          "since": "2026-12-06T00:00:00Z",
          "until": "invalid-date",
          "generatedAt": { "bad": 1 },
          "summary": {
            "requests": 5,
            "measuredRequests": 5,
            "inputTokens": 5000,
            "outputTokens": 500,
            "totalTokens": 5500,
            "coverageRatio": 1.0
          },
          "days": [
            { "bad": 123 },
            { "date": "2026-12-06", "requests": 5, "measuredRequests": 5, "totalTokens": 5500 }
          ],
          "models": [
            { "requests": "bad-type" },
            { "provider": "openai", "model": "gpt-6.2-sol", "requests": 5, "inputTokens": 5000, "outputTokens": 500, "totalTokens": 5500 }
          ],
          "accounts": [
            { "accountLogLabel": "alice@example.com", "requests": 3, "measuredAttempts": 3, "totalTokens": 3000, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "sk-0****0000", "requests": 2, "measuredAttempts": 2, "totalTokens": 2500, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "0123456789abcdefghijklmnop", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 }
          ]
        }
        """
        let usage = try OcxUsageMapper.map(jsonData: Data(usageJSON.utf8))
        #expect(usage.since != nil)
        #expect(usage.until == nil)
        #expect(usage.days.count == 1)
        #expect(usage.days[0].nonCachedTokens == nil)
        #expect(usage.models.count == 1)
        #expect(usage.models[0].nonCachedInputTokens == nil)
        #expect(usage.models[0].nonCachedTotalTokens == nil)
        #expect(usage.models[0].cacheHitRate == nil)
        #expect(usage.summary.nonCachedInputTokens == nil)
        #expect(usage.summary.nonCachedTotalTokens == nil)
        #expect(usage.summary.cacheHitRate == nil)
        #expect(usage.accounts.map(\.accountLogLabel) == ["a***e", "[已隐藏]", "[已隐藏]"])
        #expect(Set(usage.accounts.map(\.id)).count == 3)
        for row in usage.accounts {
            #expect(!row.id.contains("@"))
            #expect(!row.id.contains("sk-"))
            #expect(!row.id.contains("****"))
            #expect(!row.id.contains("0123456789abcdefghijklmnop"))
        }
    }

    @Test("P1-1 & P2-9: OcxUsageMapper sanitizes paths in usageIncompleteReason and creates distinct stable row IDs")
    func ocxUsageReasonAndDistinctRedactedRowIDs() throws {
        let json = """
        {
          "range": "all",
          "generatedAt": "2026-12-06T00:00:00Z",
          "usageIncomplete": true,
          "usageIncompleteReason": "cannot read /Users/secretuser/sample and /opt/homebrew/Cellar/ocx/1.0/bin/ocx",
          "summary": { "requests": 2, "measuredRequests": 2, "totalTokens": 200, "coverageRatio": 1.0 },
          "apps": [
            { "client": "alice@a.example", "requests": 1, "totalTokens": 100, "shareRatio": 0.5 },
            { "client": "alice@b.example", "requests": 1, "totalTokens": 100, "shareRatio": 0.5 }
          ],
          "accounts": [
            { "accountLogLabel": "sk-secret-alpha", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "sk-secret-beta", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8))
        let reason = try #require(report.truncation.usageIncompleteReason)
        #expect(!reason.contains("/Users/"))
        #expect(!reason.contains("secretuser"))
        #expect(!reason.contains("homebrew"))
        #expect(reason.contains("~/sample"))
        #expect(reason.contains(".../bin/ocx"))

        #expect(report.apps.map(\.client) == ["a***e", "a***e"])
        #expect(report.apps[0].id != report.apps[1].id)
        #expect(!report.apps[0].id.contains("@"))

        #expect(report.accounts.map(\.accountLogLabel) == ["[已隐藏]", "[已隐藏]"])
        #expect(report.accounts[0].id != report.accounts[1].id)
        #expect(!report.accounts[0].id.contains("sk-"))

        let reparsed = try OcxUsageMapper.map(jsonData: Data(json.utf8))
        #expect(reparsed.apps.map(\.id) == report.apps.map(\.id))
        #expect(reparsed.accounts.map(\.id) == report.accounts.map(\.id))

        let legacyAppData = Data(#"{"client":"codex","requests":1,"measuredRequests":1,"totalTokens":10,"shareRatio":1.0}"#.utf8)
        let legacyApp = try JSONDecoder().decode(UsageAppRow.self, from: legacyAppData)
        #expect(legacyApp.id == UsageRowID.baseID(from: "codex"))
        #expect(legacyApp.id.hasPrefix("id-"))
        #expect(legacyApp.id.count == 15)

        let collisionJSON = """
        {
          "range": "today",
          "generatedAt": "2026-12-06T00:00:00Z",
          "summary": { "requests": 3, "measuredRequests": 3, "totalTokens": 300, "coverageRatio": 1.0 },
          "apps": [
            { "client": "x", "requests": 1, "totalTokens": 100, "shareRatio": 0.3 },
            { "client": "x", "requests": 1, "totalTokens": 100, "shareRatio": 0.3 },
            { "client": "x#2", "requests": 1, "totalTokens": 100, "shareRatio": 0.4 }
          ],
          "accounts": [
            { "accountLogLabel": "x", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "x", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 },
            { "accountLogLabel": "x#2", "requests": 1, "measuredAttempts": 1, "totalTokens": 100, "usageCoverageRatio": 1.0 }
          ]
        }
        """
        let collisionReport = try OcxUsageMapper.map(jsonData: Data(collisionJSON.utf8))
        #expect(Set(collisionReport.apps.map(\.id)).count == 3)
        #expect(Set(collisionReport.accounts.map(\.id)).count == 3)

        let extremeJSON = """
        {
          "range": "today",
          "generatedAt": "2026-12-06T00:00:00Z",
          "summary": {
            "requests": -10,
            "measuredRequests": \(Int.min),
            "unreportedRequests": -1,
            "inputTokens": \(Int64.min),
            "outputTokens": -50,
            "cacheReadInputTokens": \(Int64.max),
            "totalTokens": \(Int64.min),
            "coverageRatio": 1.0
          },
          "days": [
            {
              "date": "2026-12-06",
              "requests": \(Int.min),
              "measuredRequests": -99,
              "totalTokens": \(Int64.min),
              "models": [
                {
                  "provider": "openai",
                  "model": "gpt-6.2-sol",
                  "requests": \(Int.max),
                  "measuredRequests": \(Int.max),
                  "inputTokens": \(Int64.max),
                  "outputTokens": 100,
                  "cacheReadInputTokens": 0,
                  "totalTokens": \(Int64.max)
                }
              ]
            }
          ]
        }
        """
        let extremeReport = try OcxUsageMapper.map(jsonData: Data(extremeJSON.utf8))
        #expect(extremeReport.summary.requests == 0)
        #expect(extremeReport.days.first?.totalTokens == 0)
    }

    @Test("F7 #1: TextSanitizer replaces absolute paths, tilde paths, and file URLs with placeholder while keeping model prefixes")
    func f7SanitizerRedactsPathsInLabelsAndModels() throws {
        #expect(TextSanitizer.sanitize("/Users/demo/private/client") == "本地路径")
        #expect(TextSanitizer.sanitize("~/x/y") == "本地路径")
        #expect(TextSanitizer.sanitize("file:///Users/demo/a") == "本地路径")
        #expect(TextSanitizer.sanitize("prefix /Users/demo/private/client and ~/x/y and file:///Users/demo/a")
            == "prefix 本地路径 and 本地路径 and 本地路径")

        #expect(TextSanitizer.sanitize("main/gpt-6.2-sol") == "main/gpt-6.2-sol")
        #expect(TextSanitizer.sanitize("p000001/gpt-6.2-astra") == "p000001/gpt-6.2-astra")
        #expect(ModelCanonicalizer.canonicalID("main/gpt-6.2-sol") == "gpt-6.2-sol")
        #expect(ModelCanonicalizer.canonicalID("/Users/demo/private/client") == "本地路径")
        #expect(ModelCanonicalizer.providerDisplayName(forKey: "file:///Users/demo/a") == "本地路径")
    }

    @Test("F12 #4: TextSanitizer redacts Windows/UNC/POSIX/home whole fields with spaces, quoted paths, and escaped spaces while keeping model routing prefixes")
    func f12SanitizerWindowsUNCPosixHomeQuotedAndEscapedPaths() throws {
        let wholeFieldSamples = [
            "C:\\Client Work\\Project A\\notes.txt",
            "D:/Client Docs/Acme Report.pdf",
            "\\\\fileserver\\Client Share\\Acme Folder\\doc.md",
            "/private/var/Client Files/Acme",
            "/var/folders/My App/tmp",
            "/Volumes/Client Drive/Repo",
            "/tmp/Secret Project/out.log",
            "~/Client Files/My Project",
            "~alice/Client Work/Notes",
            "file:///Users/alice/Client Files/Doc.txt"
        ]
        for sample in wholeFieldSamples {
            #expect(TextSanitizer.sanitize(sample) == "本地路径")
            #expect(TextSanitizer.sanitizeField(sample) == "本地路径")
        }

        #expect(TextSanitizer.sanitizeField("/private/var/Acme, Inc: v2") == "本地路径")
        #expect(TextSanitizer.sanitizeField("C:\\Acme; Test\\file.txt") == "本地路径")

        #expect(
            TextSanitizer.sanitize("failed at C:\\Users\\alice\\app.log and \\\\nas01\\share\\out.txt and D:/work/repo/file.txt done")
                == "failed at 本地路径 and 本地路径 and 本地路径 done"
        )
        #expect(
            TextSanitizer.sanitize(#"open "/private/var/Client Files/Acme" and 'C:\Program Files\Acme App\run.exe' failed"#)
                == #"open "本地路径" and '本地路径' failed"#
        )
        #expect(
            TextSanitizer.sanitize(#"cat /private/var/Client\ Files/Acme\ (v2)/report.txt ~/My\ Docs/a.md failed"#)
                == "cat 本地路径 本地路径 failed"
        )
        #expect(
            TextSanitizer.sanitizeErrorSummary("/private/var/log/app: permission denied")
                == "本地路径: permission denied"
        )

        #expect(TextSanitizer.sanitize("main/gpt-6.2-sol") == "main/gpt-6.2-sol")
        #expect(TextSanitizer.sanitizeField("main/gpt-6.2-sol") == "main/gpt-6.2-sol")
        #expect(TextSanitizer.sanitize("p000001/gpt-6.2-astra") == "p000001/gpt-6.2-astra")
        #expect(TextSanitizer.sanitizeField("p000001/gpt-6.2-astra") == "p000001/gpt-6.2-astra")
        #expect(ModelCanonicalizer.canonicalID("main/gpt-6.2-sol") == "gpt-6.2-sol")
        #expect(ModelCanonicalizer.canonicalID("p000001/gpt-6.2-astra") == "gpt-6.2-astra")
        #expect(TextSanitizer.sanitize("https://api.example.com/v1/chat") == "https://api.example.com/v1/chat")
    }

    @Test("F12 #2: Last-day supplementation triggers only when range total > day total, scales conflicts <= totalDelta, and puts remainders in unpricedTokens")
    func f12LastDaySupplementationBoundedByTotalDelta() throws {
        let price = try #require(ModelPriceCatalog.price(for: "gpt-6-astra", provider: "openai", onDay: "2026-12-06"))

        let coveredJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "totalTokens": 1000000 },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 1000000, "outputTokens": 0, "totalTokens": 1000000 }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 2, "totalTokens": 1000000,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 0, "outputTokens": 1000000, "totalTokens": 1000000 }
              ]
            }
          ]
        }
        """
        let coveredReport = try OcxUsageMapper.map(jsonData: Data(coveredJSON.utf8), expectedRange: .sevenDays)
        let expectedDayCost1 = ModelPriceCatalog.cost(
            of: PricedTokenCounts(uncachedInput: 0, cacheRead: 0, cacheWrite: 0, output: 1_000_000),
            at: price,
            longContextAware: false
        )
        #expect(abs((coveredReport.summary.estimatedCostUsd ?? 0) - expectedDayCost1) < 1e-9)
        #expect(abs(coveredReport.models[0].supplementedCostUsd - expectedDayCost1) < 1e-9)
        #expect(coveredReport.models[0].unpricedTokens == 0)
        #expect(coveredReport.summary.unpricedTokens == 0)

        let partialConflictJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 3, "totalTokens": 1500000 },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 3, "inputTokens": 1000000, "outputTokens": 500000, "totalTokens": 1500000 }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 2, "totalTokens": 1000000,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 0, "outputTokens": 1000000, "totalTokens": 1000000 }
              ]
            }
          ]
        }
        """
        let partialReport = try OcxUsageMapper.map(jsonData: Data(partialConflictJSON.utf8), expectedRange: .sevenDays)
        let scaledDiffCost = ModelPriceCatalog.cost(
            of: PricedTokenCounts(uncachedInput: 500_000, cacheRead: 0, cacheWrite: 0, output: 0),
            at: price,
            longContextAware: false
        )
        let expectedTotal2 = expectedDayCost1 + scaledDiffCost
        #expect(abs((partialReport.summary.estimatedCostUsd ?? 0) - expectedTotal2) < 1e-9)
        #expect(abs((partialReport.models[0].estimatedCostUsd ?? 0) - expectedTotal2) < 1e-9)
        #expect(partialReport.models[0].unpricedTokens == 0)
        #expect(partialReport.summary.unpricedTokens == 0)

        let partialAttrJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "totalTokens": 1000 },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 300, "outputTokens": 100, "totalTokens": 1000 }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 1, "totalTokens": 100,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 0, "outputTokens": 100, "totalTokens": 100 }
              ]
            }
          ]
        }
        """
        let partialAttrReport = try OcxUsageMapper.map(jsonData: Data(partialAttrJSON.utf8), expectedRange: .sevenDays)
        #expect(partialAttrReport.models[0].unpricedTokens == 600)
        #expect(partialAttrReport.summary.unpricedTokens == 600)

        let zeroPosJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 2, "totalTokens": 1400 },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 500, "outputTokens": 500, "totalTokens": 1400 }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 1, "totalTokens": 1000,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 500, "outputTokens": 500, "totalTokens": 1000 }
              ]
            }
          ]
        }
        """
        let zeroPosReport = try OcxUsageMapper.map(jsonData: Data(zeroPosJSON.utf8), expectedRange: .sevenDays)
        #expect(zeroPosReport.models[0].unpricedTokens == 400)
        #expect(zeroPosReport.summary.unpricedTokens == 400)
    }

    @Test("F12 #6: Lenient estimatedCostUsd decoding tolerates Infinity, NaN, overflow 1e400, and negative values while marking only affected layers invalid")
    func f12LenientEstimatedCostDecoding() throws {
        let json = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": {
            "requests": 3,
            "measuredRequests": 3,
            "inputTokens": 3000,
            "outputTokens": 1000,
            "totalTokens": 4000,
            "estimatedCostUsd": "Infinity"
          },
          "models": [
            { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000, "outputTokens": 500, "totalTokens": 1500, "estimatedCostUsd": 2.5 },
            { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 2000, "outputTokens": 500, "totalTokens": 2500, "estimatedCostUsd": "NaN" }
          ],
          "providers": [
            { "provider": "deepseek", "requests": 1, "inputTokens": 1000, "outputTokens": 500, "totalTokens": 1500, "estimatedCostUsd": 2.5 },
            { "provider": "openai", "requests": 2, "inputTokens": 2000, "outputTokens": 500, "totalTokens": 2500, "estimatedCostUsd": -1.0 }
          ],
          "apps": [
            { "client": "codex", "requests": 3, "totalTokens": 4000, "shareRatio": 1.0, "estimatedCostUsd": 1e400 }
          ],
          "accounts": [
            { "accountLogLabel": "acct-a", "requests": 3, "measuredAttempts": 3, "totalTokens": 4000, "usageCoverageRatio": 1.0, "estimatedCostUsd": "not-a-number" }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 3, "totalTokens": 4000, "estimatedCostUsd": "NaN",
              "models": [
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 1000, "outputTokens": 500, "totalTokens": 1500, "estimatedCostUsd": 2.5 },
                { "provider": "openai", "model": "gpt-6-astra", "requests": 2, "inputTokens": 2000, "outputTokens": 500, "totalTokens": 2500, "estimatedCostUsd": 1e400 }
              ]
            }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays)
        #expect(report.summary.totalTokens == 4_000)
        #expect(report.summary.hasInvalidCost == true)
        #expect(report.summary.ocxNativeCostUsd == nil)
        #expect(report.summary.unpricedTokens == 4_000)

        let dsModel = try #require(report.models.first { $0.model == "deepseek-v4-pro" })
        #expect(dsModel.hasInvalidCost == false)
        #expect(dsModel.ocxNativeCostUsd == 2.5)
        #expect(dsModel.actualSpendUsd == 2.5)

        let badModel = try #require(report.models.first { $0.model == "gpt-6-astra" })
        #expect(badModel.hasInvalidCost == true)
        #expect(badModel.ocxNativeCostUsd == nil)
        #expect(badModel.totalTokens == 2_500)
        #expect(badModel.unpricedTokens == 2_500)

        let dsProv = try #require(report.providers.first { $0.provider == .deepseek })
        #expect(dsProv.hasInvalidCost == false)
        #expect(dsProv.estimatedCostUsd == 2.5)

        let badProv = try #require(report.providers.first { $0.provider == .openai })
        #expect(badProv.hasInvalidCost == true)
        #expect(badProv.ocxNativeCostUsd == nil)

        #expect(report.apps[0].hasInvalidCost == true)
        #expect(report.apps[0].totalTokens == 4_000)
        #expect(report.accounts[0].hasInvalidCost == true)
        #expect(report.accounts[0].totalTokens == 4_000)
        #expect(report.days[0].hasInvalidCost == true)
        #expect(report.days[0].models.first { $0.model == "gpt-6-astra" }?.hasInvalidCost == true)
    }

    @Test("F12 #8: Summary actualSpendUsd and unpricedTokens include models appearing only in days without double counting covered models")
    func f12ProviderModelCoverageIncludesDayOnlyDeepSeekAndUnpriced() throws {
        let json = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": {
            "requests": 5,
            "measuredRequests": 5,
            "inputTokens": 2000,
            "outputTokens": 1000,
            "totalTokens": 3000,
            "estimatedCostUsd": 10.0
          },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 500, "outputTokens": 500, "totalTokens": 1000, "estimatedCostUsd": 2.0 },
            { "provider": "deepseek", "model": "deepseek-v4-flash", "requests": 1, "inputTokens": 200, "outputTokens": 100, "totalTokens": 300, "estimatedCostUsd": 1.5 }
          ],
          "providers": [
            { "provider": "openai", "requests": 1, "totalTokens": 1000, "estimatedCostUsd": 2.0 },
            { "provider": "deepseek", "requests": 2, "totalTokens": 1300, "estimatedCostUsd": 4.75 },
            { "provider": "xai", "requests": 2, "totalTokens": 700, "estimatedCostUsd": null }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 5, "totalTokens": 3000, "estimatedCostUsd": 10.0,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 500, "outputTokens": 500, "totalTokens": 1000, "estimatedCostUsd": 2.0 },
                { "provider": "deepseek", "model": "deepseek-v4-flash", "requests": 1, "inputTokens": 200, "outputTokens": 100, "totalTokens": 300, "estimatedCostUsd": 1.5 },
                { "provider": "deepseek", "model": "deepseek-v4-pro", "requests": 1, "inputTokens": 800, "outputTokens": 200, "totalTokens": 1000, "estimatedCostUsd": 3.25 },
                { "provider": "xai", "model": "custom-unpriced-x", "requests": 2, "inputTokens": 500, "outputTokens": 200, "totalTokens": 700 }
              ]
            }
          ]
        }
        """
        let report = try OcxUsageMapper.map(jsonData: Data(json.utf8), expectedRange: .sevenDays)
        #expect(abs((report.summary.actualSpendUsd ?? 0) - 4.75) < 1e-9)
        #expect(report.summary.unpricedTokens == 700)
        let xaiProvider = try #require(report.providers.first { $0.provider == .xai })
        #expect(xaiProvider.unpricedTokens == 700)
    }

    @Test("F14 #1: Quote escapes and unclosed/unreliable quoted paths conservatively mask tails while preserving trailing errors")
    func f14QuotedPathEscapesAndConservativeBoundary() throws {
        let escapedDouble = TextSanitizer.sanitize(#"open "/Users/alice/A \"quoted\" B/Client42" failed"#)
        #expect(escapedDouble == #"open "本地路径" failed"#)
        #expect(!escapedDouble.contains("Client42"))

        let escapedSingle = TextSanitizer.sanitize(#"open '/Users/alice/O\'Brien/Client42' denied"#)
        #expect(escapedSingle == "open '本地路径' denied")
        #expect(!escapedSingle.contains("Client42"))

        let apostropheSingle = TextSanitizer.sanitize("open '/Users/alice/Alice's Mac/Client42' failed")
        #expect(apostropheSingle == "open '本地路径' failed")

        let unclosedEscaped = TextSanitizer.sanitizeErrorSummary(
            #"open "/Users/alice/A \"quoted\" B/Client42 failed: Permission denied"#
        )
        #expect(!unclosedEscaped.contains("/Users"))
        #expect(!unclosedEscaped.contains("quoted"))
        #expect(!unclosedEscaped.contains("Client42"))
        #expect(unclosedEscaped.contains("本地路径"))
        #expect(unclosedEscaped.hasSuffix("failed: Permission denied"))

        let bareMismatch = TextSanitizer.sanitizeErrorSummary(
            #"open "/Users/alice/A " B/Client42: Permission denied"#
        )
        #expect(!bareMismatch.contains("Client42"))
        #expect(!bareMismatch.contains("/Users"))
        #expect(bareMismatch.contains("本地路径"))
        #expect(bareMismatch.hasSuffix(": Permission denied"))

        let unclosedSingle = TextSanitizer.sanitizeErrorSummary(
            #"read '/Users/alice/A \'inner\' B/Client42 No such file"#
        )
        #expect(!unclosedSingle.contains("Client42"))
        #expect(!unclosedSingle.contains("inner"))
        #expect(unclosedSingle.contains("本地路径"))
        #expect(unclosedSingle.hasSuffix("No such file"))
    }

    @Test("F14 #2: Last-day delta honors mutually exclusive sum when total missing, keeps indeterminate old accounting unpriced, and bounds large diffs with UInt128")
    func f14LastDayDeltaMutualExclusivityAndWideDenominator() throws {
        let inclusiveMissingTotalJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 100, "outputTokens": 0, "cacheReadInputTokens": 80, "totalTokens": 100, "estimatedCostUsd": 1.0 },
          "models": [
            { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 100, "outputTokens": 0, "cacheReadInputTokens": 80 }
          ],
          "days": [
            {
              "date": "2026-12-06", "requests": 1, "totalTokens": 100, "estimatedCostUsd": 1.0,
              "models": [
                { "provider": "openai", "model": "gpt-6-astra", "requests": 1, "inputTokens": 100, "outputTokens": 0, "cacheReadInputTokens": 80, "totalTokens": 100, "estimatedCostUsd": 1.0 }
              ]
            }
          ]
        }
        """
        let counterReport = try OcxUsageMapper.map(jsonData: Data(inclusiveMissingTotalJSON.utf8), expectedRange: .sevenDays)
        #expect(counterReport.days[0].supplementedCostUsd == 0)
        #expect(counterReport.models[0].supplementedCostUsd == 0)
        #expect(counterReport.models[0].unpricedTokens == 0)
        #expect(counterReport.summary.supplementedCostUsd == 0)

        let indeterminateJSON = """
        {
          "range": "today",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "inputTokens": 20, "outputTokens": 10, "cacheReadInputTokens": 80 },
          "days": [
            {
              "date": "2026-12-06", "requests": 1,
              "models": [
                { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 20, "outputTokens": 10, "cacheReadInputTokens": 80 }
              ]
            }
          ],
          "models": [
            { "provider": "zai", "model": "glm-5.4", "requests": 1, "inputTokens": 20, "outputTokens": 10, "cacheReadInputTokens": 80 }
          ]
        }
        """
        let indeterminateReport = try OcxUsageMapper.map(jsonData: Data(indeterminateJSON.utf8), expectedRange: .today)
        #expect(indeterminateReport.days[0].models[0].estimatedCostUsd == nil)
        #expect(indeterminateReport.days[0].models[0].supplementedCostUsd == 0)
        #expect(indeterminateReport.days[0].models[0].unpricedTokens > 0)
        #expect(indeterminateReport.models[0].estimatedCostUsd == nil)
        #expect(indeterminateReport.models[0].supplementedCostUsd == 0)

        let halfMax = Int64.max / 2
        let wideJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "totalTokens": \(Int64.max) },
          "models": [
            {
              "provider": "openai",
              "model": "gpt-6-astra",
              "requests": 1,
              "inputTokens": \(halfMax),
              "outputTokens": \(halfMax),
              "cacheReadInputTokens": \(halfMax / 2),
              "cacheCreationInputTokens": \(halfMax / 2),
              "totalTokens": \(Int64.max)
            }
          ],
          "days": [
            { "date": "2026-12-06", "requests": 0, "totalTokens": 0, "models": [] }
          ]
        }
        """
        let price = try #require(ModelPriceCatalog.price(for: "gpt-6-astra", provider: "openai", onDay: "2026-12-06"))
        let wideReport = try OcxUsageMapper.map(jsonData: Data(wideJSON.utf8), expectedRange: .sevenDays)
        let readRate = try #require(price.cachedInputPerMTok)
        let writeRate = try #require(price.cacheWritePerMTok)
        let perCacheKind = halfMax / 2
        let uncached = halfMax - 2 * perCacheKind
        let expectedWide = (
            Double(uncached) * price.inputPerMTok
            + Double(perCacheKind) * readRate
            + Double(perCacheKind) * writeRate
            + Double(halfMax) * price.outputPerMTok
        ) / 1_000_000
        let wideModel = try #require(wideReport.models.first)
        #expect(wideModel.supplementedCostUsd > 0)
        #expect(abs(wideModel.supplementedCostUsd - expectedWide) <= 8 * expectedWide.ulp)
        #expect(wideModel.unpricedTokens == 1)

        let fourDiffJSON = """
        {
          "range": "7d",
          "generatedAt": "2026-12-06T12:00:00Z",
          "summary": { "requests": 1, "totalTokens": \(Int64.max) },
          "models": [
            {
              "provider": "zai",
              "model": "glm-5.4",
              "requests": 1,
              "inputTokens": \(Int64.max),
              "outputTokens": \(halfMax),
              "cacheReadInputTokens": \(halfMax / 4),
              "cacheCreationInputTokens": \(halfMax / 4),
              "totalTokens": \(Int64.max)
            }
          ],
          "days": [
            { "date": "2026-12-06", "requests": 0, "totalTokens": 0, "models": [] }
          ]
        }
        """
        let glmPrice = try #require(ModelPriceCatalog.price(for: "glm-5.4", provider: "zai", onDay: "2026-12-06"))
        let maxBoundCost = Double(Int64.max) * glmPrice.outputPerMTok / 1_000_000
        let fourDiffReport = try OcxUsageMapper.map(jsonData: Data(fourDiffJSON.utf8), expectedRange: .sevenDays)
        let supp = fourDiffReport.models[0].supplementedCostUsd
        #expect(supp > 0)
        #expect(supp <= maxBoundCost + 1e-6)
        let rawU = UInt128(Int64.max) - UInt128(halfMax / 4) * 2
        let rawR = UInt128(halfMax / 4)
        let rawW = UInt128(halfMax / 4)
        let rawO = UInt128(halfMax)
        let trueDenom128 = rawU + rawR + rawW + rawO
        let budget128 = UInt128(Int64.max)
        func scaled(_ tokens: UInt128) -> Double {
            Double((tokens * budget128) / trueDenom128)
        }
        let glmReadRate = try #require(glmPrice.cachedInputPerMTok)
        let expectedRatioCost = (
            scaled(rawU) * glmPrice.inputPerMTok
            + scaled(rawR) * glmReadRate
            + scaled(rawW) * (glmPrice.cacheWritePerMTok ?? glmPrice.inputPerMTok)
            + scaled(rawO) * glmPrice.outputPerMTok
        ) / 1_000_000
        #expect(abs(supp - expectedRatioCost) <= 8 * expectedRatioCost.ulp)
    }
}

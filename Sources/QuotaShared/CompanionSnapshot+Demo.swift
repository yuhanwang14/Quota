import Foundation

public extension CompanionSnapshot {
    #if DEBUG && targetEnvironment(simulator)
    static func simulatedDashboard() -> CompanionSnapshot {
        let arguments = ProcessInfo.processInfo.arguments
        let services = arguments.contains("--preview-services")
        let dashboard = Self.demo(
            includesQwen: arguments.contains("--preview-splash"),
            includesBrands: services || arguments.contains("--preview-brands")
        )
        guard services else { return dashboard }
        return Self(
            generatedAt: dashboard.generatedAt, timeZoneIdentifier: dashboard.timeZoneIdentifier,
            quotaUpdatedAt: dashboard.quotaUpdatedAt, usageUpdatedAt: dashboard.usageUpdatedAt,
            rings: dashboard.rings, overallAlertLevel: dashboard.overallAlertLevel,
            groups: dashboard.groups.filter { $0.group == .other }, usage: dashboard.usage
        )
    }
    #endif

    static func demo(now: Date = Date(), includesQwen: Bool = false, includesBrands: Bool = false) -> CompanionSnapshot {
        let hour: TimeInterval = 3_600
        let day: TimeInterval = 86_400
        let calendar = Calendar(identifier: .gregorian)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        let daily = (0..<30).reversed().map { offset -> CompanionDailyPoint in
            let date = now.addingTimeInterval(-Double(offset) * day)
            let wave = Int64((sin(Double(offset) / 3.0) + 1.4) * 40_000_000)
            let claude = wave
            let gpt = wave / 2 + Int64(offset) * 1_500_000
            let gemini = Int64(offset % 5) * 9_000_000 + (includesBrands ? 12_000_000 : 0)
            let local = includesQwen || includesBrands ? Int64(24 - (offset % 4) * 4) * 1_000_000 : 0
            let qwen = local + (includesBrands ? 4_800_000 : 0)
            let glm: Int64 = includesBrands ? 18_200_000 : 0
            let kimi: Int64 = includesBrands ? 9_400_000 : 0
            let minimax: Int64 = includesBrands ? 8_000_000 : 0
            let grok: Int64 = includesBrands ? 6_500_000 : 0
            let deepseek: Int64 = includesBrands ? 21_100_000 : 0
            let total = claude + gpt + gemini + qwen + glm + kimi + minimax + grok + deepseek
            return CompanionDailyPoint(
                date: formatter.string(from: date),
                totalTokens: total,
                estimatedCostUsd: Double(total - local) / 1_000_000 * 0.45,
                claudeTokens: claude,
                gptTokens: gpt,
                geminiTokens: gemini,
                qwenTokens: qwen > 0 ? qwen : nil,
                glmTokens: glm > 0 ? glm : nil,
                kimiTokens: kimi > 0 ? kimi : nil,
                minimaxTokens: minimax > 0 ? minimax : nil,
                grokTokens: grok > 0 ? grok : nil,
                additionalTokens: [.deepseek: deepseek],
                otherTokens: 0
            )
        }

        func summary(_ range: CompanionUsageRange, days: Int) -> CompanionUsageSummary {
            let points = Array(daily.suffix(days))
            let total = points.reduce(Int64(0)) { $0 + $1.totalTokens }
            let cost = points.reduce(0.0) { $0 + ($1.estimatedCostUsd ?? 0) }
            let claude = points.reduce(Int64(0)) { $0 + $1.claudeTokens }
            let gpt = points.reduce(Int64(0)) { $0 + $1.gptTokens }
            let gemini = points.reduce(Int64(0)) { $0 + $1.geminiTokens }
            func model(_ name: String, _ family: CompanionModelFamily, _ tokens: Int64, _ requests: Int) -> CompanionModelRow {
                CompanionModelRow(
                    displayName: name, isUnclassified: false, family: family,
                    requests: requests * days, totalTokens: tokens, estimatedCostUsd: Double(tokens) / 1_000_000 * 0.45
                )
            }
            var models = [
                model("Claude Opus 5.5", .claude, claude - claude / 4 - claude / 10, 140),
                model("GPT-6.3 Astra", .gpt, gpt - gpt / 3 - gpt / 12, gemini > 0 ? 80 : 130),
                model("Claude Sonnet 4.6", .claude, claude / 4, 55),
                model("GPT-6.2 Sol", .gpt, gpt / 3, 40),
                model("Claude Haiku 4.5", .claude, claude / 10, 30),
                model("GPT-6.2 Astra", .gpt, gpt / 12, 15)
            ]
            if gemini > 0 {
                models.append(model("Gemini 4 Neon", .gemini, gemini, 50))
            }
            let qwen = points.reduce(Int64(0)) { $0 + ($1.qwenTokens ?? 0) }
            let cloudQwen = includesBrands ? Int64(days) * 4_800_000 : 0
            if includesBrands {
                models.append(model("DeepSeek V4 Pro", .deepseek, Int64(days) * 21_100_000, 27))
                models.append(model("Qwen Plus", .qwen, cloudQwen, 7))
                models.append(model("GLM-5.4", .glm, points.reduce(0) { $0 + ($1.glmTokens ?? 0) }, 31))
                models.append(model("Kimi K3", .kimi, points.reduce(0) { $0 + ($1.kimiTokens ?? 0) }, 19))
                models.append(model("MiniMax M2.5", .minimax, points.reduce(0) { $0 + ($1.minimaxTokens ?? 0) }, 18))
                models.append(model("Grok 4.5", .grok, points.reduce(0) { $0 + ($1.grokTokens ?? 0) }, 9))
            }
            if qwen > 0 {
                models.append(CompanionModelRow(
                    displayName: "Qwen4 35B", isUnclassified: false, family: .qwen,
                    requests: days * 23, totalTokens: qwen - cloudQwen, estimatedCostUsd: 0
                ))
            }
            return CompanionUsageSummary(
                range: range,
                requests: models.reduce(0) { $0 + $1.requests },
                totalTokens: total,
                inputTokens: total * 97 / 100,
                outputTokens: total - total * 97 / 100,
                cacheReadTokens: total * 88 / 100,
                cacheHitRate: 0.91,
                estimatedCostUsd: cost,
                unpricedTokens: 0,
                daily: points,
                models: models
            )
        }

        func window(_ label: String, _ remaining: Double, hours: Double? = nil, kind: CompanionWindowKind = .other) -> CompanionWindow {
            CompanionWindow(
                label: label, kind: kind, remainingFraction: remaining, resetsAt: hours.map { now.addingTimeInterval($0 * hour) },
                isDisabled: false, alertLevel: .none
            )
        }
        func service(_ id: String, name: String, windows: [CompanionWindow]) -> CompanionAccount {
            CompanionAccount(
                id: "demo-\(id)", name: name, quotaService: QuotaService.resolve(id),
                poolLabel: nil, slotTag: nil, planTitle: nil, planLevel: nil,
                isStarred: false, status: .normal, windows: windows
            )
        }
        let extraGroups = includesBrands ? [CompanionAccountGroup(group: .other, accounts: [
            service("xai", name: "g***k", windows: [window("5h", 0.81, hours: 2, kind: .fiveHour)]),
            service("cursor", name: "c***r", windows: [
                window("month", 0.65, hours: 12 * 24, kind: .monthly),
                window("First-party models", 0.87), window("API usage", 0.43)
            ]),
            service("deepseek", name: "DeepSeek API", windows: [
                CompanionWindow(label: "API balance", value: .money("¥42.50"), remainingFraction: nil, resetsAt: nil, isDisabled: false, alertLevel: .none)
            ]),
            service("opencode-go", name: "OpenCode Go API", windows: [
                window("5h", 0.67, hours: 3, kind: .fiveHour), window("week", 0.54, hours: 48, kind: .weekly),
                window("month", 0.38, hours: 12 * 24, kind: .monthly)
            ]),
            service("kiro", name: "k***9", windows: [
                window("month", 0.54, hours: 16 * 24, kind: .monthly),
                CompanionWindow(label: "Plan credits", value: .credits(245.5), remainingFraction: nil, resetsAt: nil, isDisabled: false, alertLevel: .none)
            ]),
            service("zai", name: "a***e", windows: [window("week", 0.77, hours: 3 * 24, kind: .weekly)])
        ])] : []
        return CompanionSnapshot(
            generatedAt: now,
            timeZoneIdentifier: TimeZone.current.identifier,
            quotaUpdatedAt: now.addingTimeInterval(-90),
            usageUpdatedAt: now.addingTimeInterval(-240),
            rings: [
                CompanionRing(family: .claude, remainingFraction: 0.62, alertLevel: .none, fiveHourRemaining: 0.88, weeklyRemaining: 0.62),
                CompanionRing(family: .gpt, remainingFraction: 0.41, alertLevel: .none, fiveHourRemaining: 0.70, weeklyRemaining: 0.41),
                CompanionRing(family: .gemini, remainingFraction: 0.18, alertLevel: .amber)
            ],
            overallAlertLevel: .amber,
            groups: [
                CompanionAccountGroup(group: .codex, accounts: [
                    CompanionAccount(id: "1", name: "z***1", poolLabel: nil, slotTag: nil, slotKind: .native, planTitle: "Pro", planLevel: .top, isStarred: true, status: .normal, windows: [
                        CompanionWindow(label: "week", kind: .weekly, remainingFraction: 0.41, resetsAt: now.addingTimeInterval(3 * day), isDisabled: false, alertLevel: .none)
                    ]),
                    CompanionAccount(id: "2", name: "k***7", poolLabel: nil, slotTag: nil, slotKind: .pool, planTitle: "Plus", planLevel: .entry, isStarred: true, status: .normal, windows: [
                        CompanionWindow(label: "5h", kind: .fiveHour, remainingFraction: 0.7, resetsAt: now.addingTimeInterval(3 * hour), isDisabled: false, alertLevel: .none),
                        CompanionWindow(label: "week", kind: .weekly, remainingFraction: 0.39, resetsAt: now.addingTimeInterval(4 * day), isDisabled: false, alertLevel: .none)
                    ])
                ]),
                CompanionAccountGroup(group: .claude, accounts: [
                    CompanionAccount(id: "3", name: "c***9", poolLabel: nil, slotTag: nil, slotKind: .slot(1), planTitle: "Max 20x", planLevel: .top, isStarred: true, status: .normal, windows: [
                        CompanionWindow(label: "5h", kind: .fiveHour, remainingFraction: 0.88, resetsAt: now.addingTimeInterval(4 * hour), isDisabled: false, alertLevel: .none),
                        CompanionWindow(label: "week", kind: .weekly, remainingFraction: 0.62, resetsAt: now.addingTimeInterval(2 * day), isDisabled: false, alertLevel: .none)
                    ])
                ]),
                CompanionAccountGroup(group: .antigravity, accounts: [
                    CompanionAccount(id: "4", name: "q***z", poolLabel: nil, poolKind: .gemini, slotTag: nil, planTitle: "Ultra", planLevel: .top, isStarred: true, status: .normal, windows: [
                        CompanionWindow(label: "5h", kind: .fiveHour, remainingFraction: 0.75, resetsAt: now.addingTimeInterval(2.5 * hour), isDisabled: false, alertLevel: .none),
                        CompanionWindow(label: "week", kind: .weekly, remainingFraction: 0.18, resetsAt: now.addingTimeInterval(4 * day), isDisabled: false, alertLevel: .amber)
                    ]),
                    CompanionAccount(id: "5", name: "w***k", poolLabel: nil, poolKind: .claudeAndGPT, slotTag: nil, planTitle: "Pro", planLevel: .entry, isStarred: false, status: .normal, windows: [
                        CompanionWindow(label: "5h", kind: .fiveHour, remainingFraction: nil, resetsAt: nil, isDisabled: true, alertLevel: .none),
                        CompanionWindow(label: "week", kind: .weekly, remainingFraction: 0, resetsAt: now.addingTimeInterval(1 * day), isDisabled: false, alertLevel: .red)
                    ])
                ])
            ] + extraGroups,
            usage: [
                summary(.today, days: 1),
                summary(.sevenDays, days: 7),
                summary(.thirtyDays, days: 30),
                summary(.all, days: 30)
            ]
        )
    }
}

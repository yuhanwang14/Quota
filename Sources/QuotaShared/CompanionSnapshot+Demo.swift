import Foundation

public extension CompanionSnapshot {
    #if DEBUG && targetEnvironment(simulator)
    static func simulatedDashboard() -> CompanionSnapshot {
        guard ProcessInfo.processInfo.arguments.contains("--preview-splash") else { return .demo() }
        return .demo(includesQwen: true)
    }
    #endif

    static func demo(now: Date = Date(), includesQwen: Bool = false) -> CompanionSnapshot {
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
            let gemini = Int64(offset % 5) * 9_000_000
            let qwen = includesQwen ? Int64(24 - (offset % 4) * 4) * 1_000_000 : 0
            let total = claude + gpt + gemini + qwen
            return CompanionDailyPoint(
                date: formatter.string(from: date),
                totalTokens: total,
                estimatedCostUsd: Double(total - qwen) / 1_000_000 * 0.45,
                claudeTokens: claude,
                gptTokens: gpt,
                geminiTokens: gemini,
                qwenTokens: qwen > 0 ? qwen : nil,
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
            if qwen > 0 {
                models.append(CompanionModelRow(
                    displayName: "Qwen4 35B", isUnclassified: false, family: .qwen,
                    requests: days * 23, totalTokens: qwen, estimatedCostUsd: 0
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
            ],
            usage: [
                summary(.today, days: 1),
                summary(.sevenDays, days: 7),
                summary(.thirtyDays, days: 30),
                summary(.all, days: 30)
            ]
        )
    }
}

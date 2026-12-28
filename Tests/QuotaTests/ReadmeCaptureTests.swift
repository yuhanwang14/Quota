import AppKit
import QuotaDesign
import QuotaShared
import SwiftUI
import Testing

@testable import Quota
@testable import QuotaCore

@MainActor
struct ReadmeCaptureTests {
    struct Sample {
        let provider: String
        let model: String
        let input: Int
        let output: Int
        let requests: Int
        let misses: Int
        let price: Double
        let speed: Double?
        let read: Int
        let write: Int
        func fields(_ start: Double, _ end: Double) -> [String: Any] {
            func value(_ amount: Int) -> Int {
                Int((Double(amount) * end).rounded()) - Int((Double(amount) * start).rounded())
            }
            var fields: [String: Any] = [
                "model": model, "provider": provider, "requests": value(requests),
                "measuredRequests": value(requests) - value(misses), "unpricedRequests": value(misses),
                "inputTokens": value(input), "outputTokens": value(output),
                "totalTokens": value(input) + value(output), "estimatedCostUsd": price * (end - start),
            ]
            if let speed { fields["throughputTokensPerSec"] = speed }
            if read > 0 {
                fields["cacheReadInputTokens"] = value(read)
                fields["cacheCreationInputTokens"] = value(write)
                fields["cacheObservedInputTokens"] = value(input)
            }
            return fields
        }
    }
    static let samples = [
        Sample(
            provider: "anthropic", model: "claude-opus-5-5", input: 2_775_499_300, output: 23_598_110,
            requests: 10927, misses: 149, price: 1548.6915, speed: 98.8, read: 2_652_900_000,
            write: 78_010_000),
        Sample(
            provider: "openai", model: "gpt-6.3-astra", input: 2_429_855_418, output: 17_544_582,
            requests: 8457, misses: 22, price: 1086.3946, speed: 156.8, read: 2_238_058_071, write: 0),
        Sample(
            provider: "google", model: "gemini-3.1-pro", input: 1_300_422_000, output: 34_104_000,
            requests: 5998, misses: 0, price: 491.6511, speed: 115.3, read: 965_093_160, write: 0),
        Sample(
            provider: "splash-local", model: "local-qwen4-35b-a3b-unbound", input: 535_300_000,
            output: 11_256_518, requests: 3195, misses: 0, price: 0, speed: nil, read: 0, write: 0),
        Sample(
            provider: "anthropic", model: "claude-sonnet-5-6", input: 302_570_257, output: 4_238_800,
            requests: 1620, misses: 5, price: 274.2253, speed: 102.4, read: 197_827_365, write: 23_090_450
        ),
        Sample(
            provider: "claude-project", model: "claude-sonnet-5-6", input: 85_002_350, output: 1_073_200,
            requests: 812, misses: 12, price: 43.3459, speed: 119.8, read: 52_827_365, write: 3_990_450),
        Sample(
            provider: "deepseek", model: "deepseek-v4-pro", input: 126_645_074, output: 9_468_725,
            requests: 1088, misses: 35, price: 27.1376, speed: 63.2, read: 108_663_560, write: 45_670),
    ]
    static func mockReport() throws -> UsageReport {
        let now = Date()
        let zone = TimeZone.current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let trend: [Double] = [
            16, 23, 9, 6, 28, 37, 25, 20, 32, 14, 11, 19, 33, 27, 19, 9, 34, 23, 28, 33, 22, 14, 9, 26,
            44, 36, 27, 19, 32, 18,
        ]
        let weights = samples.indices.map { model in
            trend.indices.map { day in
                let variance =
                    sin(Double(day + model * 9) * 0.61) * 0.51 + cos(Double(4 * day + 8 * model)) * 0.29
                return max(0.03, trend[day] * (1 + variance))
            }
        }
        let sums = weights.map { $0.reduce(0, +) }
        func summary(_ items: [[String: Any]]) -> [String: Any] {
            var total = [String: Any]()
            for key in [
                "requests", "measuredRequests", "inputTokens", "outputTokens", "totalTokens",
                "unpricedRequests", "cacheReadInputTokens", "cacheCreationInputTokens",
                "cacheObservedInputTokens",
            ] { total[key] = items.reduce(0) { $0 + ($1[key] as? Int ?? 0) } }
            total["estimatedCostUsd"] = items.reduce(0.0) { $0 + ($1["estimatedCostUsd"] as? Double ?? 0) }
            return total
        }
        var days = [[String: Any]]()
        for index in trend.indices {
            let dailyModels = samples.indices.map { modelIndex in
                samples[modelIndex].fields(
                    weights[modelIndex].prefix(index).reduce(0, +) / sums[modelIndex],
                    weights[modelIndex].prefix(index + 1).reduce(0, +) / sums[modelIndex])
            }
            var day = summary(dailyModels)
            day["models"] = dailyModels
            let date = try #require(calendar.date(byAdding: .day, value: index + 1 - trend.count, to: now))
            day["date"] = TimestampNormalizer.dayString(from: date, timeZone: zone)
            days.append(day)
        }
        let models = samples.map { $0.fields(0, 1) }
        let json: [String: Any] = [
            "range": "30d", "surface": "all", "summary": summary(models), "models": models, "days": days,
            "generatedAt": Int64(now.timeIntervalSince1970 * 1000),
        ]
        return try OcxUsageMapper.map(
            jsonData: JSONSerialization.data(withJSONObject: json), expectedRange: .thirtyDays)
    }

    @Test(
        "Capture the public Mac screenshots from synthetic usage",
        .enabled(if: ProcessInfo.processInfo.environment["QUOTA_CAPTURE_README"] == "1"))
    func captureReadme() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent(".build/readme")
        let original = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = original }
        for language in ["en", "zh"] {
            let destination = directory.appendingPathComponent(language)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            for dark in [false, true] {
                try await capture(language: language, dark: dark, directory: destination)
            }
        }
    }

    private func capture(language: String, dark: Bool, directory: URL) async throws {
        let chinese = language == "zh"
        let mode = dark ? "dark" : "light"
        let locale = Locale(identifier: chinese ? "zh-Hans" : "en")
        NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let suite = "quota-preview-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(
            preferencesStore: PreferencesStore(suiteName: suite),
            cacheStore: SnapshotCacheStore(fileURL: directory.appendingPathComponent(suite)),
            defaults: defaults)
        store.preferences.appLanguage = chinese ? .simplifiedChinese : .english
        let data = try Self.mockReport()
        var snap = CoordinatorSnapshot()
        snap.ocxUsage30d = SourceFetchState(value: data, fetchedAt: Date())
        snap.hasProbedSourceAvailability = true
        snap.sourceAvailability.availability[.cursor] = .notInstalled
        store.snapshot = snap
        store.detailOverviewRange = .thirtyDays
        store.ensureActiveDetailReportCurrent()
        let deadline = Date().addingTimeInterval(5)
        let key = store.overviewCacheKey()
        while store.detailReportBundle(for: key) == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(40))
        }
        try #require(store.detailReportBundle(for: key) != nil)
        func draw<V: View>(_ view: V, _ name: String, _ width: CGFloat, _ height: CGFloat? = nil) throws {
            let body = view.background(Color(nsColor: .windowBackgroundColor)).environment(
                \.colorScheme, dark ? .dark : .light
            ).environment(\.locale, locale).defaultAppStorage(defaults)
            try save(
                body, to: directory.appendingPathComponent(name + ".png"), width: width, height: height,
                dark: dark)
        }
        try draw(DetailOverviewView(store: store), "mac-overview-\(mode)", 1140, 966)
        guard !chinese && dark else { return }
        let totals = FamilyUsage.totals(
            models: [
                (.claude, 56_000_000), (.gpt, 28_000_000), (.gemini, 12_000_000), (.qwen, 28_800_000),
                (.deepseek, 21_100_000), (.glm, 18_200_000), (.kimi, 10_000_000), (.minimax, 9_100_000),
                (.grok, 4_800_000),
            ], totalTokens: 188_000_000, daily: [])
        for item in ["ranking", "share", "cards"] {
            defaults.set(item, forKey: "familyUsageMode")
            try draw(
                FamilyUsageBreakdown(totals: totals, showsCardBar: true).frame(width: 308).padding(14),
                "family-" + item, 336)
        }
    }

    private func save<Content: View>(
        _ content: Content, to url: URL, width: CGFloat, height: CGFloat?, dark: Bool
    ) throws {
        let view = NSHostingView(rootView: content)
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.sizingOptions = [.intrinsicContentSize]
        let size = NSSize(width: width, height: height ?? view.fittingSize.height.rounded(.up))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = view.appearance
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        window.display()
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        defer { window.close() }
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: bounds))
        view.cacheDisplay(in: bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: url, options: .atomic)
    }
}

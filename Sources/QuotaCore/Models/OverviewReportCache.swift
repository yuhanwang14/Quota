import Foundation
import Observation
import QuotaShared

public protocol OverviewKeyedEntry: Equatable, Sendable {
    var key: OverviewCacheKey { get }
}

public struct PanelOverviewCachedEntry: OverviewKeyedEntry {
    public let key: OverviewCacheKey
    public let report: OverviewReport
    public let visualData: PanelUsageVisualData
    public let familyUsage: [FamilyUsage]

    public init(key: OverviewCacheKey, report: OverviewReport, visualData: PanelUsageVisualData) {
        self.key = key
        self.report = report
        self.visualData = visualData
        self.familyUsage = report.familyUsage
    }

    public static func buildIfNotCancelled(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary? = nil,
        claude: ClaudeArchiveSummary? = nil,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> PanelOverviewCachedEntry? {
        guard !Task.isCancelled else { return nil }
        let report = OverviewReport.build(
            ocx: ocx,
            codex: codex,
            claude: claude,
            agy: agy,
            range: key.range,
            sourceFilter: .all,
            now: now,
            timeZone: timeZone,
            ocxFallbackWindowStart: ocxFallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff,
            localHistory: key.localHistory,
            clientHistory: key.clientHistory
        )
        guard !Task.isCancelled else { return nil }
        let visualData = PanelUsageVisualData.build(from: report, now: now, timeZone: timeZone)
        guard !Task.isCancelled else { return nil }
        return PanelOverviewCachedEntry(key: key, report: report, visualData: visualData)
    }
}

@MainActor
@Observable
public final class KeyedOverviewSlot<Entry: OverviewKeyedEntry> {
    public typealias EntryBuilder = @Sendable (
        _ key: OverviewCacheKey,
        _ ocx: UsageReport?,
        _ codex: CodexRolloutHistorySummary?,
        _ claude: ClaudeArchiveSummary?,
        _ agy: AgyTokenHistorySummary?,
        _ now: Date,
        _ timeZone: TimeZone,
        _ ocxFallbackWindowStart: Date?
    ) async -> Entry?

    public typealias FullEntryBuilder = @Sendable (
        _ key: OverviewCacheKey,
        _ ocx: UsageReport?,
        _ codex: CodexRolloutHistorySummary?,
        _ claude: ClaudeArchiveSummary?,
        _ agy: AgyTokenHistorySummary?,
        _ now: Date,
        _ timeZone: TimeZone,
        _ ocxFallbackWindowStart: Date?,
        _ ocxAllReport: UsageReport?,
        _ fallbackCodexCutoff: Date?
    ) async -> Entry?

    @ObservationIgnored
    private let maxCachedEntries: Int
    @ObservationIgnored
    private let builder: FullEntryBuilder

    @ObservationIgnored
    private var inFlightKey: OverviewCacheKey?
    @ObservationIgnored
    private var inFlightTask: Task<Void, Never>?
    @ObservationIgnored
    private var generation: UInt64 = 0
    @ObservationIgnored
    private var insertionOrder: [OverviewCacheKey] = []

    public private(set) var targetKey: OverviewCacheKey?
    public private(set) var entriesByKey: [OverviewCacheKey: Entry] = [:]
    public private(set) var isLoading: Bool = false

    public var hasActiveTask: Bool {
        inFlightTask != nil
    }

    public init(maxCachedEntries: Int = 16, builder: @escaping EntryBuilder) {
        self.maxCachedEntries = max(1, maxCachedEntries)
        self.builder = { key, ocx, codex, claude, agy, now, timeZone, fallbackWindowStart, _, _ in
            await builder(key, ocx, codex, claude, agy, now, timeZone, fallbackWindowStart)
        }
    }

    public init(maxCachedEntries: Int = 16, fullBuilder: @escaping FullEntryBuilder) {
        self.maxCachedEntries = max(1, maxCachedEntries)
        self.builder = fullBuilder
    }

    @discardableResult
    public func ensureCurrent(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary?,
        claude: ClaudeArchiveSummary?,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> Task<Void, Never>? {
        targetKey = key

        if let runningKey = inFlightKey, runningKey != key {
            inFlightTask?.cancel()
            inFlightTask = nil
            inFlightKey = nil
            generation &+= 1
        }

        if let cached = entriesByKey[key], cached.key == key {
            isLoading = false
            return inFlightTask
        }

        if inFlightKey == key, let existing = inFlightTask {
            isLoading = true
            return existing
        }

        generation &+= 1
        let gen = generation
        inFlightKey = key
        isLoading = true

        let compute = builder
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else {
                await MainActor.run { [weak self] in
                    self?.finishSupersededOrCancelled(generation: gen)
                }
                return
            }

            let built = await compute(
                key,
                ocx,
                codex,
                claude,
                agy,
                now,
                timeZone,
                ocxFallbackWindowStart,
                ocxAllReport,
                fallbackCodexCutoff
            )
            let cancelled = Task.isCancelled

            await MainActor.run { [weak self] in
                guard let self else { return }
                guard !cancelled,
                      self.generation == gen,
                      self.targetKey == key,
                      let built,
                      built.key == key else {
                    self.finishSupersededOrCancelled(generation: gen)
                    return
                }
                self.storeEntry(built, for: key)
                self.isLoading = false
                self.inFlightKey = nil
                self.inFlightTask = nil
            }
        }
        inFlightTask = task
        return task
    }

    public func displayedEntry(for expectedKey: OverviewCacheKey) -> Entry? {
        if let exactEntry = entriesByKey[expectedKey], exactEntry.key == expectedKey {
            return exactEntry
        }
        let latestSameViewKey = insertionOrder.last { $0.showsSameView(as: expectedKey) }
        return latestSameViewKey.flatMap { entriesByKey[$0] }
    }

    public func cancelInFlight() {
        inFlightTask?.cancel()
        inFlightTask = nil
        inFlightKey = nil
        generation &+= 1
        targetKey = nil
        isLoading = false
    }

    public func reset() {
        inFlightTask?.cancel()
        inFlightTask = nil
        inFlightKey = nil
        generation &+= 1
        targetKey = nil
        isLoading = false
        entriesByKey.removeAll()
        insertionOrder.removeAll()
    }

    private func finishSupersededOrCancelled(generation gen: UInt64) {
        guard self.generation == gen else { return }
        inFlightKey = nil
        inFlightTask = nil
        if let active = targetKey, entriesByKey[active] == nil {
            isLoading = false
        }
    }

    private func storeEntry(_ entry: Entry, for key: OverviewCacheKey) {
        entriesByKey[key] = entry
        insertionOrder.removeAll { $0 == key }
        insertionOrder.append(key)
        while insertionOrder.count > maxCachedEntries {
            if let evictIndex = insertionOrder.firstIndex(where: { $0 != targetKey }) {
                let evicted = insertionOrder.remove(at: evictIndex)
                entriesByKey.removeValue(forKey: evicted)
            } else {
                break
            }
        }
    }
}

@MainActor
@Observable
public final class OverviewReportCache {
    public typealias BundleBuilder = @Sendable (
        _ key: OverviewCacheKey,
        _ ocx: UsageReport?,
        _ codex: CodexRolloutHistorySummary?,
        _ claude: ClaudeArchiveSummary?,
        _ agy: AgyTokenHistorySummary?,
        _ now: Date,
        _ timeZone: TimeZone
    ) async -> OverviewCachedBundle?

    @ObservationIgnored
    private let slot: KeyedOverviewSlot<OverviewCachedBundle>

    public var targetKey: OverviewCacheKey? { slot.targetKey }
    public var bundlesByKey: [OverviewCacheKey: OverviewCachedBundle] { slot.entriesByKey }
    public var isLoading: Bool { slot.isLoading }
    public var hasActiveTask: Bool { slot.hasActiveTask }

    public init(maxCachedEntries: Int = 16) {
        self.slot = KeyedOverviewSlot(maxCachedEntries: maxCachedEntries) { key, ocx, codex, claude, agy, now, timeZone, fallbackWindowStart, ocxAllReport, fallbackCodexCutoff in
            OverviewCachedBundle.buildIfNotCancelled(
                key: key,
                ocx: ocx,
                codex: codex,
                claude: claude,
                agy: agy,
                now: now,
                timeZone: timeZone,
                ocxFallbackWindowStart: fallbackWindowStart,
                ocxAllReport: ocxAllReport,
                fallbackCodexCutoff: fallbackCodexCutoff
            )
        }
    }

    public init(
        maxCachedEntries: Int = 16,
        builder: @escaping BundleBuilder
    ) {
        self.slot = KeyedOverviewSlot(maxCachedEntries: maxCachedEntries) { key, ocx, codex, claude, agy, now, timeZone, _, _, _ in
            await builder(key, ocx, codex, claude, agy, now, timeZone)
        }
    }

    @discardableResult
    public func ensureCurrent(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary?,
        claude: ClaudeArchiveSummary?,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> Task<Void, Never>? {
        slot.ensureCurrent(
            key: key,
            ocx: ocx,
            codex: codex,
            claude: claude,
            agy: agy,
            now: now,
            timeZone: timeZone,
            ocxFallbackWindowStart: ocxFallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
    }

    public func displayedBundle(for expectedKey: OverviewCacheKey) -> OverviewCachedBundle? {
        slot.displayedEntry(for: expectedKey)
    }

    public func cancelInFlight() {
        slot.cancelInFlight()
    }

    public func reset() {
        slot.reset()
    }
}

@MainActor
@Observable
public final class PanelOverviewCache {
    public typealias EntryBuilder = KeyedOverviewSlot<PanelOverviewCachedEntry>.EntryBuilder

    @ObservationIgnored
    private let slots: [UsageRange: KeyedOverviewSlot<PanelOverviewCachedEntry>]

    public init(maxEntriesPerRange: Int = 4) {
        self.slots = Dictionary(uniqueKeysWithValues: UsageRange.allCases.map { range in
            (range, KeyedOverviewSlot(maxCachedEntries: maxEntriesPerRange) { key, ocx, codex, claude, agy, now, timeZone, fallbackWindowStart, ocxAllReport, fallbackCodexCutoff in
                PanelOverviewCachedEntry.buildIfNotCancelled(
                    key: key,
                    ocx: ocx,
                    codex: codex,
                    claude: claude,
                    agy: agy,
                    now: now,
                    timeZone: timeZone,
                    ocxFallbackWindowStart: fallbackWindowStart,
                    ocxAllReport: ocxAllReport,
                    fallbackCodexCutoff: fallbackCodexCutoff
                )
            })
        })
    }

    public init(
        maxEntriesPerRange: Int = 4,
        builder: @escaping EntryBuilder
    ) {
        self.slots = Dictionary(uniqueKeysWithValues: UsageRange.allCases.map { range in
            (range, KeyedOverviewSlot(maxCachedEntries: maxEntriesPerRange, builder: builder))
        })
    }

    @discardableResult
    public func ensureCurrent(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary?,
        claude: ClaudeArchiveSummary?,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> Task<Void, Never>? {
        guard let slot = slots[key.range] else { return nil }
        return slot.ensureCurrent(
            key: key,
            ocx: ocx,
            codex: codex,
            claude: claude,
            agy: agy,
            now: now,
            timeZone: timeZone,
            ocxFallbackWindowStart: ocxFallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff
        )
    }

    public func displayedEntry(for range: UsageRange, expectedKey: OverviewCacheKey) -> PanelOverviewCachedEntry? {
        guard let slot = slots[range] else { return nil }
        return slot.displayedEntry(for: expectedKey)
    }

    public func isLoading(for range: UsageRange, expectedKey: OverviewCacheKey? = nil) -> Bool {
        guard let slot = slots[range] else { return false }
        if let expectedKey, slot.targetKey != expectedKey {
            return false
        }
        return slot.isLoading
    }

    public func hasActiveTask(for range: UsageRange) -> Bool {
        slots[range]?.hasActiveTask ?? false
    }

    public func hasAnyCachedEntry(for range: UsageRange) -> Bool {
        guard let slot = slots[range] else { return false }
        return !slot.entriesByKey.isEmpty
    }

    public func cancelInFlight() {
        for slot in slots.values {
            slot.cancelInFlight()
        }
    }

    public func reset() {
        for slot in slots.values {
            slot.reset()
        }
    }
}

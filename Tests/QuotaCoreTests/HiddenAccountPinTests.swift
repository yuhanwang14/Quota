import Foundation
import QuotaCore
import Testing

@Suite("Hidden account stars")
struct HiddenAccountPinTests {
    private let first = "ocx:openai:first"
    private let second = "ocx:openai:second"
    private let hidden = "agy-work:Gemini Models"

    private var snapshot: CoordinatorSnapshot {
        let weekly = QuotaWindow(id: "week", label: "Week", kind: .weekly, metric: .utilization(usedFraction: 0.2))
        let visible = [first, second].map {
            QuotaAccount(
                id: $0, source: .ocx, provider: .openai, accountKind: .codexPool, displayName: "OpenAI",
                isActive: true, primaryWindows: [weekly]
            )
        }
        let native = QuotaAccount(
            id: hidden, source: .agy, provider: .antigravity, accountKind: .modelGroup, displayName: "Work",
            poolKind: .gemini, isActive: true, primaryWindows: [weekly]
        )
        return CoordinatorSnapshot(ocxAccounts: .init(value: visible), agyExtraAccounts: ["work": .init(value: [native])])
    }

    @Test("Adding a visible star survives a preference reload and re-enabling agy")
    func reenableAfterReload() throws {
        let suite = "quota-pins-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = snapshot
        var prefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: [first, hidden])
        prefs.disabledSources.insert(.agy)
        let focus = state.focusStatus(preferences: prefs)
        #expect(focus.resolvedPinnedIDs == [first])
        prefs.setPinned(second, pinned: true, focus: focus)
        PreferencesStore(suiteName: suite).save(prefs)

        var reloaded = PreferencesStore(suiteName: suite).load()
        #expect(reloaded.pinnedAccountIDs == [first, second, hidden])
        #expect(state.focusStatus(preferences: reloaded).resolvedPinnedIDs == [first, second])
        reloaded.disabledSources.remove(.agy)
        #expect(state.focusStatus(preferences: reloaded).resolvedPinnedIDs == [first, second, hidden])
    }

    @Test("Clearing the last visible star keeps hidden stars separate from automatic focus")
    func clearVisibleStars() {
        let state = snapshot
        var prefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: [first, hidden], disabledSources: [.agy])
        let initial = state.focusStatus(preferences: prefs)
        prefs.setPinned(first, pinned: false, focus: initial)
        let fallback = state.focusStatus(preferences: prefs)
        #expect(fallback.resolvedPinnedIDs == [first, second])
        #expect(prefs.editablePinnedIDs(focus: fallback) == [hidden])
        #expect(prefs.visiblePinnedIDs(focus: fallback).isEmpty)
        let projected = CompanionSnapshotProjector.project(
            snapshot: state, preferences: prefs, usageReports: [:],
            now: Date(timeIntervalSince1970: 1_800_000_000), timeZone: .gmt
        )
        #expect(projected.groups.flatMap(\.accounts).count == 2)
        #expect(projected.groups.flatMap(\.accounts).allSatisfy { !$0.isStarred })
        #expect(projected.rings.contains { $0.family == .gpt && $0.remainingFraction == 0.8 })
        var restored = prefs
        restored.disabledSources.remove(.agy)
        #expect(state.focusStatus(preferences: restored).resolvedPinnedIDs == [hidden])

        prefs.setPinned(second, pinned: true, focus: fallback)
        #expect(prefs.pinnedAccountIDs == [hidden, second])
        #expect(state.focusStatus(preferences: prefs).resolvedPinnedIDs == [second])
    }

    @Test("The first custom edit starts from automatic stars")
    func customizeDefaults() {
        var prefs = UserPreferences()
        let initial = snapshot.focusStatus(preferences: prefs)
        prefs.setPinned(first, pinned: false, focus: initial)
        #expect(prefs.hasCustomizedPins)
        #expect(prefs.pinnedAccountIDs == [second, hidden])
    }
}

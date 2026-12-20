import Foundation
import os
import Testing
@testable import Quota
@testable import QuotaCore

private actor PausedTransfer: UpdateNetworking {
    let release: RemoteRelease
    private var gate: CheckedContinuation<Void, Never>?
    private(set) var checks = 0
    private(set) var continued = false
    private(set) var finished = false
    var paused: Bool { gate != nil }

    init() throws {
        release = RemoteRelease(
            version: try #require(AppVersion(string: "999.0.0")),
            tagName: "v999.0.0",
            dmgAssetName: "Quota-999.0.0.dmg", sha256AssetName: "Quota-999.0.0.dmg.sha256",
            dmgURL: try #require(URL(string: "https://example.invalid/test.dmg")),
            sha256URL: try #require(URL(string: "https://example.invalid/test.dmg.sha256"))
        )
    }

    func fetchLatestRelease(currentVersion: String) async throws -> UpdateFeedFetchResult {
        checks += 1
        return .release(release)
    }

    func downloadAndVerifyDMG(for release: RemoteRelease, currentVersion: String) async throws -> StagedUpdateDownload {
        defer { finished = true }
        await withCheckedContinuation { gate = $0 }
        try Task.checkCancellation()
        continued = true
        throw AppUpdateError.invalidSHA256File
    }

    func releaseTransfer() {
        gate?.resume()
        gate = nil
    }
}

@Suite("Automatic update consent")
struct UpdateConsentTests {
    @Test("Changing either automatic preference stops the next request and leaves manual checks usable", arguments: [true, false])
    @MainActor func optOut(disableChecks: Bool) async throws {
        let suite = "quota-update-consent-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let transfer = try PausedTransfer()
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_800_000_000))
        let checks = OSAllocatedUnfairLock(initialState: true)
        let installs = OSAllocatedUnfairLock(initialState: true)
        let controller = AppUpdateController(
            defaults: defaults, networkClient: transfer, eligibilityProvider: { .eligible },
            nowProvider: { clock.withLock { $0 } },
            relaunchHandler: { _ in Issue.record("Unexpected launch") },
            terminateHandler: { Issue.record("Unexpected terminate") },
            automaticallyChecksProvider: { checks.withLock { $0 } },
            automaticallyInstallsProvider: { installs.withLock { $0 } },
            isPanelVisibleProvider: { true }, isDetailWindowVisibleProvider: { false }
        )
        defer { controller.stop() }
        clock.withLock { $0 = $0.addingTimeInterval(UpdateSchedulePolicy.initialCheckDelaySeconds + 1) }
        let tick = Task { @MainActor in await controller.evaluateScheduledTick() }
        for _ in 0..<200 {
            if await transfer.paused { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await transfer.paused)
        if disableChecks {
            checks.withLock { $0 = false }
        } else {
            installs.withLock { $0 = false }
        }
        controller.onPreferencesChanged()
        #expect(!controller.isBusy)
        controller.checkManually()
        await transfer.releaseTransfer()
        await tick.value
        for _ in 0..<200 {
            if await transfer.checks == 2, !controller.isBusy { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await transfer.finished)
        #expect(await transfer.checks == 2)
        #expect(await !transfer.continued)
        #expect(controller.status == .available(transfer.release.version))
    }
}

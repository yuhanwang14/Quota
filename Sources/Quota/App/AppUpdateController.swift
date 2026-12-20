import AppKit
import Foundation
import Observation
import QuotaCore

enum AppUpdateFailure: Equatable, Sendable {
    case updateError(AppUpdateError)
    case sanitizedMessage(String)

    func displayText(locale: Locale) -> String {
        switch self {
        case .updateError(let error):
            return QuotaL10n.localizeSanitized(error.shortDescription(locale: locale), locale: locale)
        case .sanitizedMessage(let message):
            return QuotaL10n.localizeSanitized(message, locale: locale)
        }
    }
}

enum AppUpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case available(AppVersion)
    case downloading(AppVersion)
    case readyToInstall(AppVersion)
    case installing(AppVersion)
    case failed(AppUpdateFailure)
}

@MainActor
@Observable
final class AppUpdateController {
    private enum Operation {
        case automaticCheck
        case automaticTransfer
        case manual
        case installing
    }

    private enum DefaultsKey {
        static let lastUpdateCheckAt = "com.yuhanwang.quota.lastUpdateCheckAt"
    }

    private let defaults: UserDefaults
    private let networkClient: any UpdateNetworking
    private let installer: UpdateInstaller
    private let eligibilityProvider: @Sendable () -> UpdateInstallEligibility
    private let nowProvider: @Sendable () -> Date
    private let bundleProvider: @Sendable () -> Bundle
    private let relaunchHandler: @MainActor (URL) async throws -> Void
    private let terminateHandler: @MainActor () -> Void

    private let automaticallyChecksProvider: @MainActor () -> Bool
    private let automaticallyInstallsProvider: @MainActor () -> Bool
    private let isPanelVisibleProvider: @MainActor () -> Bool
    private let isDetailWindowVisibleProvider: @MainActor () -> Bool

    private(set) var status: AppUpdateStatus = .idle
    private(set) var eligibility: UpdateInstallEligibility
    private(set) var currentVersionDisplay: String
    private(set) var currentVersion: AppVersion

    @ObservationIgnored
    private var launchedAt: Date
    @ObservationIgnored
    private var lastInSessionCheckAt: Date?
    @ObservationIgnored
    private var latestRelease: RemoteRelease?
    @ObservationIgnored
    private var stagedDownload: StagedUpdateDownload?
    @ObservationIgnored
    private var scheduleTask: Task<Void, Never>?
    @ObservationIgnored
    private var activeOperationTask: Task<Void, Never>?
    @ObservationIgnored
    private var operation: Operation?
    @ObservationIgnored
    private var isStarted = false
    @ObservationIgnored
    private var needsStartupEligibilityRefresh = false

    init(
        defaults: UserDefaults = .standard,
        networkClient: any UpdateNetworking = UpdateNetworkClient(),
        installer: UpdateInstaller = UpdateInstaller(),
        eligibilityProvider: @escaping @Sendable () -> UpdateInstallEligibility = { UpdateEligibility.current() },
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        bundleProvider: @escaping @Sendable () -> Bundle = { .main },
        relaunchHandler: @escaping @MainActor (URL) async throws -> Void = AppUpdateController.defaultRelaunch,
        terminateHandler: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
        automaticallyChecksProvider: @escaping @MainActor () -> Bool,
        automaticallyInstallsProvider: @escaping @MainActor () -> Bool,
        isPanelVisibleProvider: @escaping @MainActor () -> Bool,
        isDetailWindowVisibleProvider: @escaping @MainActor () -> Bool
    ) {
        self.defaults = defaults
        self.networkClient = networkClient
        self.installer = installer
        self.eligibilityProvider = eligibilityProvider
        self.nowProvider = nowProvider
        self.bundleProvider = bundleProvider
        self.relaunchHandler = relaunchHandler
        self.terminateHandler = terminateHandler
        self.automaticallyChecksProvider = automaticallyChecksProvider
        self.automaticallyInstallsProvider = automaticallyInstallsProvider
        self.isPanelVisibleProvider = isPanelVisibleProvider
        self.isDetailWindowVisibleProvider = isDetailWindowVisibleProvider

        let bundle = bundleProvider()
        let rawVersion = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedVersion = (rawVersion.flatMap { AppVersion(string: $0) }) ?? AppVersion(string: "0.0.0")!
        self.currentVersion = resolvedVersion
        self.currentVersionDisplay = resolvedVersion.displayString
        self.eligibility = eligibilityProvider()
        self.launchedAt = nowProvider()
    }

    var isBusy: Bool {
        switch status {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .available, .readyToInstall, .failed:
            return false
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        launchedAt = nowProvider()
        if needsStartupEligibilityRefresh {
            needsStartupEligibilityRefresh = false
            refreshEligibility()
        }
        rescheduleBackgroundLoop()
    }

    func stop() {
        isStarted = false
        needsStartupEligibilityRefresh = true
        scheduleTask?.cancel()
        scheduleTask = nil
        cancelOperation()
        clearStagedDownload()
        status = .idle
    }

    func refreshEligibility() {
        eligibility = eligibilityProvider()
    }

    private func refreshEligibilityAsync() async {
        let provider = eligibilityProvider
        let updated = await Task.detached(priority: .utility) {
            provider()
        }.value
        guard !Task.isCancelled else { return }
        eligibility = updated
    }

    func onPreferencesChanged() {
        switch operation {
        case .automaticCheck where !automaticallyChecksProvider():
            cancelOperation()
        case .automaticTransfer where !automaticallyChecksProvider() || !automaticallyInstallsProvider():
            cancelOperation()
        default:
            break
        }
        rescheduleBackgroundLoop()
        if automaticallyChecksProvider(),
           automaticallyInstallsProvider(),
           eligibility.isEligible,
           stagedDownload == nil,
           let release = latestRelease,
           case .available = status,
           activeOperationTask == nil {
            launchOperation(.automaticTransfer) { [weak self] in
                _ = await self?.performDownload(release: release)
            }
        }
    }

    func checkManually() {
        guard !isBusy, activeOperationTask == nil else { return }
        launchOperation { [weak self] in
            await self?.performCheck(isAutomatic: false)
        }
    }

    func installManually() {
        guard !isBusy, activeOperationTask == nil else { return }

        if let staged = stagedDownload {
            launchOperation { [weak self] in
                await self?.performInstall(from: staged)
            }
            return
        }

        guard eligibility.isEligible else {
            status = .idle
            return
        }
        guard let release = latestRelease else { return }
        launchOperation { [weak self] in
            guard let self else { return }
            guard let downloaded = await self.performDownload(release: release) else { return }
            await self.performInstall(from: downloaded)
        }
    }

    private func cancelOperation() {
        activeOperationTask?.cancel()
        activeOperationTask = nil
        operation = nil
        if let stagedDownload {
            status = .readyToInstall(stagedDownload.release.version)
        } else if let latestRelease {
            status = .available(latestRelease.version)
        } else {
            status = .idle
        }
    }

    @discardableResult
    private func launchOperation(
        _ kind: Operation = .manual,
        run: @escaping @MainActor () async -> Void
    ) -> Task<Void, Never> {
        operation = kind
        let task = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            await run()
            guard !Task.isCancelled else { return }
            self?.activeOperationTask = nil
            self?.operation = nil
            self?.rescheduleBackgroundLoop()
        }
        activeOperationTask = task
        return task
    }

    private func rescheduleBackgroundLoop() {
        scheduleTask?.cancel()
        scheduleTask = nil
        guard isStarted else { return }
        guard automaticallyChecksProvider() else { return }

        scheduleTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isStarted {
                await self.evaluateScheduledTick()
                guard !Task.isCancelled, self.isStarted else { break }
                let sleepSeconds = self.nextSleepDurationSeconds()
                guard let sleepSeconds else { break }
                try? await Task.sleep(for: .seconds(sleepSeconds))
            }
        }
    }

    func evaluateScheduledTick() async {
        if let staged = stagedDownload,
           UpdateSchedulePolicy.shouldInstallAutomatically(
               automaticallyChecksForUpdates: automaticallyChecksProvider(),
               automaticallyInstallsUpdates: automaticallyInstallsProvider(),
               eligibility: eligibility,
               hasVerifiedUpdate: true,
               isPanelVisible: isPanelVisibleProvider(),
               isDetailWindowVisible: isDetailWindowVisibleProvider()
           ),
           activeOperationTask == nil {
            let task = launchOperation(.automaticTransfer) { [weak self] in
                await self?.performInstall(from: staged)
            }
            await task.value
            return
        }

        let now = nowProvider()
        let persistedCheckAt = loadLastPersistedCheckAt()
        if UpdateSchedulePolicy.shouldCheckAutomatically(
            automaticallyChecksForUpdates: automaticallyChecksProvider(),
            launchedAt: launchedAt,
            lastInSessionCheckAt: lastInSessionCheckAt,
            lastPersistedCheckAt: persistedCheckAt,
            now: now
        ), activeOperationTask == nil {
            let task = launchOperation(.automaticCheck) { [weak self] in
                await self?.performCheck(isAutomatic: true)
            }
            await task.value
        }
    }

    private func nextSleepDurationSeconds() -> TimeInterval? {
        guard automaticallyChecksProvider() else {
            return nil
        }
        if stagedDownload != nil && automaticallyInstallsProvider() && eligibility.isEligible {
            return UpdateSchedulePolicy.installRetryIntervalSeconds
        }
        let now = nowProvider()
        guard let nextCheck = UpdateSchedulePolicy.nextAutomaticCheckDate(
            automaticallyChecksForUpdates: true,
            launchedAt: launchedAt,
            lastInSessionCheckAt: lastInSessionCheckAt,
            lastPersistedCheckAt: loadLastPersistedCheckAt(),
            now: now
        ) else {
            return nil
        }
        let remaining = max(1, nextCheck.timeIntervalSince(now))
        return min(remaining, 60)
    }

    private func performCheck(isAutomatic: Bool) async {
        let checkTime = nowProvider()
        recordCheckAttempt(checkTime)
        status = .checking

        do {
            let result = try await networkClient.fetchLatestRelease(currentVersion: currentVersionDisplay)
            guard !Task.isCancelled else { return }

            switch result {
            case .ignored:
                clearStagedDownload()
                latestRelease = nil
                status = .upToDate
                markCheckSucceeded(checkTime)
            case .release(let release):
                guard release.version > currentVersion else {
                    clearStagedDownload()
                    latestRelease = nil
                    status = .upToDate
                    markCheckSucceeded(checkTime)
                    return
                }

                latestRelease = release
                if let existing = stagedDownload, existing.release == release {
                    status = .readyToInstall(release.version)
                    markCheckSucceeded(checkTime)
                    if isAutomatic {
                        await autoInstallIfAllowed(from: existing)
                    }
                    return
                }

                clearStagedDownload()
                if eligibility.isEligible && automaticallyChecksProvider() && automaticallyInstallsProvider() {
                    operation = .automaticTransfer
                    guard let downloaded = await performDownload(release: release) else {
                        if !Task.isCancelled, case .available = status {
                            markCheckSucceeded(checkTime)
                        }
                        return
                    }
                    markCheckSucceeded(checkTime)
                    if isAutomatic {
                        await autoInstallIfAllowed(from: downloaded)
                    }
                } else {
                    status = .available(release.version)
                    markCheckSucceeded(checkTime)
                }
            }
        } catch {
            handleNetworkFailure(error)
        }
    }

    private func handleNetworkFailure(_ error: any Error) {
        guard !Task.isCancelled else { return }
        if let updateError = error as? AppUpdateError {
            status = .failed(.updateError(updateError))
        } else {
            status = .failed(.sanitizedMessage(TextSanitizer.sanitizeErrorSummary(error.localizedDescription)))
        }
    }

    private func autoInstallIfAllowed(from staged: StagedUpdateDownload) async {
        guard UpdateSchedulePolicy.shouldInstallAutomatically(
            automaticallyChecksForUpdates: automaticallyChecksProvider(),
            automaticallyInstallsUpdates: automaticallyInstallsProvider(),
            eligibility: eligibility,
            hasVerifiedUpdate: true,
            isPanelVisible: isPanelVisibleProvider(),
            isDetailWindowVisible: isDetailWindowVisibleProvider()
        ) else {
            return
        }
        await performInstall(from: staged)
    }

    private func performDownload(release: RemoteRelease) async -> StagedUpdateDownload? {
        status = .downloading(release.version)
        do {
            let downloaded = try await networkClient.downloadAndVerifyDMG(
                for: release,
                currentVersion: currentVersionDisplay
            )
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: downloaded.directoryURL)
                return nil
            }
            await refreshEligibilityAsync()
            guard !Task.isCancelled, eligibility.isEligible else {
                try? FileManager.default.removeItem(at: downloaded.directoryURL)
                if !Task.isCancelled {
                    status = .available(release.version)
                }
                return nil
            }
            stagedDownload = downloaded
            status = .readyToInstall(release.version)
            return downloaded
        } catch {
            handleNetworkFailure(error)
            return nil
        }
    }

    private func performInstall(from staged: StagedUpdateDownload) async {
        await refreshEligibilityAsync()
        guard !Task.isCancelled else { return }
        if operation == .automaticTransfer {
            guard UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: automaticallyChecksProvider(),
                automaticallyInstallsUpdates: automaticallyInstallsProvider(),
                eligibility: eligibility,
                hasVerifiedUpdate: true,
                isPanelVisible: isPanelVisibleProvider(),
                isDetailWindowVisible: isDetailWindowVisibleProvider()
            ) else {
                if !eligibility.isEligible {
                    clearStagedDownload()
                    status = .available(staged.release.version)
                }
                return
            }
        }
        guard eligibility.isEligible else {
            clearStagedDownload()
            status = .available(staged.release.version)
            return
        }

        operation = .installing
        status = .installing(staged.release.version)
        let runningBundleURL = bundleProvider().bundleURL
        do {
            try await installer.install(
                from: staged,
                runningBundleURL: runningBundleURL,
                runningVersion: currentVersion
            )
            stagedDownload = nil
            try await relaunchHandler(runningBundleURL)
            terminateHandler()
        } catch is CancellationError {
            return
        } catch let updateError as AppUpdateError {
            clearStagedDownload()
            status = .failed(.updateError(updateError))
        } catch {
            clearStagedDownload()
            status = .failed(.sanitizedMessage(TextSanitizer.sanitizeErrorSummary(error.localizedDescription)))
        }
    }

    private func clearStagedDownload() {
        if let stagedDownload {
            try? FileManager.default.removeItem(at: stagedDownload.directoryURL)
            self.stagedDownload = nil
        }
    }

    private func recordCheckAttempt(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: DefaultsKey.lastUpdateCheckAt)
    }

    private func markCheckSucceeded(_ date: Date) {
        lastInSessionCheckAt = date
    }

    private func loadLastPersistedCheckAt() -> Date? {
        guard defaults.object(forKey: DefaultsKey.lastUpdateCheckAt) != nil else {
            return nil
        }
        let timestamp = defaults.double(forKey: DefaultsKey.lastUpdateCheckAt)
        guard timestamp.isFinite, timestamp > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: timestamp)
    }

    private static func defaultRelaunch(at bundleURL: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: config)
        } catch {
            throw AppUpdateError.relaunchFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
        }
    }
}

import Foundation
import Observation
import QuotaCore

struct CompanionSyncInput: Sendable {
    let snapshot: CoordinatorSnapshot
    let preferences: UserPreferences
    let timeZone: TimeZone
}

@MainActor
@Observable
final class CompanionSyncController {
    private(set) var status: CompanionSyncStatus

    @ObservationIgnored
    private let cloud: CompanionCloudSync?
    @ObservationIgnored
    private let nowProvider: @MainActor () -> Date
    @ObservationIgnored
    private let isEnabledProvider: @MainActor () -> Bool
    @ObservationIgnored
    private let inputProvider: @MainActor () -> CompanionSyncInput
    @ObservationIgnored
    private let recordNameProvider: @MainActor (_ creatingIfNeeded: Bool) -> String?
    @ObservationIgnored
    private let usageRefresher: @MainActor () async -> Void
    @ObservationIgnored
    private let disableSync: @MainActor () -> Void
    @ObservationIgnored
    private let handleCommand: @MainActor (LocalModelCommand) -> Void
    @ObservationIgnored
    private let resetControl: @MainActor () -> Void
    @ObservationIgnored
    private var controlTask: Task<Void, Never>?

    @ObservationIgnored
    private var policy = CompanionSyncPolicy()
    @ObservationIgnored
    private var lastFingerprint: CompanionStateFingerprint?
    @ObservationIgnored
    private var accountState: CompanionCloudAccountState?
    @ObservationIgnored
    private var lastSyncedAt: Date?
    @ObservationIgnored
    private var isStarted = false
    @ObservationIgnored
    private var isActive = false
    @ObservationIgnored
    private var isSystemAsleep = false
    @ObservationIgnored
    private var generation: UInt64 = 0
    @ObservationIgnored
    private var scheduledBuildDate: Date?
    @ObservationIgnored
    private var scheduleTask: Task<Void, Never>?
    @ObservationIgnored
    private var publishTask: Task<Void, Never>?
    @ObservationIgnored
    private var accountCheckTask: Task<Void, Never>?
    @ObservationIgnored
    private var usageRefreshTask: Task<Void, Never>?
    @ObservationIgnored
    private var deletionTask: Task<Void, Never>?
    @ObservationIgnored
    private var accountObserver: NSObjectProtocol?

    init(
        eligibility: CompanionSyncEligibility = CompanionSyncEligibility.current(),
        nowProvider: @escaping @MainActor () -> Date = { Date() },
        isEnabledProvider: @escaping @MainActor () -> Bool,
        inputProvider: @escaping @MainActor () -> CompanionSyncInput,
        recordNameProvider: @escaping @MainActor (_ creatingIfNeeded: Bool) -> String?,
        usageRefresher: @escaping @MainActor () async -> Void,
        disableSync: @escaping @MainActor () -> Void,
        handleCommand: @escaping @MainActor (LocalModelCommand) -> Void = { _ in },
        resetControl: @escaping @MainActor () -> Void = {}
    ) {
        self.cloud = CompanionCloudSync(eligibility: eligibility)
        self.status = eligibility.isEligible ? .off : .localBuild
        self.nowProvider = nowProvider
        self.isEnabledProvider = isEnabledProvider
        self.inputProvider = inputProvider
        self.recordNameProvider = recordNameProvider
        self.usageRefresher = usageRefresher
        self.disableSync = disableSync
        self.handleCommand = handleCommand
        self.resetControl = resetControl
    }

    var isEligible: Bool {
        cloud != nil
    }

    func start() {
        isStarted = true
        reconcile()
    }

    func stop() {
        isStarted = false
        deactivate()
    }

    func reconcile() {
        guard isStarted, isEligible else { return }
        if isEnabledProvider() {
            activate()
            return
        }
        deactivate()
        if deletionTask == nil {
            status = .off
        }
    }

    func stateDidChange() {
        guard isActive else { return }
        let input = inputProvider()
        let now = nowProvider()
        if input.snapshot.hasProbedSourceAvailability {
            policy.confirmSourceAvailability()
        }
        let fingerprint = CompanionStateFingerprint(
            snapshot: input.snapshot,
            preferences: input.preferences,
            now: now,
            timeZone: input.timeZone
        )
        if fingerprint != lastFingerprint {
            let previous = lastFingerprint?.localModel
            let current = fingerprint.localModel
            let controlChanged = previous?.revision != current?.revision || previous?.state != current?.state
                || previous?.remoteControlEnabled != current?.remoteControlEnabled
            lastFingerprint = fingerprint
            policy.recordStateChange(alertLevel: fingerprint.alertLevel, at: now, immediate: controlChanged)
            reconcileControl()
        }
        scheduleNextBuild()
    }

    func systemWillSleep() {
        isSystemAsleep = true
        reconcileControl()
    }

    func systemDidWake() {
        isSystemAsleep = false
        reconcileControl()
    }

    func deleteCloudData() {
        guard let cloud, deletionTask == nil else { return }
        let recordName = recordNameProvider(false)
        let inFlightPublish = publishTask
        disableSync()
        status = .deleting
        deletionTask = Task { [weak self] in
            await inFlightPublish?.value
            var failure: CompanionSyncFailure?
            if let recordName {
                do throws(CompanionSyncError) {
                    try await cloud.deleteRecord(named: recordName)
                } catch {
                    failure = error.failure
                }
            }
            self?.finishDeletion(failure: failure)
        }
    }

    private func activate() {
        guard !isActive else { return }
        isActive = true
        generation &+= 1
        policy = CompanionSyncPolicy()
        lastFingerprint = nil
        accountState = nil
        lastSyncedAt = nil
        status = .waiting
        observeAccountChanges()
        checkAccountState()
        startUsageRefreshLoop()
        stateDidChange()
    }

    private func deactivate() {
        guard isActive else { return }
        isActive = false
        generation &+= 1
        scheduleTask?.cancel()
        scheduleTask = nil
        scheduledBuildDate = nil
        accountCheckTask?.cancel()
        accountCheckTask = nil
        controlTask?.cancel()
        controlTask = nil
        usageRefreshTask?.cancel()
        usageRefreshTask = nil
        if let accountObserver {
            NotificationCenter.default.removeObserver(accountObserver)
        }
        accountObserver = nil
        policy = CompanionSyncPolicy()
        lastFingerprint = nil
        accountState = nil
    }

    private func observeAccountChanges() {
        accountObserver = NotificationCenter.default.addObserver(
            forName: CompanionCloudSync.accountChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleAccountChange()
            }
        }
    }

    private func handleAccountChange() {
        guard isActive else { return }
        deactivate()
        resetControl()
        activate()
    }

    private func checkAccountState() {
        guard let cloud else { return }
        let expectedGeneration = generation
        accountCheckTask?.cancel()
        accountCheckTask = Task { [weak self] in
            let state = await cloud.accountState()
            guard let self, self.isCurrent(expectedGeneration) else { return }
            self.applyAccountState(state)
            self.accountCheckTask = nil
        }
    }

    private func applyAccountState(_ state: CompanionCloudAccountState) {
        let lostAccess = accountState == .available && state != .available
        accountState = state
        if lostAccess { resetControl() }
        reconcileControl()
        switch state {
        case .available:
            status = lastSyncedAt.map(CompanionSyncStatus.synced) ?? .waiting
        case .noAccount:
            status = .notSignedIn
        case .restricted:
            status = .failed(.accountRestricted)
        case .temporarilyUnavailable:
            status = .failed(.temporarilyUnavailable)
        }
    }

    private func scheduleNextBuild() {
        guard isActive, publishTask == nil else { return }
        guard let due = policy.nextBuildDate() else {
            scheduleTask?.cancel()
            scheduleTask = nil
            scheduledBuildDate = nil
            return
        }
        guard due != scheduledBuildDate else { return }
        scheduleTask?.cancel()
        scheduledBuildDate = due
        let delay = max(0, due.timeIntervalSince(nowProvider()))
        let expectedGeneration = generation
        scheduleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.startPublishCycle(expectedGeneration: expectedGeneration)
        }
    }

    private func startPublishCycle(expectedGeneration: UInt64) {
        guard isCurrent(expectedGeneration), publishTask == nil else { return }
        scheduleTask = nil
        scheduledBuildDate = nil
        publishTask = Task { [weak self] in
            await self?.runPublishCycle(expectedGeneration: expectedGeneration)
            self?.publishTask = nil
            self?.scheduleNextBuild()
        }
    }

    private func runPublishCycle(expectedGeneration: UInt64) async {
        guard let cloud else { return }
        let builtAt = nowProvider()
        if accountState != .available {
            let state = await cloud.accountState()
            guard isCurrent(expectedGeneration) else { return }
            applyAccountState(state)
            guard state == .available else {
                policy.recordFailure(retryAfter: nil, at: nowProvider())
                return
            }
        }

        let input = inputProvider()
        guard let payload = await Self.makePayload(from: input, now: builtAt) else {
            guard isCurrent(expectedGeneration) else { return }
            status = .failed(.payloadRejected)
            policy.recordFailure(retryAfter: nil, at: nowProvider())
            return
        }
        guard isCurrent(expectedGeneration) else { return }
        if policy.decision(forSignature: payload.signature, at: nowProvider()) == .skipUnchanged {
            policy.recordSkip(builtAt: builtAt)
            return
        }
        guard let recordName = recordNameProvider(true) else { return }

        let upload = CompanionCloudUpload(
            recordName: recordName,
            payload: payload.data,
            generatedAt: payload.generatedAt,
            schemaVersion: payload.schemaVersion
        )
        do throws(CompanionSyncError) {
            try await cloud.save(upload)
            guard isCurrent(expectedGeneration) else { return }
            let now = nowProvider()
            policy.recordSuccess(signature: payload.signature, alertLevel: payload.alertLevel, builtAt: builtAt, at: now)
            lastSyncedAt = now
            reconcileControl()
            status = .synced(now)
        } catch {
            guard isCurrent(expectedGeneration) else { return }
            handlePublishError(error)
        }
    }

    private func handlePublishError(_ error: CompanionSyncError) {
        switch error.failure {
        case .zoneDeletedByUser:
            disableSync()
            status = .failed(.zoneDeletedByUser)
            return
        case .notAuthenticated:
            accountState = .noAccount
            resetControl()
            reconcileControl()
            status = .notSignedIn
        case .accountRestricted:
            applyAccountState(.restricted)
        case .network, .quotaExceeded, .temporarilyUnavailable, .configuration, .payloadRejected, .other:
            status = .failed(error.failure)
        }
        policy.recordFailure(retryAfter: error.retryAfterSeconds, at: nowProvider())
    }

    private var canReceiveControl: Bool {
        isActive && !isSystemAsleep && isEnabledProvider() && accountState == .available && lastSyncedAt != nil
            && lastFingerprint?.localModel?.remoteControlEnabled == true
    }

    private func reconcileControl() {
        guard canReceiveControl else {
            controlTask?.cancel()
            controlTask = nil
            return
        }
        guard controlTask == nil, let cloud, let name = recordNameProvider(false) else { return }
        let expected = generation
        controlTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.isCurrent(expected), self.canReceiveControl else { return }
                var delay: TimeInterval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 25 : 12
                do throws(CompanionSyncError) {
                    let command = try await cloud.localModelCommand(named: name)
                    guard !Task.isCancelled, self.isCurrent(expected), self.canReceiveControl else { return }
                    failures = 0
                    if let command, command.matches(self.inputProvider().snapshot.localModel?.summary, at: self.nowProvider()) {
                        self.handleCommand(command)
                    }
                } catch {
                    guard !Task.isCancelled, self.isCurrent(expected) else { return }
                    if error.failure == .notAuthenticated || error.failure == .accountRestricted {
                        self.handlePublishError(error)
                        self.scheduleNextBuild()
                        return
                    }
                    failures = min(failures + 1, 5)
                    delay = max(min(300, 15 * pow(2, Double(failures))), error.retryAfterSeconds ?? 0)
                }
                try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(1))
            }
        }
    }

    private func startUsageRefreshLoop() {
        let expectedGeneration = generation
        usageRefreshTask = Task { [weak self] in
            var delay = CompanionSyncPolicy.initialUsageRefreshDelay
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.isCurrent(expectedGeneration) else { return }
                if self.shouldRefreshUsage {
                    await self.usageRefresher()
                }
                delay = CompanionSyncPolicy.usageRefreshInterval
            }
        }
    }

    private var shouldRefreshUsage: Bool {
        accountState == .available && !isSystemAsleep && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func finishDeletion(failure: CompanionSyncFailure?) {
        deletionTask = nil
        guard !isActive else { return }
        status = failure.map(CompanionSyncStatus.deletionFailed) ?? .off
    }

    private func isCurrent(_ expectedGeneration: UInt64) -> Bool {
        isActive && generation == expectedGeneration
    }

    private nonisolated static func makePayload(from input: CompanionSyncInput, now: Date) async -> CompanionPayload? {
        await Task.detached(priority: .utility) {
            let snapshot = CompanionSnapshotProjector.project(
                snapshot: input.snapshot,
                preferences: input.preferences,
                now: now,
                timeZone: input.timeZone
            )
            return try? CompanionPayload(snapshot: snapshot)
        }.value
    }
}

import Foundation
import Observation

@MainActor
@Observable
public final class DetailDiagnosticsCoordinator {
    public let coordinator: RefreshCoordinator

    @ObservationIgnored
    private let preferencesProvider: @MainActor () -> UserPreferences
    @ObservationIgnored
    private let nowProvider: @Sendable () -> Date

    @ObservationIgnored
    public private(set) var isDetailWindowOpen: Bool = false
    @ObservationIgnored
    public private(set) var detailWindowGeneration: UInt64 = 0
    @ObservationIgnored
    private var coordinatorDetailGeneration: UInt64?
    @ObservationIgnored
    private var diagnosticsGeneration: UInt64 = 0
    @ObservationIgnored
    private var toolDiscoveryRequestGeneration: UInt64 = 0
    @ObservationIgnored
    private var perToolRedetectGeneration: [ManagedTool: UInt64] = [:]

    @ObservationIgnored
    private var pendingDetailClearTask: Task<Void, Never>?
    @ObservationIgnored
    private var detailSessionInitTask: Task<UInt64?, Never>?
    @ObservationIgnored
    private var detailOpenTask: Task<Void, Never>?
    @ObservationIgnored
    private var detailSurfaceQueryTask: Task<Void, Never>?
    @ObservationIgnored
    private var detailOverviewQueryTask: Task<Void, Never>?
    @ObservationIgnored
    private var diagnosticsTask: Task<Void, Never>?
    @ObservationIgnored
    public private(set) var lastToolDiscoveryAt: Date?
    @ObservationIgnored
    private var toolDiscoveryTask: Task<Void, Never>?

    public private(set) var overviewRevision: UInt64 = 0
    public var overviewModelFamily: ModelFamily?
    public var detailOverviewRange: UsageRange = .all
    public var detailOverviewSourceFilter: OverviewSourceFilter = .all
    public var detailOcxRange: UsageRange = .all
    public var detailOcxSurface: UsageSurface = .all
    public private(set) var diagnosticsSnapshot: DiagnosticsSnapshot?
    public private(set) var isLoadingDiagnostics: Bool = false
    public private(set) var toolDiscoveryInfos: [ManagedTool: ToolDiscoveryInfo] = [:]

    public var hasActiveDiagnosticsTask: Bool {
        diagnosticsTask != nil
    }

    public var hasActiveToolDiscoveryTask: Bool {
        toolDiscoveryTask != nil
    }

    public init(
        coordinator: RefreshCoordinator,
        preferencesProvider: @escaping @MainActor () -> UserPreferences = { UserPreferences() },
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.coordinator = coordinator
        self.preferencesProvider = preferencesProvider
        self.nowProvider = nowProvider
    }

    @discardableResult
    public func onDetailWindowOpened() -> Task<Void, Never>? {
        if isDetailWindowOpen {
            if let activeOpen = detailOpenTask {
                return activeOpen
            }
            let appGen = detailWindowGeneration
            return Task { @MainActor [weak self, coordinator] in
                guard let self,
                      self.isDetailWindowOpen,
                      self.detailWindowGeneration == appGen else {
                    return
                }
                let range = self.detailOcxRange
                let surface = self.detailOcxSurface
                if (range != .all || surface != .all),
                   self.detailSurfaceQueryTask == nil,
                   let coordGen = self.coordinatorDetailGeneration {
                    await coordinator.onUsageRangeSelected(
                        range,
                        surface: surface,
                        expectedDetailGeneration: coordGen
                    )
                }
                guard !Task.isCancelled,
                      self.isDetailWindowOpen,
                      self.detailWindowGeneration == appGen else {
                    return
                }
                if self.diagnosticsSnapshot == nil {
                    await self.refreshDiagnostics()
                }
            }
        }

        isDetailWindowOpen = true
        detailWindowGeneration &+= 1
        diagnosticsGeneration &+= 1
        coordinatorDetailGeneration = nil
        let appGen = detailWindowGeneration

        detailSessionInitTask?.cancel()
        detailOpenTask?.cancel()
        detailSurfaceQueryTask?.cancel()
        detailSurfaceQueryTask = nil
        detailOverviewQueryTask?.cancel()
        detailOverviewQueryTask = nil
        diagnosticsTask?.cancel()
        diagnosticsTask = nil
        isLoadingDiagnostics = false

        let pendingClear = pendingDetailClearTask
        let sessionInitTask = Task<UInt64?, Never> { @MainActor [weak self, coordinator] in
            await pendingClear?.value
            guard !Task.isCancelled,
                  let self,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen else {
                return nil
            }
            let coordGen = await coordinator.openDetailSession()
            guard !Task.isCancelled,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen else {
                return nil
            }
            self.coordinatorDetailGeneration = coordGen
            return coordGen
        }
        detailSessionInitTask = sessionInitTask

        let openTask = Task { @MainActor [weak self, coordinator] in
            guard let coordGen = await sessionInitTask.value,
                  !Task.isCancelled,
                  let self,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen else {
                return
            }
            let overviewRange = self.detailOverviewRange
            let range = self.detailOcxRange
            let surface = self.detailOcxSurface
            let needsSurface = range != .all || surface != .all
            await withTaskGroup(of: Void.self) { group in
                if overviewRange != .all, self.detailOverviewQueryTask == nil {
                    group.addTask {
                        await coordinator.onUsageRangeSelected(overviewRange, surface: .all)
                    }
                }
                group.addTask(priority: overviewRange == .all && !needsSurface ? nil : .utility) {
                    await coordinator.onDetailWindowOpened()
                }
                if needsSurface, self.detailSurfaceQueryTask == nil {
                    await coordinator.onUsageRangeSelected(
                        range,
                        surface: surface,
                        expectedDetailGeneration: coordGen
                    )
                }
            }
            guard !Task.isCancelled,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen else {
                return
            }
            await self.refreshDiagnostics()
            if self.detailWindowGeneration == appGen {
                self.detailOpenTask = nil
            }
        }
        detailOpenTask = openTask
        return openTask
    }

    @discardableResult
    public func onDetailWindowClosed() -> Task<Void, Never> {
        isDetailWindowOpen = false
        detailWindowGeneration &+= 1
        diagnosticsGeneration &+= 1
        coordinatorDetailGeneration = nil

        detailSessionInitTask?.cancel()
        detailSessionInitTask = nil
        detailOpenTask?.cancel()
        detailOpenTask = nil
        detailSurfaceQueryTask?.cancel()
        detailSurfaceQueryTask = nil
        detailOverviewQueryTask?.cancel()
        detailOverviewQueryTask = nil
        diagnosticsTask?.cancel()
        diagnosticsTask = nil
        diagnosticsSnapshot = nil
        isLoadingDiagnostics = false

        let clearTask = Task { [coordinator] in
            await coordinator.clearDetailSurfaceCaches()
        }
        pendingDetailClearTask = clearTask
        return clearTask
    }

    @discardableResult
    public func selectDetailOcxQuery(range: UsageRange, surface: UsageSurface) -> Task<Void, Never> {
        detailOcxRange = range
        detailOcxSurface = surface
        let appGen = detailWindowGeneration
        detailSurfaceQueryTask?.cancel()
        let task = Task { @MainActor [weak self, coordinator] in
            guard let self else { return }
            if self.coordinatorDetailGeneration == nil, let initTask = self.detailSessionInitTask {
                _ = await initTask.value
            }
            guard !Task.isCancelled,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen,
                  let coordGen = self.coordinatorDetailGeneration else {
                return
            }
            await coordinator.onUsageRangeSelected(
                range,
                surface: surface,
                expectedDetailGeneration: coordGen
            )
            if self.detailWindowGeneration == appGen {
                self.detailSurfaceQueryTask = nil
            }
        }
        detailSurfaceQueryTask = task
        return task
    }

    public func showPanelUsage(range: UsageRange, family: ModelFamily?) {
        overviewRevision &+= 1
        detailOverviewSourceFilter = .all
        overviewModelFamily = family
        if isDetailWindowOpen {
            selectDetailOverviewRange(range)
        } else {
            detailOverviewRange = range
        }
    }

    @discardableResult
    public func selectDetailOverviewRange(_ range: UsageRange) -> Task<Void, Never> {
        detailOverviewRange = range
        let appGen = detailWindowGeneration
        detailOverviewQueryTask?.cancel()
        let task = Task { @MainActor [weak self, coordinator] in
            guard let self else { return }
            if self.coordinatorDetailGeneration == nil, let initTask = self.detailSessionInitTask {
                _ = await initTask.value
            }
            guard !Task.isCancelled,
                  self.isDetailWindowOpen,
                  self.detailWindowGeneration == appGen else {
                return
            }
            await coordinator.onUsageRangeSelected(range, surface: .all)
            if self.detailWindowGeneration == appGen {
                self.detailOverviewQueryTask = nil
            }
        }
        detailOverviewQueryTask = task
        return task
    }

    public func refreshDiagnostics(force: Bool = false) async {
        if !force, let existing = diagnosticsTask {
            await existing.value
            return
        }

        diagnosticsGeneration &+= 1
        let reqDiagGen = diagnosticsGeneration
        let appGen = detailWindowGeneration
        let capturedToolReqGen = toolDiscoveryRequestGeneration
        let capturedPerToolGen = perToolRedetectGeneration

        if force {
            diagnosticsTask?.cancel()
            diagnosticsTask = nil
        }

        isLoadingDiagnostics = true
        let task = Task { @MainActor [weak self, coordinator, nowProvider] in
            let diag = await coordinator.diagnosticsSnapshot()
            guard let self else { return }

            guard self.diagnosticsGeneration == reqDiagGen else {
                return
            }

            let ocxToolCurrent = (self.toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (self.perToolRedetectGeneration[.ocx] == capturedPerToolGen[.ocx])
            let agyToolCurrent = (self.toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (self.perToolRedetectGeneration[.agy] == capturedPerToolGen[.agy])
            let zstdToolCurrent = (self.toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (self.perToolRedetectGeneration[.zstd] == capturedPerToolGen[.zstd])

            if ocxToolCurrent {
                self.toolDiscoveryInfos[.ocx] = diag.ocxTool
            }
            if agyToolCurrent {
                self.toolDiscoveryInfos[.agy] = diag.agyTool
            }
            if zstdToolCurrent {
                self.toolDiscoveryInfos[.zstd] = diag.zstdTool
            }
            if ocxToolCurrent && agyToolCurrent && zstdToolCurrent {
                self.lastToolDiscoveryAt = nowProvider()
            }

            if !Task.isCancelled,
               self.isDetailWindowOpen,
               self.detailWindowGeneration == appGen {
                self.diagnosticsSnapshot = diag
            }
            self.isLoadingDiagnostics = false
            self.diagnosticsTask = nil
        }
        diagnosticsTask = task
        await task.value
    }

    public func buildSanitizedDiagnosticSummary(snapshot: CoordinatorSnapshot) async -> String {
        let appGen = detailWindowGeneration
        let reqDiagGen = diagnosticsGeneration
        let capturedToolReqGen = toolDiscoveryRequestGeneration
        let capturedPerToolGen = perToolRedetectGeneration

        let diag = await coordinator.diagnosticsSnapshot()
        if diagnosticsGeneration == reqDiagGen {
            let ocxToolCurrent = (toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (perToolRedetectGeneration[.ocx] == capturedPerToolGen[.ocx])
            let agyToolCurrent = (toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (perToolRedetectGeneration[.agy] == capturedPerToolGen[.agy])
            let zstdToolCurrent = (toolDiscoveryRequestGeneration == capturedToolReqGen)
                && (perToolRedetectGeneration[.zstd] == capturedPerToolGen[.zstd])
            if ocxToolCurrent {
                toolDiscoveryInfos[.ocx] = diag.ocxTool
            }
            if agyToolCurrent {
                toolDiscoveryInfos[.agy] = diag.agyTool
            }
            if zstdToolCurrent {
                toolDiscoveryInfos[.zstd] = diag.zstdTool
            }
            if ocxToolCurrent && agyToolCurrent && zstdToolCurrent {
                lastToolDiscoveryAt = nowProvider()
            }
            if isDetailWindowOpen && detailWindowGeneration == appGen {
                diagnosticsSnapshot = diag
            }
        }
        return DiagnosticsFormatter.buildSanitizedSummary(snapshot: snapshot, diagnostics: diag)
    }

    @discardableResult
    public func refreshToolDiscoveryInfos(force: Bool = false) -> Task<Void, Never>? {
        if !force,
           toolDiscoveryInfos[.ocx] != nil,
           toolDiscoveryInfos[.agy] != nil,
           toolDiscoveryInfos[.zstd] != nil,
           let last = lastToolDiscoveryAt,
           nowProvider().timeIntervalSince(last) < 300 {
            return nil
        }
        if !force, let existing = toolDiscoveryTask {
            return existing
        }
        if force {
            toolDiscoveryTask?.cancel()
            toolDiscoveryTask = nil
        }

        toolDiscoveryRequestGeneration &+= 1
        let reqToolGen = toolDiscoveryRequestGeneration
        let capturedPerToolGen = perToolRedetectGeneration

        let task = Task { @MainActor [weak self, coordinator, nowProvider] in
            let infos = await coordinator.toolDiscoverySnapshot()
            guard let self, self.toolDiscoveryRequestGeneration == reqToolGen else { return }

            if !Task.isCancelled {
                var allCurrent = true
                for (tool, info) in infos {
                    if self.perToolRedetectGeneration[tool] == capturedPerToolGen[tool] {
                        self.toolDiscoveryInfos[tool] = info
                    } else {
                        allCurrent = false
                    }
                }
                if allCurrent {
                    self.lastToolDiscoveryAt = nowProvider()
                }
            }
            self.toolDiscoveryTask = nil
        }
        toolDiscoveryTask = task
        return task
    }

    @discardableResult
    public func runToolRedetection(for tool: ManagedTool) -> Task<Void, Never> {
        perToolRedetectGeneration[tool, default: 0] &+= 1
        let reqPerToolGen = perToolRedetectGeneration[tool, default: 0]
        toolDiscoveryRequestGeneration &+= 1
        toolDiscoveryTask?.cancel()
        toolDiscoveryTask = nil
        lastToolDiscoveryAt = nil

        let updatedPrefs = preferencesProvider()
        return Task { @MainActor [weak self, coordinator, nowProvider] in
            await coordinator.updatePreferences(updatedPrefs)
            let info = await coordinator.redetectTool(tool)
            guard let self, self.perToolRedetectGeneration[tool] == reqPerToolGen else { return }
            self.toolDiscoveryInfos[tool] = info
            self.lastToolDiscoveryAt = nowProvider()
            if self.isDetailWindowOpen && (self.diagnosticsSnapshot != nil || self.diagnosticsTask != nil) {
                await self.refreshDiagnostics(force: true)
            }
        }
    }
}

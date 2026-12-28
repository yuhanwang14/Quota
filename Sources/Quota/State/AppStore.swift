import AppKit
import Foundation
import Observation
import QuotaCore

enum DetailSidebarItem: String, CaseIterable, Identifiable, Sendable {
    case overview
    case ocx
    case codex
    case claude
    case claudeDesktop
    case antigravity
    case splash
    case cursor
    case openCode
    case pi
    case vscode
    case ccSwitch
    case diagnostics
    case settings

    var id: String { rawValue }

    var sourceKind: DataSourceKind? {
        self == .antigravity ? .agy : DataSourceKind(rawValue: rawValue)
    }

    var filter: OverviewSourceFilter? {
        sourceKind.flatMap { OverviewSourceFilter(rawValue: $0.rawValue) }
    }

    static func target(for filter: OverviewSourceFilter) -> Self {
        filter == .agy ? .antigravity : Self(rawValue: filter.rawValue) ?? .overview
    }

    var localizedTitle: LocalizedStringResource {
        switch self {
        case .overview: return QuotaL10n.resource("sidebar.overview")
        case .diagnostics: return QuotaL10n.resource("sidebar.diagnostics")
        case .settings: return QuotaL10n.resource("sidebar.settings")
        default: return sourceKind?.localizedDisplayName ?? QuotaL10n.resource("sidebar.overview")
        }
    }

    func displayTitle(locale: Locale) -> String {
        switch self {
        case .overview: return QuotaL10n.string("sidebar.overview", locale: locale)
        case .diagnostics: return QuotaL10n.string("sidebar.diagnostics", locale: locale)
        case .settings: return QuotaL10n.string("sidebar.settings", locale: locale)
        default: return sourceKind?.displayName(locale: locale) ?? QuotaL10n.string("sidebar.overview", locale: locale)
        }
    }

    var logo: SourceLogo? { sourceKind.map(SourceLogo.forSource) }

    var systemImage: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .diagnostics: return "stethoscope"
        case .settings: return "gearshape"
        default: return logo?.fallbackSymbol ?? "desktopcomputer"
        }
    }
}

@MainActor
@Observable
final class AppStore {
    private enum DefaultsKey {
        static let expandedBackupGroups = "com.yuhanwang.quota.expandedBackupGroups"
        static let otherGroupExpanded = "com.yuhanwang.quota.otherGroupExpanded"
    }

    private let preferencesStore: PreferencesStore
    private let coordinator: RefreshCoordinator
    private let defaults: UserDefaults

    @ObservationIgnored
    private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored
    private var subscriptionID: UUID?
    @ObservationIgnored
    private var triggeredExpiredWindows: [String: Date] = [:]
    @ObservationIgnored
    private var lastAutoExpiryRefreshAt: Date?
    @ObservationIgnored
    private var detailState: DetailDiagnosticsCoordinator!
    @ObservationIgnored
    private var isDetailWindowOpen: Bool = false
    @ObservationIgnored
    var isDetailWindowVisibleProvider: (() -> Bool)?
    private var updateController: AppUpdateController!
    private let desktopWidgets = DesktopWidgetPublisher()
    private var companionSync: CompanionSyncController!
    private let localController: LocalModelController
    private let clientController: ClientHistoryController
    private let overviewReportCache = OverviewReportCache()
    private let panelOverviewCache = PanelOverviewCache()
    @ObservationIgnored
    private var displayCodexRolloutCache: DisplayCodexRolloutCacheEntry?

    @ObservationIgnored
    var onOpenDetailWindow: ((DetailSidebarItem?) -> Void)?
    @ObservationIgnored
    var onDetailSidebarDidChange: (() -> Void)?
    @ObservationIgnored
    var onLanguageDidChange: (() -> Void)?

    var preferences: UserPreferences
    var snapshot: CoordinatorSnapshot
    var focusStatus: FocusStatus

    var resolvedLanguageCode: String {
        preferences.appLanguage.resolvedLanguageCode()
    }

    var locale: Locale {
        Locale(identifier: resolvedLanguageCode)
    }

    var selectedTab: PanelTabKind = .quota
    var selectedUsageRange: UsageRange = .today
    var panelModelFamily: ModelFamily?
    var inspectedPanelBar: String?
    var overviewRevision: UInt64 { detailState.overviewRevision }
    var overviewModelFamily: ModelFamily? {
        get { detailState.overviewModelFamily }
        set { detailState.overviewModelFamily = newValue }
    }
    var isPanelVisible: Bool = false
    var panelContentOffsetY: CGFloat = 0
    var panelPresentationCount: Int = 0

    var selectedDetailSidebar: DetailSidebarItem = .overview {
        didSet {
            if isDetailWindowOpen {
                if selectedDetailSidebar == .ocx, oldValue != .ocx, isSourceVisible(.ocx) {
                    let state = snapshot.usageState(for: detailOcxRange, surface: detailOcxSurface)
                    if state.value == nil && !state.isRefreshing {
                        detailState.selectDetailOcxQuery(range: detailOcxRange, surface: detailOcxSurface)
                    }
                }
                ensureActiveDetailReportCurrent()
            }
            onDetailSidebarDidChange?()
        }
    }
    var detailOverviewRange: UsageRange {
        get { detailState.detailOverviewRange }
        set { detailState.detailOverviewRange = newValue }
    }
    var detailOverviewSourceFilter: OverviewSourceFilter {
        get { detailState.detailOverviewSourceFilter }
        set {
            if newValue != detailState.detailOverviewSourceFilter { overviewModelFamily = nil }
            detailState.detailOverviewSourceFilter = newValue
            if isDetailWindowOpen && selectedDetailSidebar == .overview {
                ensureActiveDetailReportCurrent()
            }
        }
    }
    var detailOcxRange: UsageRange {
        get { detailState.detailOcxRange }
        set { detailState.detailOcxRange = newValue }
    }
    var detailOcxSurface: UsageSurface {
        get { detailState.detailOcxSurface }
        set { detailState.detailOcxSurface = newValue }
    }
    var detailCodexRange: UsageRange = .all
    var detailClientRange: UsageRange = .all
    var detailClaudeRange: UsageRange = .all
    var detailAgyRange: UsageRange = .all
    var diagnosticsSnapshot: DiagnosticsSnapshot? { detailState.diagnosticsSnapshot }
    var isLoadingDiagnostics: Bool { detailState.isLoadingDiagnostics }
    var toolDiscoveryInfos: [ManagedTool: ToolDiscoveryInfo] { detailState.toolDiscoveryInfos }
    var toolPathErrors: [ManagedTool: LocalizedStringResource] = [:]

    var launchAtLoginAvailable: Bool = LaunchAtLoginService.isInApplicationsFolder
    var launchAtLoginEnabled: Bool = false
    var launchAtLoginRequiresApproval: Bool = false
    var launchAtLoginError: LaunchAtLoginNotice?

    var expandedBackupGroups: Set<String>
    var isOtherGroupExpanded: Bool
    var expandedOtherAccountIDs: Set<String> = []

    var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    var reduceTransparency: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    var differentiateWithoutColor: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
    var increaseContrast: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    var currentTimeZoneIdentifier: String = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier)?.identifier ?? TimeZone.current.identifier

    private var ocxUsageStamps: [UsageRange: SourceVersionStamp]
    private var ocxUsageVersions: [UsageRange: UInt64]
    private var ocxSurfaceStamps: [UsageQueryKey: SourceVersionStamp] = [:]
    private var ocxSurfaceVersions: [UsageQueryKey: UInt64] = [:]
    private var codexTokenStamp: SourceVersionStamp
    private var claudeStamp: SourceVersionStamp
    private var agyTokenStamp: SourceVersionStamp
    private var codexTokenDataVersion: UInt64
    private var claudeDataVersion: UInt64
    private var agyTokenDataVersion: UInt64
    var isLoadingOverview: Bool { overviewReportCache.isLoading }

    init(
        preferencesStore: PreferencesStore = PreferencesStore(),
        cacheStore: SnapshotCacheStore = SnapshotCacheStore(),
        defaults: UserDefaults = .standard,
        coordinator: RefreshCoordinator? = nil,
        localController: LocalModelController = LocalModelController(),
        clientController: ClientHistoryController = ClientHistoryController()
    ) {
        self.localController = localController
        self.clientController = clientController
        self.preferencesStore = preferencesStore
        self.defaults = defaults

        let loadedPrefs = preferencesStore.load()
        self.preferences = loadedPrefs

        let initialSnapshot = Self.makeInitialLoadingSnapshot(preferences: loadedPrefs)
        self.snapshot = initialSnapshot
        self.focusStatus = initialSnapshot.focusStatus(preferences: loadedPrefs)
        self.ocxUsageStamps = Dictionary(uniqueKeysWithValues: UsageRange.allCases.map {
            ($0, initialSnapshot.usageState(for: $0).versionStamp)
        })
        self.ocxUsageVersions = Dictionary(uniqueKeysWithValues: UsageRange.allCases.map {
            ($0, UInt64(0))
        })
        self.codexTokenStamp = initialSnapshot.codexTokenHistory.versionStamp
        self.claudeStamp = initialSnapshot.claudeHistory.versionStamp
        self.agyTokenStamp = initialSnapshot.agyTokenHistory.versionStamp
        self.codexTokenDataVersion = 0
        self.claudeDataVersion = 0
        self.agyTokenDataVersion = 0

        let savedGroups = defaults.stringArray(forKey: DefaultsKey.expandedBackupGroups) ?? []
        self.expandedBackupGroups = Set(savedGroups)
        if defaults.object(forKey: DefaultsKey.otherGroupExpanded) == nil {
            self.isOtherGroupExpanded = true
        } else {
            self.isOtherGroupExpanded = defaults.bool(forKey: DefaultsKey.otherGroupExpanded)
        }

        let coord = coordinator ?? RefreshCoordinator(
            preferences: loadedPrefs,
            cacheStore: cacheStore
        )
        self.coordinator = coord
        self.detailState = DetailDiagnosticsCoordinator(
            coordinator: coord,
            preferencesProvider: { [weak self] in self?.preferences ?? UserPreferences() }
        )
        let loginStatus = LaunchAtLoginService.currentStatusSnapshot()
        self.launchAtLoginAvailable = loginStatus.isAvailable
        self.launchAtLoginEnabled = loginStatus.isAvailable
            ? loginStatus.isEnabled
            : loadedPrefs.launchAtLogin
        self.launchAtLoginRequiresApproval = loginStatus.requiresApproval

        self.updateController = AppUpdateController(
            defaults: defaults,
            automaticallyChecksProvider: { [weak self] in
                self?.preferences.automaticallyChecksForUpdates ?? true
            },
            automaticallyInstallsProvider: { [weak self] in
                self?.preferences.automaticallyInstallsUpdates ?? true
            },
            isPanelVisibleProvider: { [weak self] in
                self?.isPanelVisible ?? false
            },
            isDetailWindowVisibleProvider: { [weak self] in
                guard let self else { return false }
                return self.isDetailWindowVisibleProvider?() ?? self.isDetailWindowOpen
            }
        )

        self.companionSync = CompanionSyncController(
            isEnabledProvider: { [weak self] in
                self?.preferences.companionSyncEnabled ?? false
            },
            inputProvider: { [weak self] in
                guard let self else {
                    return CompanionSyncInput(snapshot: CoordinatorSnapshot(), preferences: UserPreferences(), timeZone: .current)
                }
                return CompanionSyncInput(snapshot: self.snapshot, preferences: self.preferences, timeZone: self.currentTimeZone())
            },
            recordNameProvider: { [weak self] creatingIfNeeded in
                self?.companionRecordName(creatingIfNeeded: creatingIfNeeded)
            },
            usageRefresher: { [weak self] in
                await self?.refreshUsageForCompanion()
            },
            disableSync: { [weak self] in
                self?.setCompanionSyncEnabled(false)
            }
        )
        clientController.onChange = { [weak self] in
            guard let self else { return }
            self.applySnapshot(self.snapshot)
        }
        localController.onChange = { [weak self] in
            guard let self else { return }
            self.applySnapshot(self.snapshot)
        }
    }

    var updateStatus: AppUpdateStatus { updateController.status }
    var updateEligibility: UpdateInstallEligibility { updateController.eligibility }
    var currentAppVersion: String { updateController.currentVersionDisplay }
    var isUpdateBusy: Bool { updateController.isBusy }
    var companionSyncStatus: CompanionSyncStatus { companionSync.status }
    var canDeleteCompanionCloudData: Bool { companionSync.isEligible && companionSync.status != .deleting }

    func checkForUpdatesManually() {
        updateController.checkManually()
    }

    func installAvailableUpdate() {
        updateController.installManually()
    }

    func refreshUpdateEligibility() {
        updateController.refreshEligibility()
    }

    func setCompanionSyncEnabled(_ enabled: Bool) {
        commitPreferences { prefs in
            prefs.companionSyncEnabled = enabled
        }
        companionSync.reconcile()
    }

    func deleteCompanionCloudData() {
        companionSync.deleteCloudData()
    }

    private func companionRecordName(creatingIfNeeded: Bool) -> String? {
        if creatingIfNeeded && preferences.companionDeviceID == nil {
            preferences.ensureCompanionDeviceID()
            preferencesStore.save(preferences)
        }
        return preferences.companionRecordName
    }

    private func refreshUsageForCompanion() async {
        for range in UsageRange.allCases {
            await coordinator.onUsageRangeSelected(range)
        }
    }

    func start() {
        guard snapshotTask == nil else { return }
        updatePowerCondition()
        updateController.start()
        if isSourceEnabled(.splash) { localController.start(timeZone: currentTimeZone()) }
        clientController.start(timeZone: currentTimeZone(), disabled: preferences.disabledSources)
        companionSync.start()
        desktopWidgets.syncLanguageCode(resolvedLanguageCode, forceReload: false)
        desktopWidgets.start { [weak self] in
            guard let self else { return }
            await coordinator.onUsageRangeSelected(.today)
            await coordinator.onUsageRangeSelected(.sevenDays)
        }

        snapshotTask = Task { [weak self] in
            guard let self else { return }
            await self.coordinator.loadCachedSnapshot()
            guard !Task.isCancelled else { return }
            let (subID, stream) = await self.coordinator.subscribe()
            guard !Task.isCancelled else {
                await self.coordinator.cancelSubscription(subID)
                return
            }
            self.subscriptionID = subID
            await self.coordinator.startBackgroundLoop()
            for await incoming in stream {
                guard !Task.isCancelled else { break }
                self.applySnapshot(incoming)
            }
        }
    }

    func stop() {
        updateController.stop()
        desktopWidgets.stop()
        companionSync.stop()
        localController.stop()
        clientController.stop()
        snapshotTask?.cancel()
        snapshotTask = nil
        overviewReportCache.reset()
        panelOverviewCache.reset()
        let subID = subscriptionID
        subscriptionID = nil
        Task { [coordinator] in
            if let subID {
                await coordinator.cancelSubscription(subID)
            }
            await coordinator.stopBackgroundLoop()
        }
    }

    func onPanelWillOpen() {
        localController.refresh(ifOlderThan: 4)
        clientController.refresh(ifOlderThan: 12)
        let initialTab = snapshot.preferredPanelTab
        selectedTab = initialTab
        panelModelFamily = nil
        isPanelVisible = true
        panelPresentationCount &+= 1
        refreshAccessibilityFlags()
        let range = selectedUsageRange
        ensurePanelOverviewCurrent(for: initialTab == .usage ? range : .today)
        Task { [coordinator] in
            await coordinator.onPanelOpened(activeTab: initialTab, usageRange: range)
        }
    }

    func onPanelDidClose() {
        isPanelVisible = false
        panelModelFamily = nil
        inspectedPanelBar = nil
    }

    func selectTab(_ tab: PanelTabKind) {
        if tab != selectedTab {
            panelModelFamily = nil
            inspectedPanelBar = nil
        }
        selectedTab = tab
        let range = selectedUsageRange
        if tab == .quota {
            ensurePanelOverviewCurrent(for: .today)
        } else if tab == .usage {
            ensurePanelOverviewCurrent(for: range)
        }
        Task { [coordinator] in
            await coordinator.onTabSelected(tab, usageRange: range)
        }
    }

    func selectUsageRange(_ range: UsageRange) {
        if range != selectedUsageRange { panelModelFamily = nil }
        selectedUsageRange = range
        ensurePanelOverviewCurrent(for: range)
        Task { [coordinator] in
            await coordinator.onUsageRangeSelected(range)
        }
    }

    func refreshNow(deepProbe: Bool) {
        localController.refresh()
        clientController.refresh()
        let tab: PanelTabKind? = isPanelVisible ? selectedTab : nil
        let range: UsageRange? = (isPanelVisible && selectedTab == .usage) ? selectedUsageRange : nil
        let includeHistory = isPanelVisible && (selectedTab == .usage && selectedUsageRange == .all)
        Task { [coordinator] in
            await coordinator.refreshNow(
                deepProbe: deepProbe,
                activeTab: tab,
                visibleUsageRange: range,
                includeHistory: includeHistory
            )
        }
    }

    func retrySource(_ key: RefreshSourceKey) {
        if key == .claudeHistory { clientController.refresh() }
        Task { [coordinator] in
            await coordinator.refreshSource(key)
        }
    }

    func refreshLocalModel() {
        localController.refresh(timeZone: currentTimeZone())
    }

    func refreshClientHistory() {
        clientController.refresh(timeZone: currentTimeZone())
    }

    func refreshAllHistorySources() {
        refreshClientHistory()
        refreshLocalModel()
        let overviewRange = detailOverviewRange
        Task { [coordinator] in
            async let history: Void = coordinator.refreshHistoryLazily(force: true)
            if overviewRange != .all {
                await coordinator.refreshOcxUsage(range: overviewRange, surface: .all)
            }
            await history
        }
    }

    func retryAntigravitySources(retryMetadata: Bool, retryTokens: Bool) {
        Task { [coordinator] in
            await withTaskGroup(of: Void.self) { group in
                if retryMetadata {
                    group.addTask { await coordinator.refreshSource(.agyHistory) }
                }
                if retryTokens {
                    group.addTask { await coordinator.refreshSource(.agyTokenHistory) }
                }
            }
        }
    }

    func openPanelDetails() {
        guard selectedTab == .usage else {
            openDetailWindow()
            return
        }
        detailState.showPanelUsage(range: selectedUsageRange, family: panelModelFamily)
        openDetailWindow(selecting: .overview)
    }

    func openDetailWindow(selecting item: DetailSidebarItem? = nil) {
        onOpenDetailWindow?(item)
    }

    func onDetailWindowOpened() {
        clientController.refresh(ifOlderThan: 12)
        isDetailWindowOpen = true
        refreshAccessibilityFlags()
        detailState.onDetailWindowOpened()
        ensureActiveDetailReportCurrent()
    }

    func onDetailWindowClosed() {
        isDetailWindowOpen = false
        overviewModelFamily = nil
        overviewReportCache.reset()
        detailState.onDetailWindowClosed()
    }

    func selectDetailOverviewRange(_ range: UsageRange) {
        if range != detailOverviewRange { overviewModelFamily = nil }
        detailState.selectDetailOverviewRange(range)
        if isDetailWindowOpen && selectedDetailSidebar == .overview {
            ensureActiveDetailReportCurrent()
        }
    }

    private func effectiveCodexCutoff(timeZone: TimeZone) -> Date? {
        OverviewReport.resolveCodexCutoff(
            ocxAll: snapshot.ocxUsageAll.value,
            fallbackWindowStart: snapshot.ocxUsageToday.value?.snapshotWindowStart,
            fallbackCutoff: snapshot.lastKnownCodexCutoff,
            timeZone: timeZone
        )
    }

    func overviewCacheKey(
        range: UsageRange? = nil,
        sourceFilter: OverviewSourceFilter? = nil,
        ocxSurface: UsageSurface = .all,
        now: Date = Date()
    ) -> OverviewCacheKey {
        let resolvedRange = range ?? detailOverviewRange
        let resolvedFilter = sourceFilter ?? detailOverviewSourceFilter
        let tz = currentTimeZone()
        let ocxVersion: UInt64 = {
            guard resolvedFilter.includesOcx else { return 0 }
            if ocxSurface == .all {
                return ocxUsageVersions[resolvedRange, default: 0]
            }
            return ocxSurfaceVersions[UsageQueryKey(range: resolvedRange, surface: ocxSurface), default: 0]
        }()
        return OverviewCacheKey(
            ocxDataVersion: ocxVersion,
            localHistory: resolvedFilter.includesSplash && ocxSurface == .all ? snapshot.reconciledLocalHistory : nil,
            clientHistory: ocxSurface == .all ? snapshot.clientHistory?.filtered(to: resolvedFilter) : nil,
            codexDataVersion: resolvedFilter.includesCodex ? codexTokenDataVersion : 0,
            claudeDataVersion: resolvedFilter.includesClaude || resolvedFilter == .claudeDesktop ? claudeDataVersion : 0,
            agyDataVersion: resolvedFilter.includesAgy ? agyTokenDataVersion : 0,
            range: resolvedRange,
            sourceFilter: resolvedFilter,
            ocxSurface: ocxSurface,
            localDay: TimestampNormalizer.dayString(from: now, timeZone: tz),
            timeZoneIdentifier: tz.identifier,
            codexCutoffTimestamp: resolvedFilter.includesCodex ? effectiveCodexCutoff(timeZone: tz)?.timeIntervalSince1970 : nil
        )
    }

    func detailReportBundle(for expectedKey: OverviewCacheKey) -> OverviewCachedBundle? {
        overviewReportCache.displayedBundle(for: expectedKey)
    }

    func ensureActiveDetailReportCurrent(now: Date = Date()) {
        switch selectedDetailSidebar {
        case .overview:
            ensureDetailReportCurrent(range: detailOverviewRange, sourceFilter: detailOverviewSourceFilter, ocxSurface: .all, now: now)
        case .ocx:
            ensureDetailReportCurrent(range: detailOcxRange, sourceFilter: .ocx, ocxSurface: detailOcxSurface, now: now)
        case .codex:
            ensureDetailReportCurrent(range: detailCodexRange, sourceFilter: .codex, ocxSurface: .all, now: now)
        case .claude:
            ensureDetailReportCurrent(range: detailClaudeRange, sourceFilter: .claude, ocxSurface: .all, now: now)
        case .antigravity:
            ensureDetailReportCurrent(range: detailAgyRange, sourceFilter: .agy, ocxSurface: .all, now: now)
        case .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch:
            if let filter = selectedDetailSidebar.filter {
                ensureDetailReportCurrent(range: detailClientRange, sourceFilter: filter, ocxSurface: .all, now: now)
            }
        case .cursor, .diagnostics, .settings:
            overviewReportCache.cancelInFlight()
        }
    }

    func ensureDetailReportCurrent(
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        ocxSurface: UsageSurface = .all,
        now: Date = Date()
    ) {
        let key = overviewCacheKey(range: range, sourceFilter: sourceFilter, ocxSurface: ocxSurface, now: now)
        let availability = snapshot.sourceAvailability
        let ocxReport = (sourceFilter.includesOcx && availability.isActive(.ocx))
            ? snapshot.usageState(for: range, surface: ocxSurface).value
            : nil
        let codexTokens = (sourceFilter.includesCodex && availability.isActive(.codex))
            ? snapshot.codexTokenHistory.value
            : nil
        let claudeSummary = ((sourceFilter.includesClaude || sourceFilter == .claudeDesktop) && availability.isActive(.claude))
            ? snapshot.claudeHistory.value
            : nil
        let agySummary = (sourceFilter.includesAgy && availability.isActive(.agy))
            ? snapshot.agyTokenHistory.value
            : nil
        let tz = currentTimeZone()

        overviewReportCache.ensureCurrent(
            key: key,
            ocx: ocxReport,
            codex: codexTokens,
            claude: claudeSummary,
            agy: agySummary,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: availability.isActive(.ocx) ? snapshot.ocxUsageToday.value?.snapshotWindowStart : nil,
            ocxAllReport: availability.isActive(.ocx) ? snapshot.ocxUsageAll.value : nil,
            fallbackCodexCutoff: availability.isActive(.ocx) ? snapshot.lastKnownCodexCutoff : nil
        )
    }

    func ensureOverviewReportCurrent(now: Date = Date()) {
        ensureDetailReportCurrent(
            range: detailOverviewRange,
            sourceFilter: detailOverviewSourceFilter,
            ocxSurface: .all,
            now: now
        )
    }

    func selectDetailOcxQuery(range: UsageRange, surface: UsageSurface) {
        detailState.selectDetailOcxQuery(range: range, surface: surface)
        if isDetailWindowOpen && selectedDetailSidebar == .ocx {
            ensureActiveDetailReportCurrent()
        }
    }

    func refreshDiagnostics(force: Bool = false) async {
        if force {
            refreshClientHistory()
            refreshLocalModel()
        }
        await detailState.refreshDiagnostics(force: force)
    }

    func buildSanitizedDiagnosticSummary() async -> String {
        let fallback = await detailState.buildSanitizedDiagnosticSummary(snapshot: snapshot)
        if let diag = diagnosticsSnapshot {
            let localized = DiagnosticsFormatter.buildSanitizedSummary(
                snapshot: snapshot,
                diagnostics: diag,
                locale: locale
            )
            return QuotaL10n.localizeSanitized(localized, locale: locale)
        }
        return QuotaL10n.localizeSanitized(fallback, locale: locale)
    }

    func togglePin(accountID: String) {
        setPinned(accountID, pinned: !preferences.editablePinnedIDs(focus: focusStatus).contains(accountID))
    }

    func setPinned(_ accountID: String, pinned: Bool) {
        let focus = focusStatus
        commitPreferences { prefs in
            prefs.setPinned(accountID, pinned: pinned, focus: focus)
        }
    }

    func resetPinsToDefault() {
        commitPreferences { prefs in
            prefs.hasCustomizedPins = false
            prefs.pinnedAccountIDs = []
        }
    }

    func setDisplayDirection(_ direction: QuotaDisplayDirection) {
        commitPreferences { prefs in
            prefs.displayDirection = direction
        }
    }

    func setMenuBarMode(_ mode: MenuBarMode) {
        commitPreferences { prefs in
            prefs.menuBarMode = mode
        }
    }

    func setAppLanguage(_ language: AppLanguage) {
        let previousLanguageCode = resolvedLanguageCode
        commitPreferences { prefs in
            prefs.appLanguage = language
        }
        let nextLanguageCode = resolvedLanguageCode
        desktopWidgets.syncLanguageCode(nextLanguageCode, forceReload: true)
        if nextLanguageCode != previousLanguageCode {
            onLanguageDidChange?()
        }
    }

    func syncSystemLocaleChange() {
        desktopWidgets.syncLanguageCode(resolvedLanguageCode, forceReload: false)
        if preferences.appLanguage == .system {
            onLanguageDidChange?()
        }
    }

    func setOcxPollInterval(_ seconds: TimeInterval) {
        commitPreferences { prefs in
            prefs.ocxPollIntervalSeconds = seconds
        }
    }

    func setAgyPollInterval(_ seconds: TimeInterval) {
        commitPreferences { prefs in
            prefs.agyPollIntervalSeconds = seconds
        }
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        commitPreferences { prefs in
            prefs.automaticallyChecksForUpdates = enabled
        }
        updateController.onPreferencesChanged()
    }

    func setAutomaticallyInstallsUpdates(_ enabled: Bool) {
        commitPreferences { prefs in
            prefs.automaticallyInstallsUpdates = enabled
        }
        updateController.onPreferencesChanged()
    }

    func isSourceEnabled(_ source: DataSourceKind) -> Bool {
        !preferences.disabledSources.contains(source)
    }

    func setSourceEnabled(_ source: DataSourceKind, _ enabled: Bool) {
        commitPreferences { prefs in
            if enabled {
                prefs.disabledSources.remove(source)
            } else {
                prefs.disabledSources.insert(source)
            }
        }
        if source == .splash {
            if enabled, snapshotTask != nil { localController.start(timeZone: currentTimeZone()) }
            if !enabled { localController.stop() }
        } else if DataSourceKind.meteredClients.contains(source) {
            clientController.refresh(disabled: preferences.disabledSources)
        }
        snapshot.applyingDisabledSources(preferences.disabledSources)
        applySnapshot(snapshot)
    }

    func isSourceVisible(_ source: DataSourceKind) -> Bool {
        snapshot.isSourceVisible(source)
    }

    func isSidebarItemVisible(_ item: DetailSidebarItem) -> Bool {
        guard let kind = item.sourceKind else { return true }
        return isSourceVisible(kind)
    }

    func visibleOverviewSourceFilters() -> [OverviewSourceFilter] {
        OverviewSourceFilter.allCases.filter { filter in
            if filter == .splash { return snapshot.localModel != nil }
            if filter == .agy, !snapshot.sourceAvailability.agyHistoryRootInstalled { return false }
            guard let kind = filter.sourceKind else { return true }
            return isSourceVisible(kind)
        }
    }

    func hasAnyActiveQuotaSource() -> Bool {
        snapshot.sourceAvailability.isQuotaActive(.ocx) || snapshot.sourceAvailability.isQuotaActive(.agy)
    }

    func sourceSettingsStatus(for source: DataSourceKind) -> (text: String, isError: Bool) {
        if preferences.disabledSources.contains(source)
            || snapshot.sourceAvailability.state(for: source) == .disabled {
            return (QuotaL10n.string("settings.source.status.off", locale: locale), false)
        }
        if snapshot.sourceAvailability.state(for: source) == .notInstalled {
            return (QuotaL10n.string("settings.source.status.not_installed", locale: locale), false)
        }
        if snapshot.clientHistory?.isIncomplete(source) == true
            || source == .splash && (snapshot.reconciledLocalHistory?.unassigned.requests ?? 0) > 0 {
            return (QuotaL10n.string("settings.source.status.partial", locale: locale), false)
        }
        switch source {
        case .ocx:
            if let err = snapshot.ocxAccounts.lastError
                ?? snapshot.ocxUsageToday.lastError
                ?? snapshot.ocxUsageAll.lastError {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        case .agy:
            if snapshot.sourceAvailability.isQuotaActive(.agy),
               let err = snapshot.mergedAgyAccounts.lastError {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            if let err = snapshot.agyTokenHistory.lastError, err != .fileMissing {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            if let err = snapshot.agyHistory.lastError,
               err != .fileMissing || snapshot.agyTokenHistory.value == nil && !snapshot.sourceAvailability.agyQuotaToolInstalled {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        case .codex:
            if let err = snapshot.codexTokenHistory.lastError {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            if let err = snapshot.codexHistory.lastError,
               err != .fileMissing || snapshot.codexTokenHistory.value == nil {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        case .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch:
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        case .claude:
            if let err = snapshot.claudeHistory.lastError,
               err != .fileMissing || snapshot.clientHistory?.hasUsage(.claude) != true {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        case .cursor:
            if let err = snapshot.cursorHistory.lastError {
                return (QuotaL10n.localizeSanitized(err.shortDescription(locale: locale), locale: locale), true)
            }
            return (QuotaL10n.string("settings.source.status.connected", locale: locale), false)
        }
    }

    func setCustomToolPath(_ rawPath: String, for tool: ManagedTool) {
        switch ToolLocator.validateManualPath(rawPath, for: tool) {
        case .empty:
            toolPathErrors[tool] = nil
            saveCustomToolPath(nil, for: tool)
            runToolRedetection(for: tool)
        case .valid(let normalizedPath):
            toolPathErrors[tool] = nil
            saveCustomToolPath(normalizedPath, for: tool)
            runToolRedetection(for: tool)
        case .invalid(let errorMessage):
            toolPathErrors[tool] = errorMessage
            refreshToolDiscoveryInfos(force: false)
        }
    }

    func redetectTool(_ tool: ManagedTool, draftPath: String) {
        switch ToolLocator.validateManualPath(draftPath, for: tool) {
        case .empty:
            toolPathErrors[tool] = nil
            let currentSaved = (tool == .ocx) ? preferences.customOcxPath : preferences.customAgyPath
            if currentSaved != nil {
                saveCustomToolPath(nil, for: tool)
            }
            runToolRedetection(for: tool)
        case .valid(let normalizedPath):
            toolPathErrors[tool] = nil
            let currentSaved = (tool == .ocx) ? preferences.customOcxPath : preferences.customAgyPath
            if normalizedPath != currentSaved {
                saveCustomToolPath(normalizedPath, for: tool)
            }
            runToolRedetection(for: tool)
        case .invalid(let errorMessage):
            toolPathErrors[tool] = errorMessage
            runToolRedetection(for: tool)
        }
    }

    func clearToolPathError(for tool: ManagedTool) {
        toolPathErrors[tool] = nil
    }

    func clearAllToolPathErrors() {
        toolPathErrors.removeAll()
    }

    func refreshToolDiscoveryInfos(force: Bool = false) {
        detailState.refreshToolDiscoveryInfos(force: force)
    }

    private func saveCustomToolPath(_ path: String?, for tool: ManagedTool) {
        preferences.setCustomPath(path, for: tool)
        preferencesStore.save(preferences)
        focusStatus = snapshot.focusStatus(preferences: preferences)
    }

    private func runToolRedetection(for tool: ManagedTool) {
        detailState.runToolRedetection(for: tool)
    }

    func refreshLaunchAtLoginStatus() {
        let status = LaunchAtLoginService.currentStatusSnapshot()
        launchAtLoginAvailable = status.isAvailable
        launchAtLoginRequiresApproval = status.requiresApproval
        if status.isAvailable {
            launchAtLoginEnabled = status.isEnabled
        }
        launchAtLoginError = nil
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        let preStatus = LaunchAtLoginService.currentStatusSnapshot()
        guard preStatus.isAvailable else {
            launchAtLoginAvailable = false
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
            if enabled {
                launchAtLoginError = .requiresApplicationsFolder
            }
            return
        }
        do {
            try LaunchAtLoginService.setEnabled(enabled)
            let postStatus = LaunchAtLoginService.currentStatusSnapshot()
            launchAtLoginAvailable = postStatus.isAvailable
            launchAtLoginEnabled = postStatus.isEnabled
            launchAtLoginRequiresApproval = postStatus.requiresApproval
            if enabled && postStatus.requiresApproval {
                launchAtLoginError = .requiresApproval
            }
            commitPreferences { prefs in
                prefs.launchAtLogin = enabled
            }
        } catch {
            let postStatus = LaunchAtLoginService.currentStatusSnapshot()
            launchAtLoginAvailable = postStatus.isAvailable
            launchAtLoginEnabled = postStatus.isEnabled
            launchAtLoginRequiresApproval = postStatus.requiresApproval
            launchAtLoginError = .failed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
        }
    }

    private func commitPreferences(_ mutate: (inout UserPreferences) -> Void) {
        mutate(&preferences)
        preferencesStore.save(preferences)
        focusStatus = snapshot.focusStatus(preferences: preferences)

        let updatedPrefs = preferences
        Task { [coordinator] in
            await coordinator.updatePreferences(updatedPrefs)
        }
    }

    func isPinned(_ account: QuotaAccount) -> Bool {
        preferences.visiblePinnedIDs(focus: focusStatus).contains(account.id)
    }

    func allAccountsOrdered() -> [QuotaAccount] {
        VisualProviderGroup.allCases.sorted().flatMap { accounts(for: $0) }
    }

    func toggleBackupGroup(_ groupKey: String) {
        if expandedBackupGroups.contains(groupKey) {
            expandedBackupGroups.subtract([groupKey])
        } else {
            expandedBackupGroups.insert(groupKey)
        }
        defaults.set(Array(expandedBackupGroups).sorted(), forKey: DefaultsKey.expandedBackupGroups)
    }

    func toggleOtherGroup() {
        isOtherGroupExpanded.toggle()
        defaults.set(isOtherGroupExpanded, forKey: DefaultsKey.otherGroupExpanded)
    }

    func toggleOtherAccountExpanded(_ accountID: String) {
        if expandedOtherAccountIDs.contains(accountID) {
            expandedOtherAccountIDs.subtract([accountID])
        } else {
            expandedOtherAccountIDs.insert(accountID)
        }
    }

    func handleSystemWake() {
        handleSystemTimeZoneDidChange()
        localController.setAsleep(false)
        clientController.setAsleep(false)
        companionSync.systemDidWake()
        Task { [coordinator] in
            await coordinator.handleSystemWake()
        }
    }

    func handleSystemWillSleep() {
        localController.setAsleep(true)
        clientController.setAsleep(true)
        companionSync.systemWillSleep()
    }

    func handleSystemTimeZoneDidChange() {
        NSTimeZone.resetSystemTimeZone()
        let newIdentifier = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier)?.identifier
            ?? TimeZone.current.identifier
        guard newIdentifier != currentTimeZoneIdentifier else { return }
        currentTimeZoneIdentifier = newIdentifier
        overviewReportCache.reset()
        panelOverviewCache.reset()
        snapshot.prepareCalendarChange(to: currentTimeZone())
        localController.refresh(timeZone: currentTimeZone())
        refreshClientHistory()
        var activeRollingQueries: [UsageQueryKey] = []
        if preferences.menuBarMode == .logoAndTokens {
            activeRollingQueries.append(UsageQueryKey(range: .today, surface: .all))
        }
        if isDetailWindowOpen {
            switch selectedDetailSidebar {
            case .overview:
                activeRollingQueries.append(UsageQueryKey(range: detailOverviewRange, surface: .all))
            case .ocx:
                activeRollingQueries.append(UsageQueryKey(range: detailOcxRange, surface: detailOcxSurface))
            default:
                break
            }
        }
        if isPanelVisible {
            if selectedTab == .usage {
                activeRollingQueries.append(UsageQueryKey(range: selectedUsageRange, surface: .all))
            } else if selectedTab == .quota {
                activeRollingQueries.append(UsageQueryKey(range: .today, surface: .all))
            }
        }
        if isDetailWindowOpen {
            ensureActiveDetailReportCurrent()
        }
        if isPanelVisible {
            let activePanelRange: UsageRange = (selectedTab == .quota) ? .today : selectedUsageRange
            ensurePanelOverviewCurrent(for: activePanelRange)
        }
        Task { [coordinator, activeRollingQueries] in
            await coordinator.handleTimeZoneDidChange(activeRollingOcxQueries: activeRollingQueries)
        }
    }

    func currentTimeZone() -> TimeZone {
        TimeZone(identifier: currentTimeZoneIdentifier)
            ?? TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier)
            ?? .current
    }

    func displayCodexRollout(cutoff: Date?) -> CodexRolloutHistorySummary? {
        let timeZone = currentTimeZone()
        if let cached = displayCodexRolloutCache,
           cached.dataVersion == codexTokenDataVersion,
           cached.cutoff == cutoff,
           cached.timeZoneIdentifier == timeZone.identifier {
            return cached.summary
        }
        let summary = snapshot.codexTokenHistory.value?.reaggregating(cutoffDate: cutoff, timeZone: timeZone)
        displayCodexRolloutCache = DisplayCodexRolloutCacheEntry(
            dataVersion: codexTokenDataVersion,
            cutoff: cutoff,
            timeZoneIdentifier: timeZone.identifier,
            summary: summary
        )
        return summary
    }

    private var isScreenAsleep: Bool = false

    func setScreenAsleep(_ asleep: Bool) {
        isScreenAsleep = asleep
        updatePowerCondition()
    }

    func updatePowerCondition() {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let asleep = isScreenAsleep
        Task { [coordinator] in
            await coordinator.setPowerCondition(isLowPower: lowPower, isScreenAsleep: asleep)
        }
    }

    func refreshAccessibilityFlags() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        differentiateWithoutColor = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
        increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    func checkExpiredResetWindows(now: Date) {
        guard isPanelVisible else { return }

        if let last = lastAutoExpiryRefreshAt, now.timeIntervalSince(last) < 60 {
            return
        }

        let accountsWithFetchTime = ([snapshot.ocxAccounts] + snapshot.agyQuotaStates)
            .filter { !$0.isRefreshing }
            .flatMap { state in
                (state.value ?? []).map { (account: $0, fetchedAt: state.fetchedAt ?? .distantPast) }
            }
        var foundExpiredKey: String?

        for (account, fetchedAt) in accountsWithFetchTime {
            for window in account.primaryWindows + account.secondaryWindows {
                guard let resetAt = window.resetAt, resetAt <= now, fetchedAt < resetAt else { continue }
                let key = "\(account.id):\(window.id):\(SaturatingMath.clampedInt64(from: resetAt.timeIntervalSince1970))"
                if triggeredExpiredWindows[key] == nil {
                    foundExpiredKey = key
                    break
                }
            }
            if foundExpiredKey != nil { break }
        }

        guard let key = foundExpiredKey else { return }
        triggeredExpiredWindows[key] = now
        lastAutoExpiryRefreshAt = now
        Task { [coordinator] in
            await coordinator.refreshQuotaSources(deepProbe: false)
        }
    }

    func panelOverviewCacheKey(for range: UsageRange, now: Date = Date()) -> OverviewCacheKey {
        let tz = currentTimeZone()
        return OverviewCacheKey(
            ocxDataVersion: ocxUsageVersions[range, default: 0],
            localHistory: snapshot.reconciledLocalHistory,
            clientHistory: snapshot.clientHistory,
            codexDataVersion: codexTokenDataVersion,
            claudeDataVersion: claudeDataVersion,
            agyDataVersion: agyTokenDataVersion,
            range: range,
            sourceFilter: .all,
            localDay: TimestampNormalizer.dayString(from: now, timeZone: tz),
            timeZoneIdentifier: tz.identifier,
            codexCutoffTimestamp: effectiveCodexCutoff(timeZone: tz)?.timeIntervalSince1970
        )
    }

    func panelOverviewEntry(for range: UsageRange, expectedKey: OverviewCacheKey) -> PanelOverviewCachedEntry? {
        panelOverviewCache.displayedEntry(for: range, expectedKey: expectedKey)
    }

    func isComputingPanelOverview(for range: UsageRange, expectedKey: OverviewCacheKey? = nil) -> Bool {
        panelOverviewCache.isLoading(for: range, expectedKey: expectedKey)
    }

    func ensurePanelOverviewCurrent(for range: UsageRange, now: Date = Date()) {
        let key = panelOverviewCacheKey(for: range, now: now)
        let availability = snapshot.sourceAvailability
        let ocxReport = availability.isActive(.ocx) ? snapshot.usageState(for: key.range).value : nil
        let codexTokens = availability.isActive(.codex) ? snapshot.codexTokenHistory.value : nil
        let claudeSummary = availability.isActive(.claude) ? snapshot.claudeHistory.value : nil
        let agySummary = availability.isActive(.agy) ? snapshot.agyTokenHistory.value : nil
        let tz = currentTimeZone()
        let fallbackWindow = availability.isActive(.ocx) ? snapshot.ocxUsageToday.value?.snapshotWindowStart : nil

        panelOverviewCache.ensureCurrent(
            key: key,
            ocx: ocxReport,
            codex: codexTokens,
            claude: claudeSummary,
            agy: agySummary,
            now: now,
            timeZone: tz,
            ocxFallbackWindowStart: fallbackWindow,
            ocxAllReport: availability.isActive(.ocx) ? snapshot.ocxUsageAll.value : nil,
            fallbackCodexCutoff: availability.isActive(.ocx) ? snapshot.lastKnownCodexCutoff : nil
        )
    }

    func accounts(for group: VisualProviderGroup) -> [QuotaAccount] {
        FocusAggregator.visibleQuotaAccounts(snapshot.allQuotaAccounts).filter { $0.quotaProvider.visualGroup == group }
    }

    func capacityMultiplier(for account: QuotaAccount) -> Double {
        PlanCapacity.effectiveMultiplier(for: account, overrides: preferences.capacityMultiplierOverrides)
    }

    func planCapacityLine(for account: QuotaAccount) -> String? {
        PlanBadge(account: account).map { badge in
            QuotaL10n.format(
                "quota.plan_capacity_line",
                locale: locale,
                badge.title,
                PlanCapacity.formatMultiplier(capacityMultiplier(for: account))
            )
        }
    }

    func setCapacityMultiplierOverride(_ multiplier: Double?, for accountID: String) {
        commitPreferences { prefs in
            prefs.capacityMultiplierOverrides[accountID] = multiplier.flatMap {
                PlanCapacity.isValidMultiplier($0) ? $0 : nil
            }
        }
    }

    func menuBarContent() -> MenuBarContent {
        let direction = preferences.displayDirection
        let accounts = snapshot.allQuotaAccounts
        let shownGroups = Set(MenuBarIconRenderer.providerGroups.map(\.group))
        let providerReadings = FocusAggregator
            .capacityWeightedReadingsByGroup(
                accounts: accounts,
                focusedIDs: focusStatus.resolvedPinnedIDs,
                capacityMultiplier: capacityMultiplier(for:)
            )
            .filter { shownGroups.contains($0.key) }
        let providerFractions = providerReadings.mapValues { reading in
            direction == .remaining ? reading.bottleneck : 1 - reading.bottleneck
        }
        let averageFraction = providerFractions.isEmpty
            ? nil
            : providerFractions.values.reduce(0, +) / Double(providerFractions.count)
        let todayReport = panelOverviewEntry(for: .today, expectedKey: panelOverviewCacheKey(for: .today))?.report
        let todayTokens = todayReport.flatMap { report in
            report.hasUsage ? report.summary.totalTokens : nil
        }
        return MenuBarContent(
            providerFractions: providerFractions,
            providerReadings: providerReadings,
            averageFraction: averageFraction,
            todayTokens: todayTokens,
            alertLevel: focusStatus.alertLevel,
            direction: direction,
            increaseContrast: increaseContrast
        )
    }

    private func applySnapshot(_ incoming: CoordinatorSnapshot) {
        if let zone = incoming.calendarTimeZoneIdentifier, zone != currentTimeZoneIdentifier { return }
        var resolved = incoming
        resolved.attachLocalUsage(
            model: localController.snapshot, history: clientController.history,
            updatedAt: clientController.updatedAt, disabled: preferences.disabledSources
        )
        let isWaitingForInitialData = !incoming.hasProbedSourceAvailability && !Self.hasAnyCachedContent(incoming)
        if isWaitingForInitialData {
            Self.applyingInitialRefreshingFlags(to: &resolved)
            resolved.applyingDisabledSources(preferences.disabledSources)
        }
        for range in UsageRange.allCases {
            let nextStamp = resolved.usageState(for: range).versionStamp
            if nextStamp != ocxUsageStamps[range] {
                ocxUsageStamps[range] = nextStamp
                ocxUsageVersions[range, default: 0] &+= 1
            }
        }
        for (queryKey, state) in resolved.ocxUsageBySurface {
            let nextStamp = state.versionStamp
            if nextStamp != ocxSurfaceStamps[queryKey] {
                ocxSurfaceStamps[queryKey] = nextStamp
                ocxSurfaceVersions[queryKey, default: 0] &+= 1
            }
        }
        let removedSurfaceKeys = ocxSurfaceStamps.keys.filter { resolved.ocxUsageBySurface[$0] == nil }
        for removed in removedSurfaceKeys {
            ocxSurfaceStamps.removeValue(forKey: removed)
            ocxSurfaceVersions[removed, default: 0] &+= 1
        }
        let nextCodexStamp = resolved.codexTokenHistory.versionStamp
        if nextCodexStamp != codexTokenStamp {
            codexTokenStamp = nextCodexStamp
            codexTokenDataVersion &+= 1
        }
        let nextClaudeStamp = resolved.claudeHistory.versionStamp
        if nextClaudeStamp != claudeStamp {
            claudeStamp = nextClaudeStamp
            claudeDataVersion &+= 1
        }
        let nextAgyStamp = resolved.agyTokenHistory.versionStamp
        if nextAgyStamp != agyTokenStamp {
            agyTokenStamp = nextAgyStamp
            agyTokenDataVersion &+= 1
        }
        snapshot = resolved
        if let selectedSource = selectedDetailSidebar.sourceKind,
           !resolved.sourceAvailability.isActive(selectedSource) {
            selectedDetailSidebar = .overview
        }
        if detailOverviewSourceFilter == .splash, resolved.localModel == nil {
            detailOverviewSourceFilter = .all
        }
        if let filterSource = detailOverviewSourceFilter.sourceKind,
           !resolved.sourceAvailability.isActive(filterSource)
            || (filterSource == .agy && !resolved.sourceAvailability.agyHistoryRootInstalled) {
            detailOverviewSourceFilter = .all
        }
        focusStatus = resolved.focusStatus(preferences: preferences)
        if isDetailWindowOpen {
            ensureActiveDetailReportCurrent()
        }
        let activePanelRange: UsageRange? = isPanelVisible ? (selectedTab == .quota ? .today : selectedUsageRange) : nil
        if let activePanelRange {
            ensurePanelOverviewCurrent(for: activePanelRange)
        }
        if !isWaitingForInitialData, activePanelRange != .today {
            ensurePanelOverviewCurrent(for: .today)
        }
        desktopWidgets.schedule(snapshot: resolved, preferences: preferences, timeZone: currentTimeZone())
        companionSync.stateDidChange()
    }

    private static func makeInitialLoadingSnapshot(preferences: UserPreferences) -> CoordinatorSnapshot {
        var snapshot = CoordinatorSnapshot()
        snapshot.ocxAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.ocxPollIntervalSeconds)
        snapshot.agyAccounts.staleAfterSeconds = CoordinatorSnapshot.accountStaleAfter(for: preferences.agyPollIntervalSeconds)
        applyingInitialRefreshingFlags(to: &snapshot)
        snapshot.attachLocalUsage(model: nil, history: nil, updatedAt: nil, disabled: preferences.disabledSources)
        snapshot.applyingDisabledSources(preferences.disabledSources)
        return snapshot
    }

    private static func applyingInitialRefreshingFlags(to snapshot: inout CoordinatorSnapshot) {
        snapshot.ocxAccounts.isRefreshing = true
        snapshot.agyAccounts.isRefreshing = true
        snapshot.ocxUsageToday.isRefreshing = true
        snapshot.ocxUsage7d.isRefreshing = true
        snapshot.ocxUsage30d.isRefreshing = true
        snapshot.ocxUsageAll.isRefreshing = true
        snapshot.codexTokenHistory.isRefreshing = true
        snapshot.claudeHistory.isRefreshing = true
        snapshot.agyTokenHistory.isRefreshing = true
    }

    private static func hasAnyCachedContent(_ snapshot: CoordinatorSnapshot) -> Bool {
        snapshot.ocxAccounts.value != nil
            || snapshot.ocxAccounts.lastError != nil
            || snapshot.ocxAccounts.fetchedAt != nil
            || snapshot.agyAccounts.value != nil
            || snapshot.agyAccounts.lastError != nil
            || snapshot.agyAccounts.fetchedAt != nil
            || !snapshot.agyExtraAccounts.isEmpty
            || snapshot.ocxUsageToday.value != nil
            || snapshot.ocxUsageToday.lastError != nil
            || snapshot.ocxUsageToday.fetchedAt != nil
            || snapshot.ocxUsage7d.value != nil
            || snapshot.ocxUsage30d.value != nil
            || snapshot.ocxUsageAll.value != nil
            || snapshot.codexTokenHistory.value != nil
            || snapshot.claudeHistory.value != nil
            || snapshot.agyTokenHistory.value != nil
            || snapshot.cursorHistory.value != nil
    }
}

private struct DisplayCodexRolloutCacheEntry {
    let dataVersion: UInt64
    let cutoff: Date?
    let timeZoneIdentifier: String
    let summary: CodexRolloutHistorySummary?
}

enum LaunchAtLoginNotice: Equatable, Sendable {
    case requiresApplicationsFolder
    case requiresApproval
    case failed(String)

    func displayText(locale: Locale) -> String {
        switch self {
        case .requiresApplicationsFolder:
            return QuotaL10n.string("settings.login.error.applications_folder", locale: locale)
        case .requiresApproval:
            return QuotaL10n.string("settings.login.error.requires_approval", locale: locale)
        case .failed(let sanitizedMessage):
            return QuotaL10n.format(
                "settings.login.error.failed",
                locale: locale,
                QuotaL10n.localizeSanitized(sanitizedMessage, locale: locale)
            )
        }
    }
}

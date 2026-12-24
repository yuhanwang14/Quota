import QuotaCore
import SwiftUI

struct SettingsView: View {
    let store: AppStore

    private let intervalSecondsOptions: [TimeInterval] = [5, 10, 30]
    @Environment(\.locale) private var locale

    @State private var editingPath: ManagedTool?
    @State private var showsAdvanced = false
    @State private var confirmsDeletion = false
    @State private var didDelete = false

    var body: some View {
        Form {
            dataSourcesSection
            companionSyncSection
            launchAtLoginSection
            appearanceSection
            focusedAccountsSection
            updatesSection
            advancedSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, store.locale)
        .alert(Text("settings.sync.confirm_title", bundle: .module), isPresented: $confirmsDeletion) {
            Button(role: .cancel) {
            } label: {
                Text("settings.sync.cancel", bundle: .module)
            }
            Button(role: .destructive) {
                guard store.canDeleteCompanionCloudData, store.preferences.companionRecordName != nil else { return }
                store.deleteCompanionCloudData()
            } label: {
                Text("settings.sync.confirm_delete", bundle: .module)
            }
        } message: {
            Text("settings.sync.confirm_message", bundle: .module)
        }
        .onChange(of: store.companionSyncStatus) { old, new in
            didDelete = old == .deleting && new == .off
        }
        .onAppear {
            store.clearAllToolPathErrors()
            store.refreshLaunchAtLoginStatus()
            store.refreshToolDiscoveryInfos()
            store.refreshUpdateEligibility()
        }
        .onDisappear {
            store.clearAllToolPathErrors()
        }
    }

    private var dataSourcesSection: some View {
        let sources = DataSourceKind.allCases.filter {
            !DataSourceKind.localAdditions.contains($0) || !store.isSourceEnabled($0)
                || ($0 == .splash ? store.snapshot.localModel != nil : store.snapshot.clientHistory?.hasUsage($0) == true)
        }
        return Section {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sources.enumerated()), id: \.element.id) { idx, source in
                    if idx > 0 {
                        HairlineDivider()
                    }
                    sourceRow(source)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 14) {
                Text("settings.title", bundle: .module)
                    .font(.title.bold())
                    .foregroundStyle(.primary)
                Text("settings.section.data_sources", bundle: .module)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .textCase(nil)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
    }

    private func sourceRow(_ source: DataSourceKind) -> some View {
        let status = store.sourceSettingsStatus(for: source)
        let tool: ManagedTool? = switch source {
        case .ocx: .ocx
        case .agy: .agy
        default: nil
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                SourceLogoView(logo: SourceLogo.forSource(source), size: 16)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(source.localizedDisplayName)
                    .fontWeight(.medium)
                    .fixedSize()
                Spacer(minLength: 0)
                if let tool, store.isSourceEnabled(source),
                   store.toolDiscoveryInfos[tool]?.method == .notFound
                    || store.snapshot.sourceAvailability.state(for: source) == .notInstalled
                    || editingPath == tool {
                    if editingPath != tool {
                        Button {
                            store.redetectTool(tool, draftPath: savedPath(for: tool) ?? "")
                        } label: {
                            Text("settings.paths.redetect", bundle: .module)
                        }
                        .controlSize(.small)
                    }
                    Button {
                        editingPath = editingPath == tool ? nil : tool
                    } label: {
                        Text(editingPath == tool ? "common.collapse" : "settings.paths.edit", bundle: .module)
                    }
                    .controlSize(.small)
                }
                if !status.isError {
                    Text(verbatim: status.text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Toggle(isOn: Binding(
                    get: { store.isSourceEnabled(source) },
                    set: {
                        if !$0, editingPath == tool { editingPath = nil }
                        store.setSourceEnabled(source, $0)
                    }
                )) {
                    Text(source.localizedDisplayName)
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            if status.isError {
                Label {
                    Text(verbatim: status.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .font(.callout)
            }

            if let tool, editingPath == tool {
                pathEditor(for: tool)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    private var appearanceSection: some View {
        Section {
            Picker(selection: Binding(
                get: { store.preferences.displayDirection },
                set: { store.setDisplayDirection($0) }
            )) {
                ForEach(QuotaDisplayDirection.allCases, id: \.self) { direction in
                    Text(direction.localizedTitle).tag(direction)
                }
            } label: {
                Text("settings.appearance.display_direction", bundle: .module)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 10) {
                Text("settings.appearance.menu_bar_style", bundle: .module)
                let menuBarContent = store.menuBarContent()
                let options = ForEach(MenuBarMode.allCases, id: \.self) { mode in
                    menuBarModeOption(mode, content: menuBarContent)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        options
                    }
                    .frame(minWidth: 548)
                    LazyVGrid(columns: [GridItem(), GridItem()], spacing: 8) {
                        options
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("settings.section.appearance", bundle: .module)
        }
    }

    private func menuBarModeOption(_ mode: MenuBarMode, content: MenuBarContent) -> some View {
        let isSelected = store.preferences.menuBarMode == mode
        let image = MenuBarIconRenderer.image(for: mode, content: content)
        let title = MenuBarIconRenderer.title(for: mode, content: content)
        return Button {
            store.setMenuBarMode(mode)
        } label: {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(nsImage: image)
                        .renderingMode(image.isTemplate ? .template : .original)
                    if !title.isEmpty {
                        Text(verbatim: title)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )

                Text(mode.localizedTitle)
                    .font(.callout)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.localizedTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func capacityMenu(for account: QuotaAccount) -> some View {
        let automatic = PlanCapacity.automaticMultiplier(for: account)
        let override = store.preferences.capacityMultiplierOverrides[account.id]
        let planText = PlanBadge(account: account)?.title ?? QuotaL10n.string("common.unknown", locale: locale)
        return Menu {
            Picker(selection: Binding(
                get: { override },
                set: { store.setCapacityMultiplierOverride($0, for: account.id) }
            )) {
                Text(QuotaL10n.resource("settings.accounts.capacity_auto", defaultValue: "Auto by Plan (\(PlanCapacity.formatMultiplier(automatic)))"))
                    .tag(Double?.none)
                Divider()
                ForEach(PlanCapacity.selectableMultipliers, id: \.self) { multiplier in
                    Text(verbatim: PlanCapacity.formatMultiplier(multiplier)).tag(Double?.some(multiplier))
                }
            } label: {
                Text("settings.accounts.capacity_multiplier", bundle: .module)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(verbatim: PlanCapacity.formatMultiplier(override ?? automatic))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .hoverCard(QuotaL10n.format(
            "settings.accounts.capacity_tooltip",
            locale: locale,
            planText,
            PlanCapacity.formatMultiplier(automatic)
        ))
    }

    private var focusedAccountsSection: some View {
        let accounts = store.allAccountsOrdered()
        let rings = accounts.filter { MenuBarIconRenderer.ringLabel(for: $0) != nil }
        let others = accounts.filter { MenuBarIconRenderer.ringLabel(for: $0) == nil }
        return Section {
            if accounts.isEmpty {
                Text("settings.accounts.empty", bundle: .module)
                    .foregroundStyle(.secondary)
            } else {
                accountGroup(rings, title: QuotaL10n.resource("settings.accounts.rings"))
                accountGroup(others, title: QuotaL10n.resource("settings.accounts.outside_rings"))
            }
            if store.preferences.hasCustomizedPins {
                HStack {
                    Text("settings.accounts.rule.custom", bundle: .module)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        store.resetPinsToDefault()
                    } label: {
                        Text("settings.accounts.reset_default", bundle: .module)
                    }
                }
            }
        } header: {
            HStack {
                Text("settings.section.menu_bar_accounts", bundle: .module)
                Spacer()
                if !accounts.isEmpty && !store.preferences.hasCustomizedPins {
                    Text("settings.accounts.rule.default", bundle: .module)
                        .foregroundStyle(.secondary)
                        .hoverCard(QuotaL10n.string("settings.accounts.rule.default.tooltip", locale: locale))
                }
            }
        }
    }

    @ViewBuilder
    private func accountGroup(_ accounts: [QuotaAccount], title: LocalizedStringResource) -> some View {
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(accounts) { account in
                    if account.id != accounts.first?.id {
                        HairlineDivider()
                    }
                    accountRow(account)
                }
            }
            .padding(.vertical, 3)
        }
    }

    private func accountRow(_ account: QuotaAccount) -> some View {
        let eligible = !account.isBalanceOrUnlimitedOrDisabledOnly
        let pinned = eligible && store.isPinned(account)
        let ring = MenuBarIconRenderer.ringLabel(for: account)
        let group = account.quotaProvider.visualGroup
        let service = account.quotaProvider.quotaService?.displayName(locale: locale) ?? group.displayTitle(locale: locale)
        let name = QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: locale), locale: locale)
        let identity = HStack(spacing: 7) {
            Image(systemName: pinned ? "star.fill" : "star")
                .foregroundStyle(pinned ? .orange : .secondary)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
            if let badge = PlanBadge(account: account) {
                PlanBadgeView(
                    badge: badge,
                    reduceTransparency: store.reduceTransparency,
                    differentiateWithoutColor: store.differentiateWithoutColor,
                    increaseContrast: store.increaseContrast
                )
            }
            if let disambig = account.localizedDisambiguator(locale: locale), !disambig.isEmpty, disambig != ring {
                Text(verbatim: QuotaL10n.localizeSanitized(disambig, locale: locale))
                    .foregroundStyle(.secondary)
            }
            if let slot = account.localizedSlotTag(locale: locale), !slot.isEmpty {
                Text(verbatim: slot)
                    .foregroundStyle(.secondary)
            }
            if account.isActive {
                Text("settings.accounts.active", bundle: .module)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.tint.opacity(0.12), in: Capsule())
            }
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            if eligible, ring != nil {
                DisclosureGroup {
                    LabeledContent {
                        capacityMenu(for: account)
                    } label: {
                        Text("settings.accounts.capacity_multiplier", bundle: .module)
                    }
                    .padding(.leading, 38)
                    .padding(.vertical, 5)
                } label: {
                    identity
                }
            } else {
                identity
                    .padding(.leading, 16)
            }
            Spacer(minLength: 0)
            if !pinned && store.focusStatus.resolvedPinnedIDs.contains(account.id) {
                Text("settings.accounts.rule.default", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: ring ?? service)
                .foregroundStyle(.secondary)
            if !eligible {
                Text("settings.accounts.excluded", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            Toggle(isOn: Binding(
                get: { eligible && store.isPinned(account) },
                set: { store.setPinned(account.id, pinned: $0) }
            )) {
                Text(verbatim: name)
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!eligible)
        }
        .font(.callout)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    private var advancedSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showsAdvanced) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("settings.section.refresh_interval", bundle: .module)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    intervalPickers
                    HairlineDivider()
                    Text("settings.section.tool_paths", bundle: .module)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach([ManagedTool.ocx, .agy], id: \.self) { tool in
                        if editingPath != tool {
                            pathEditor(for: tool)
                        }
                    }
                }
                .padding(.top, 6)
                .padding(.leading, 14)
            } label: {
                HStack {
                    Text("settings.section.advanced", bundle: .module)
                        .fontWeight(.semibold)
                    Spacer()
                    if !showsAdvanced {
                        Text("settings.advanced.summary", bundle: .module)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var intervalPickers: some View {
        Group {
            Picker(selection: Binding(
                get: { nearestInterval(store.preferences.ocxPollIntervalSeconds, among: intervalSecondsOptions, defaultSeconds: 10) },
                set: { store.setOcxPollInterval($0) }
            )) {
                ForEach(intervalSecondsOptions, id: \.self) { seconds in
                    Text(QuotaL10n.resource("settings.interval.seconds", defaultValue: "\(Int64(seconds)) sec")).tag(seconds)
                }
            } label: {
                Text("settings.poll.ocx_quota", bundle: .module)
            }

            Picker(selection: Binding(
                get: { nearestInterval(store.preferences.agyPollIntervalSeconds, among: intervalSecondsOptions, defaultSeconds: 30) },
                set: { store.setAgyPollInterval($0) }
            )) {
                ForEach(intervalSecondsOptions, id: \.self) { seconds in
                    Text(QuotaL10n.resource("settings.interval.seconds", defaultValue: "\(Int64(seconds)) sec")).tag(seconds)
                }
            } label: {
                Text("settings.poll.agy_quota", bundle: .module)
            }
        }
    }

    private func savedPath(for tool: ManagedTool) -> String? {
        tool == .ocx ? store.preferences.customOcxPath : store.preferences.customAgyPath
    }

    private func pathEditor(for tool: ManagedTool) -> some View {
        ToolPathSettingRow(
            titleResource: tool == .ocx ? QuotaL10n.resource("settings.paths.ocx") : QuotaL10n.resource("settings.paths.agy"),
            isEnabled: store.isSourceEnabled(tool == .ocx ? .ocx : .agy),
            savedCustomPath: savedPath(for: tool),
            discoveryInfo: store.toolDiscoveryInfos[tool],
            validationError: store.toolPathErrors[tool],
            onCommitPath: { store.setCustomToolPath($0, for: tool) },
            onRedetect: { store.redetectTool(tool, draftPath: $0) },
            onClearError: { store.clearToolPathError(for: tool) }
        )
    }

    private var launchAtLoginSection: some View {
        Section {
            Picker(selection: Binding(
                get: { store.preferences.appLanguage },
                set: { store.setAppLanguage($0) }
            )) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    languageOptionText(for: language)
                        .tag(language)
                }
            } label: {
                Text("settings.language.title", bundle: .module)
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )) {
                    Text("settings.login.open_at_login", bundle: .module)
                }

                if let error = store.launchAtLoginError {
                    Text(verbatim: error.displayText(locale: locale))
                        .font(.system(size: 11))
                        .foregroundStyle(store.launchAtLoginRequiresApproval ? .orange : .red)
                }
            }
        } header: {
            Text("settings.section.system", bundle: .module)
        }
    }

    private func languageOptionText(for language: AppLanguage) -> Text {
        switch language {
        case .system:
            Text("settings.language.system", bundle: .module)
        case .english:
            Text("settings.language.english", bundle: .module)
        case .simplifiedChinese:
            Text("settings.language.simplified_chinese", bundle: .module)
        }
    }

    private var updatesSection: some View {
        Section {
            LabeledContent {
                Text(verbatim: store.currentAppVersion)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } label: {
                Text("settings.updates.current_version", bundle: .module)
            }

            Toggle(isOn: Binding(
                get: { store.preferences.automaticallyChecksForUpdates },
                set: { store.setAutomaticallyChecksForUpdates($0) }
            )) {
                Text("settings.updates.auto_check", bundle: .module)
            }

            Toggle(isOn: Binding(
                get: { store.preferences.automaticallyInstallsUpdates },
                set: { store.setAutomaticallyInstallsUpdates($0) }
            )) {
                Text("settings.updates.auto_install", bundle: .module)
            }
            .disabled(!store.preferences.automaticallyChecksForUpdates)

            HStack(spacing: 10) {
                Button {
                    store.checkForUpdatesManually()
                } label: {
                    Text("settings.updates.check_now", bundle: .module)
                }
                .disabled(store.isUpdateBusy)

                Spacer(minLength: 8)

                updateStatusView
            }
        } header: {
            Text("settings.section.updates", bundle: .module)
        }
    }

    private var companionSyncSection: some View {
        let status = store.companionSyncStatus
        return Section {
            Toggle(isOn: Binding(
                get: { store.preferences.companionSyncEnabled },
                set: { store.setCompanionSyncEnabled($0) }
            )) {
                Text(status == .localBuild ? "settings.sync.preference" : "settings.sync.auto_sync", bundle: .module)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if status.isError {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: syncStatusText(status, now: context.date))
                            .foregroundStyle(status.isError ? .primary : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .disabled(status == .deleting)

            if !didDelete, status != .localBuild, store.preferences.companionRecordName != nil {
                HStack {
                    Button(role: .destructive) {
                        confirmsDeletion = true
                    } label: {
                        Label {
                            if case .deletionFailed = status {
                                Text("settings.sync.retry_deletion", bundle: .module)
                            } else {
                                Text("settings.sync.delete_cloud", bundle: .module)
                            }
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                    .disabled(!store.canDeleteCompanionCloudData)
                    Spacer()
                    if status == .deleting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
        } header: {
            Text("settings.section.sync_iphone", bundle: .module)
        }
    }

    private func syncStatusText(_ status: CompanionSyncStatus, now: Date) -> String {
        let text = QuotaL10n.localizeSanitized(status.displayText(now: now, locale: locale), locale: locale)
        if case .deletionFailed = status {
            return QuotaL10n.format("settings.sync.failed_and_off", locale: locale, text)
        }
        if didDelete && status == .off {
            return QuotaL10n.string("settings.sync.deleted", locale: locale)
        }
        return text
    }

    @ViewBuilder
    private var updateStatusView: some View {
        let isEligible = store.updateEligibility.isEligible
        switch store.updateStatus {
        case .idle:
            if !isEligible {
                Text("settings.updates.local_build", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .upToDate:
            Text("settings.updates.up_to_date", bundle: .module)
                .foregroundStyle(.secondary)
        case .available(let version), .readyToInstall(let version):
            if isEligible {
                HStack(spacing: 8) {
                    Text(QuotaL10n.resource("settings.updates.available_version", defaultValue: "v\(version.displayString) Available"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button {
                        store.installAvailableUpdate()
                    } label: {
                        Text("settings.updates.install_now", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else {
                HStack(spacing: 6) {
                    Text(QuotaL10n.resource("settings.updates.available_version", defaultValue: "v\(version.displayString) Available"))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text("settings.updates.local_build", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            }
        case .downloading:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("settings.updates.downloading", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("settings.updates.installing", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        case .failed(let failure):
            let message = failure.displayText(locale: locale)
            Text(verbatim: message)
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func nearestInterval(_ current: TimeInterval, among choices: [TimeInterval], defaultSeconds: TimeInterval) -> TimeInterval {
        guard current.isFinite else {
            return defaultSeconds
        }
        if choices.contains(current) {
            return current
        }
        return choices.min(by: { abs($0 - current) < abs($1 - current) }) ?? defaultSeconds
    }
}

private struct ToolPathSettingRow: View {
    let titleResource: LocalizedStringResource
    let isEnabled: Bool
    let savedCustomPath: String?
    let discoveryInfo: ToolDiscoveryInfo?
    let validationError: LocalizedStringResource?
    let onCommitPath: (String) -> Void
    let onRedetect: (String) -> Void
    let onClearError: () -> Void

    @State private var draftPath: String = ""
    @FocusState private var isFocused: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(titleResource)
                    .frame(minWidth: 70, alignment: .leading)
                    .fixedSize()

                let detectedPrompt = isEnabled
                    ? ((savedCustomPath ?? discoveryInfo?.resolvedPath).map { DiagnosticsFormatter.sanitizedPathDisplay($0, locale: locale) }
                        ?? QuotaL10n.string("common.not_detected", locale: locale))
                    : QuotaL10n.string("common.off", locale: locale)
                TextField(text: $draftPath, prompt: Text(verbatim: detectedPrompt).foregroundStyle(.secondary)) {
                    Text(titleResource)
                }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($isFocused)
                    .hoverCard(QuotaL10n.string("settings.paths.placeholder_tooltip", locale: locale))
                    .onSubmit {
                        commitDraft()
                    }

                if savedCustomPath != nil || !draftPath.isEmpty {
                    Button {
                        draftPath = ""
                        onCommitPath("")
                    } label: {
                        Text("settings.paths.clear", bundle: .module)
                    }
                    .controlSize(.small)
                }

                Button {
                    let trimmed = draftPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    onRedetect(trimmed.isEmpty ? (savedCustomPath ?? "") : trimmed)
                } label: {
                    Text("settings.paths.redetect", bundle: .module)
                }
                .controlSize(.small)
                .disabled(!isEnabled)
            }

            if let validationError {
                Text(verbatim: QuotaL10n.localizeSanitized(AppLocalization.string(validationError, locale: locale), locale: locale))
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            HStack(spacing: 12) {
                if !isEnabled {
                    Text("common.off", bundle: .module)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let info = discoveryInfo, let path = info.resolvedPath {
                    let pathDisplay = DiagnosticsFormatter.sanitizedPathDisplay(path, locale: locale)
                    Text(QuotaL10n.resource("settings.paths.active", defaultValue: "Active: \(pathDisplay)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    Text(info.method.localizedTitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else if discoveryInfo == nil {
                    Text("settings.paths.detecting", bundle: .module)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .disabled(!isEnabled)
        .onChange(of: savedCustomPath) { _, _ in
            draftPath = ""
        }
        .onChange(of: isFocused) { wasFocused, nowFocused in
            if wasFocused && !nowFocused {
                commitDraft()
            }
        }
    }

    private func commitDraft() {
        let trimmed = draftPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != savedCustomPath {
            onCommitPath(trimmed)
        } else {
            draftPath = ""
            if validationError != nil { onClearError() }
        }
    }
}

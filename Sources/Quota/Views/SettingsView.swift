import QuotaCore
import SwiftUI

struct SettingsView: View {
    let store: AppStore

    private let intervalSecondsOptions: [TimeInterval] = [5, 10, 30]
    @Environment(\.locale) private var locale

    var body: some View {
        Form {
            dataSourcesSection
            appearanceSection
            focusedAccountsSection
            refreshIntervalSection
            toolPathsSection
            launchAtLoginSection
            companionSyncSection
            updatesSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, store.locale)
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
        Section {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(DataSourceKind.allCases.enumerated()), id: \.element.id) { idx, source in
                    if idx > 0 {
                        HairlineDivider()
                    }
                    let status = store.sourceSettingsStatus(for: source)
                    HStack(spacing: 10) {
                        SourceLogoView(logo: SourceLogo.forSource(source), size: 16)
                            .frame(width: 18, height: 18)

                        Text(source.localizedDisplayName)
                            .font(.system(size: 13, weight: .medium))

                        Spacer()

                        Text(verbatim: status.text)
                            .font(.system(size: 12))
                            .foregroundStyle(status.isError ? Color.orange : Color.secondary)
                            .lineLimit(1)

                        Toggle(isOn: Binding(
                            get: { store.isSourceEnabled(source) },
                            set: { store.setSourceEnabled(source, $0) }
                        )) {
                            Text(source.localizedDisplayName)
                        }
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 14) {
                Text("settings.title", bundle: .module)
                    .font(.system(size: 20, weight: .semibold))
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
                HStack(spacing: 10) {
                    ForEach(MenuBarMode.allCases, id: \.self) { mode in
                        menuBarModeOption(mode, content: menuBarContent)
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
        let isChinese = AppLocalization.resolvedLanguageCode(for: locale) == "zh-Hans"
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
                    .font(.system(size: 11.5))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(isChinese ? 0.75 : 1.0)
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

        return Section {
            if accounts.isEmpty {
                Text("settings.accounts.empty", bundle: .module)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(accounts.enumerated()), id: \.element.id) { idx, account in
                        if idx > 0 {
                            HairlineDivider()
                        }
                        let isEligible = !account.isBalanceOrUnlimitedOrDisabledOnly
                        HStack(spacing: 8) {
                            Image(systemName: (isEligible && store.isPinned(account)) ? "star.fill" : "star")
                                .font(.system(size: 11))
                                .foregroundStyle((isEligible && store.isPinned(account)) ? .orange : .secondary)

                            Text(verbatim: QuotaL10n.sanitizeDisplay(account.localizedDisplayName(locale: locale), locale: locale))
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)

                            if let badge = PlanBadge(account: account) {
                                PlanBadgeView(
                                    badge: badge,
                                    reduceTransparency: store.reduceTransparency,
                                    differentiateWithoutColor: store.differentiateWithoutColor,
                                    increaseContrast: store.increaseContrast
                                )
                            }

                            if let disambig = account.localizedDisambiguator(locale: store.locale), !disambig.isEmpty {
                                Text(verbatim: QuotaL10n.localizeSanitized(disambig, locale: locale))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            if let slot = account.localizedSlotTag(locale: store.locale), !slot.isEmpty {
                                Text(verbatim: slot)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                            }

                            Text(account.provider.visualGroup.localizedTitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)

                            if account.isActive {
                                Text("settings.accounts.active", bundle: .module)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.12)))
                            }

                            Spacer(minLength: 6)

                            if isEligible {
                                capacityMenu(for: account)
                            }

                            if !isEligible {
                                Text("settings.accounts.excluded", bundle: .module)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }

                            Toggle(isOn: Binding(
                                get: { isEligible && store.isPinned(account) },
                                set: { newValue in
                                    guard isEligible else { return }
                                    store.setPinned(account.id, pinned: newValue)
                                }
                            )) {
                                Text(verbatim: account.localizedDisplayName(locale: locale))
                            }
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(!isEligible)
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 4)
                    }
                }
            }

            HStack {
                Text(store.preferences.hasCustomizedPins ? "settings.accounts.rule.custom" : "settings.accounts.rule.default", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .hoverCard(QuotaL10n.string(
                        store.preferences.hasCustomizedPins ? "settings.accounts.rule.custom.tooltip" : "settings.accounts.rule.default.tooltip",
                        locale: locale
                    ))
                Spacer()
                Button {
                    store.resetPinsToDefault()
                } label: {
                    Text("settings.accounts.reset_default", bundle: .module)
                }
                .disabled(!store.preferences.hasCustomizedPins)
            }
        } header: {
            Text("settings.section.menu_bar_accounts", bundle: .module)
        }
    }

    private var refreshIntervalSection: some View {
        Section {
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
        } header: {
            Text("settings.section.refresh_interval", bundle: .module)
        }
    }

    private var toolPathsSection: some View {
        Section {
            ToolPathSettingRow(
                tool: .ocx,
                titleResource: QuotaL10n.resource("settings.paths.ocx"),
                isEnabled: store.isSourceEnabled(.ocx),
                savedCustomPath: store.preferences.customOcxPath,
                discoveryInfo: store.toolDiscoveryInfos[.ocx],
                validationError: store.toolPathErrors[.ocx],
                onCommitPath: { store.setCustomToolPath($0, for: .ocx) },
                onRedetect: { store.redetectTool(.ocx, draftPath: $0) },
                onClearError: { store.clearToolPathError(for: .ocx) }
            )

            ToolPathSettingRow(
                tool: .agy,
                titleResource: QuotaL10n.resource("settings.paths.agy"),
                isEnabled: store.isSourceEnabled(.agy),
                savedCustomPath: store.preferences.customAgyPath,
                discoveryInfo: store.toolDiscoveryInfos[.agy],
                validationError: store.toolPathErrors[.agy],
                onCommitPath: { store.setCustomToolPath($0, for: .agy) },
                onRedetect: { store.redetectTool(.agy, draftPath: $0) },
                onClearError: { store.clearToolPathError(for: .agy) }
            )
        } header: {
            Text("settings.section.tool_paths", bundle: .module)
        }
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
        Section {
            Toggle(isOn: Binding(
                get: { store.preferences.companionSyncEnabled },
                set: { store.setCompanionSyncEnabled($0) }
            )) {
                Text("settings.sync.auto_sync", bundle: .module)
            }

            if store.localModel != nil {
                Toggle(isOn: Binding(
                    get: { store.localModelRemoteControlEnabled },
                    set: { store.localModelRemoteControlEnabled = $0 }
                )) {
                    Text("settings.sync.local_model_control", bundle: .module)
                }
                .disabled(!store.preferences.companionSyncEnabled)
            }

            HStack(spacing: 10) {
                Button {
                    store.deleteCompanionCloudData()
                } label: {
                    Text("settings.sync.delete_cloud", bundle: .module)
                }
                .disabled(!store.canDeleteCompanionCloudData)

                Spacer(minLength: 8)

                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let status = store.companionSyncStatus
                    let text = QuotaL10n.localizeSanitized(status.displayText(now: context.date, locale: locale), locale: locale)
                    Text(verbatim: text)
                        .font(.system(size: 12))
                        .foregroundStyle(status.isError ? Color.orange : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .hoverCard(text)
                }
            }
        } header: {
            Text("settings.section.sync_iphone", bundle: .module)
        }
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
                .lineLimit(1)
                .truncationMode(.tail)
                .hoverCard(message)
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
    let tool: ManagedTool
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
                    .frame(width: 74, alignment: .leading)

                let detectedPrompt = isEnabled
                    ? (discoveryInfo?.resolvedPath.map { DiagnosticsFormatter.sanitizedPathDisplay($0, locale: locale) }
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
                        onCommitPath(draftPath)
                    }

                if !draftPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        draftPath = ""
                        onCommitPath("")
                    } label: {
                        Text("settings.paths.clear", bundle: .module)
                    }
                    .controlSize(.small)
                }

                Button {
                    onRedetect(draftPath)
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
                } else if let info = discoveryInfo {
                    let pathDisplay = info.resolvedPath.map { DiagnosticsFormatter.sanitizedPathDisplay($0, locale: locale) }
                        ?? QuotaL10n.string("common.not_detected", locale: locale)
                    Text(QuotaL10n.resource("settings.paths.active", defaultValue: "Active: \(pathDisplay)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Text(info.method.localizedTitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    Text("settings.paths.detecting", bundle: .module)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            draftPath = savedCustomPath ?? ""
        }
        .onChange(of: savedCustomPath) { _, newValue in
            let next = newValue ?? ""
            if !isFocused && draftPath != next {
                draftPath = next
            }
        }
        .onChange(of: isFocused) { wasFocused, nowFocused in
            if wasFocused && !nowFocused {
                let trimmed = draftPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let savedTrimmed = (savedCustomPath ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed != savedTrimmed {
                    onCommitPath(draftPath)
                } else if validationError != nil {
                    onClearError()
                }
            }
        }
    }
}

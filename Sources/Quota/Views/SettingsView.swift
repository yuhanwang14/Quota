import QuotaCore
import SwiftUI

struct SettingsView: View {
    let store: AppStore

    private let intervalOptions: [(label: String, seconds: TimeInterval)] = [
        ("5 秒", 5),
        ("10 秒", 10),
        ("30 秒", 30)
    ]

    var body: some View {
        Form {
            appearanceSection
            focusedAccountsSection
            refreshIntervalSection
            toolPathsSection
            launchAtLoginSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            store.clearAllToolPathErrors()
            store.refreshLaunchAtLoginStatus()
            store.refreshToolDiscoveryInfos()
        }
        .onDisappear {
            store.clearAllToolPathErrors()
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("显示方向", selection: Binding(
                get: { store.preferences.displayDirection },
                set: { store.setDisplayDirection($0) }
            )) {
                ForEach(QuotaDisplayDirection.allCases, id: \.self) { direction in
                    Text(direction.displayTitle).tag(direction)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 10) {
                Text("菜单栏样式")
                let menuBarContent = store.menuBarContent()
                HStack(spacing: 10) {
                    ForEach(MenuBarMode.allCases, id: \.self) { mode in
                        menuBarModeOption(mode, content: menuBarContent)
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            VStack(alignment: .leading, spacing: 14) {
                Text("设置")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                Text("显示与菜单栏")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .textCase(nil)
            .padding(.top, 4)
            .padding(.bottom, 2)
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
                        Text(title)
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

                Text(mode.displayTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isSelected ? .primary : .secondary)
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
        .accessibilityLabel(mode.displayTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func capacityMenu(for account: QuotaAccount) -> some View {
        let automatic = PlanCapacity.automaticMultiplier(for: account)
        let override = store.preferences.capacityMultiplierOverrides[account.id]
        let planText = PlanBadge(account: account)?.title ?? "未知"
        return Menu {
            Picker("容量倍数", selection: Binding(
                get: { override },
                set: { store.setCapacityMultiplierOverride($0, for: account.id) }
            )) {
                Text("按套餐自动（\(PlanCapacity.formatMultiplier(automatic))）").tag(Double?.none)
                Divider()
                ForEach(PlanCapacity.selectableMultipliers, id: \.self) { multiplier in
                    Text(PlanCapacity.formatMultiplier(multiplier)).tag(Double?.some(multiplier))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(PlanCapacity.formatMultiplier(override ?? automatic))
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .hoverCard("容量倍数\n套餐：\(planText)\n按套餐自动：\(PlanCapacity.formatMultiplier(automatic))")
    }

    private var focusedAccountsSection: some View {
        let accounts = store.allAccountsOrdered()

        return Section {
            if accounts.isEmpty {
                Text("尚未加载账号列表")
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

                            Text(account.displayName)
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

                            if let disambig = account.disambiguator, !disambig.isEmpty {
                                Text(disambig)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            if let slot = account.slotTag, !slot.isEmpty {
                                Text(slot)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                            }

                            Text(account.provider.visualGroup.displayTitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)

                            if account.isActive {
                                Text("在用")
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
                                Text("不参与")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }

                            Toggle("", isOn: Binding(
                                get: { isEligible && store.isPinned(account) },
                                set: { newValue in
                                    guard isEligible else { return }
                                    store.setPinned(account.id, pinned: newValue)
                                }
                            ))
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
                Text(store.preferences.hasCustomizedPins ? "自定义星标" : "默认规则")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .hoverCard(store.preferences.hasCustomizedPins ? "当前使用自定义星标规则" : "默认规则：主力在用 + Gemini")
                Spacer()
                Button("恢复默认规则") {
                    store.resetPinsToDefault()
                }
                .disabled(!store.preferences.hasCustomizedPins)
            }
        } header: {
            Text("菜单栏关注的账号")
        }
    }

    private var refreshIntervalSection: some View {
        Section("后台刷新间隔") {
            Picker("ocx 额度", selection: Binding(
                get: { nearestInterval(store.preferences.ocxPollIntervalSeconds, among: intervalOptions.map(\.seconds), defaultSeconds: 10) },
                set: { store.setOcxPollInterval($0) }
            )) {
                ForEach(intervalOptions, id: \.seconds) { option in
                    Text(option.label).tag(option.seconds)
                }
            }

            Picker("Antigravity 额度", selection: Binding(
                get: { nearestInterval(store.preferences.agyPollIntervalSeconds, among: intervalOptions.map(\.seconds), defaultSeconds: 30) },
                set: { store.setAgyPollInterval($0) }
            )) {
                ForEach(intervalOptions, id: \.seconds) { option in
                    Text(option.label).tag(option.seconds)
                }
            }
        }
    }

    private var toolPathsSection: some View {
        Section("工具路径") {
            ToolPathSettingRow(
                tool: .ocx,
                title: "ocx 路径",
                savedCustomPath: store.preferences.customOcxPath,
                discoveryInfo: store.toolDiscoveryInfos[.ocx],
                validationError: store.toolPathErrors[.ocx],
                onCommitPath: { store.setCustomToolPath($0, for: .ocx) },
                onRedetect: { store.redetectTool(.ocx, draftPath: $0) },
                onClearError: { store.clearToolPathError(for: .ocx) }
            )

            ToolPathSettingRow(
                tool: .agy,
                title: "agy 路径",
                savedCustomPath: store.preferences.customAgyPath,
                discoveryInfo: store.toolDiscoveryInfos[.agy],
                validationError: store.toolPathErrors[.agy],
                onCommitPath: { store.setCustomToolPath($0, for: .agy) },
                onRedetect: { store.redetectTool(.agy, draftPath: $0) },
                onClearError: { store.clearToolPathError(for: .agy) }
            )
        }
    }

    private var launchAtLoginSection: some View {
        Section("系统") {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("开机启动", isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                ))

                if let error = store.launchAtLoginError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(store.launchAtLoginRequiresApproval ? .orange : .red)
                }
            }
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
    let title: String
    let savedCustomPath: String?
    let discoveryInfo: ToolDiscoveryInfo?
    let validationError: String?
    let onCommitPath: (String) -> Void
    let onRedetect: (String) -> Void
    let onClearError: () -> Void

    @State private var draftPath: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                    .frame(width: 68, alignment: .leading)

                let detectedPrompt = discoveryInfo?.resolvedPath.map { DiagnosticsFormatter.sanitizePath($0) } ?? "未检测到"
                TextField("", text: $draftPath, prompt: Text(detectedPrompt).foregroundStyle(.secondary))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($isFocused)
                    .hoverCard("留空自动探测可执行路径")
                    .onSubmit {
                        onCommitPath(draftPath)
                    }

                if !draftPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("清除") {
                        draftPath = ""
                        onCommitPath("")
                    }
                    .controlSize(.small)
                }

                Button("重新探测") {
                    onRedetect(draftPath)
                }
                .controlSize(.small)
            }

            if let validationError {
                Text(validationError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            HStack(spacing: 12) {
                if let info = discoveryInfo {
                    let pathDisplay = info.resolvedPath.map { DiagnosticsFormatter.sanitizePath($0) } ?? "未检测到"
                    Text("当前生效：\(pathDisplay)")
                        .font(.system(size: 11))
                        .foregroundStyle(info.resolvedPath == nil ? Color.orange : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Text(info.method.rawValue)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    Text("正在探测…")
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

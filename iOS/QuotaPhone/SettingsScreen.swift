import QuotaDesign
import QuotaShared
import SwiftUI

struct SettingsScreen: View {
    let store: CompanionStore
    @State private var showsGuide = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SyncCard(store: store) { showsGuide = true }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if store.status != .noAccount || store.watch.state != .absent {
                    Section("phone.settings.devices.title") {
                        if store.watch.state != .absent {
                            LabeledContent {
                                Text(store.watch.state.title)
                                    .foregroundStyle(store.watch.state == .failed ? Color.orange : Color.secondary)
                            } label: {
                                SettingsLabel("Apple Watch", systemImage: "applewatch", tint: .gray)
                            }
                        }
                        if store.status != .noAccount {
                            NavigationLink {
                                ConnectionGuide()
                            } label: {
                                SettingsLabel("phone.settings.guide.title", systemImage: "macbook.and.iphone", tint: .blue)
                            }
                        }
                    }
                }

                Section {
                    LiveSessionRow(store: store)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        LabeledContent {
                            HStack(spacing: 6) {
                                Text("phone.settings.language.current")
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(.secondary)
                        } label: {
                            SettingsLabel("phone.settings.language.title", systemImage: "globe", tint: .indigo)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("phone.settings.general.title")
                } footer: {
                    Text(verbatim: "Quota \(Self.versionText)")
                        .font(.footnote.monospacedDigit())
                        .frame(maxWidth: .infinity)
                        .padding(.top, QuotaStyle.medium)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(QuotaStyle.inset)
            .environment(\.defaultMinListRowHeight, 56)
            .scrollContentBackground(.hidden)
            .background { ScreenBackground() }
            .refreshable { await store.refresh() }
            .navigationDestination(isPresented: $showsGuide) { ConnectionGuide() }
            .navigationTitle("phone.settings.title")
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

struct SettingsLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color

    init(_ title: LocalizedStringKey, systemImage: String, tint: Color) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
    }

    var body: some View {
        Label {
            Text(title).foregroundStyle(.primary)
        } icon: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint.gradient, in: .rect(cornerRadius: 8))
        }
    }
}

private struct SyncCard: View {
    let store: CompanionStore
    let showGuide: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "macbook")
                    .frame(width: 38)
                connector
                Image(systemName: "icloud.fill")
                    .font(.system(size: 31, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(.linearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: .circle)
                    .shadow(color: .blue.opacity(0.18), radius: 12, y: 5)
                    .symbolEffect(.pulse, isActive: store.isSyncing && !reduceMotion)
                connector
                Image(systemName: "iphone")
                    .frame(width: 38)
            }
            .font(.system(size: 27))
            .foregroundStyle(.secondary)
            .frame(maxWidth: 224)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    if store.status.isWarning && !store.isSyncing {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(store.isSyncing ? LocalizedStringResource("phone.sync.status.syncing") : store.status.title)
                }
                .font(.title2.bold())
                if let lastUpdateText {
                    Text(lastUpdateText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            if store.status == .needsAppUpdate {
                Text("phone.empty.needs_update.description")
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 12) {
                SyncActions(store: store, fullWidth: true, showGuide: showGuide)
            }
            .font(.headline)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(vertical: 24)
    }

    private var connector: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { _ in
                Circle().fill(Color.blue.opacity(0.36)).frame(width: 4, height: 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var lastUpdateText: String? {
        if let date = store.snapshot?.generatedAt {
            let formatted = date.formatted(.dateTime.month().day().hour().minute().locale(locale))
            return AppLocalization.format("phone.settings.sync.last_updated", bundle: .main, locale: locale, formatted)
        }
        guard !store.isSyncing else { return nil }
        switch store.status {
        case .noAccount: return AppLocalization.string("phone.empty.no_account.description", bundle: .main, locale: locale)
        case .nothingSynced: return AppLocalization.string("phone.empty.nothing_synced.description", bundle: .main, locale: locale)
        case .restricted: return AppLocalization.string("phone.empty.restricted.description", bundle: .main, locale: locale)
        default: return nil
        }
    }
}

struct ConnectionGuide: View {
    var body: some View {
        List {
            Section("phone.settings.guide.devices") {
                Label("phone.settings.guide.same_account", systemImage: "person.crop.circle.badge.checkmark")
                Label("phone.settings.guide.open_mac", systemImage: "macbook")
                Label("phone.settings.guide.enable_sync", systemImage: "icloud")
            }
            Section("Apple Watch") {
                Label("phone.settings.guide.install_watch", systemImage: "applewatch")
            }
        }
        .environment(\.defaultMinListRowHeight, 56)
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("phone.settings.guide.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}

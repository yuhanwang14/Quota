import QuotaCore
import SwiftUI

struct SourceAccessCard: View {
    let store: AppStore

    var body: some View {
        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                switch store.snapshot.usageSourceAccess {
                case .checking:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("usage.access.checking", bundle: .module)
                    }
                case .unavailable(let disabled):
                    Label {
                        Text(QuotaL10n.resource(disabled ? "usage.access.disabled" : "usage.access.missing"))
                    } icon: {
                        Image(systemName: disabled ? "pause.circle" : "tray")
                    }
                    Button {
                        store.openDetailWindow(selecting: .settings)
                    } label: {
                        Text("usage.access.configure", bundle: .module)
                    }
                case .activityOnly:
                    Label {
                        Text("usage.access.records_only", bundle: .module)
                    } icon: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    Button {
                        store.openDetailWindow(selecting: .cursor)
                    } label: {
                        Text("usage.access.open_activity", bundle: .module)
                    }
                case .quotaOnly:
                    Label {
                        Text("usage.access.quota_only", bundle: .module)
                    } icon: {
                        Image(systemName: "chart.bar")
                    }
                case .ready:
                    Label {
                        Text("quota.empty.no_sources", bundle: .module)
                    } icon: {
                        Image(systemName: "chart.bar")
                    }
                    Button {
                        store.selectTab(.usage)
                    } label: {
                        Text("usage.access.view_usage", bundle: .module)
                    }
                }
            }
            .font(.body)
            .buttonStyle(.glass)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

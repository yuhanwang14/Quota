import ActivityKit
import Observation
import QuotaShared
import SwiftUI

@MainActor
@Observable
final class LiveSession {
    private(set) var running = false
    private(set) var enabled = ActivityAuthorizationInfo().areActivitiesEnabled
    private(set) var message: LocalizedStringResource?
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var observedID: String?
    @ObservationIgnored private var publishing: Task<Void, Never>?

    init() {
        reconnect()
    }

    func reconnect() {
        enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        let activity = Activity<QuotaActivity>.activities.first { $0.activityState == .active || $0.activityState == .stale }
        running = activity != nil
        guard observedID != activity?.id else { return }
        observation?.cancel()
        observedID = activity?.id
        guard let activity else { return }
        observation = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled else { break }
                if state == .dismissed || state == .ended {
                    self?.running = false
                    self?.observedID = nil
                    break
                }
            }
        }
    }

    func start(snapshot: CompanionSnapshot, example: Bool) {
        message = nil
        reconnect()
        guard !running, enabled else { return }
        do {
            _ = try Activity.request(
                attributes: QuotaActivity(example: example),
                content: QuotaActivity.content(snapshot),
                pushType: nil
            )
            reconnect()
        } catch {
            message = LocalizedStringResource("phone.live.error.start_failed")
        }
    }

    func finish() {
        publishing?.cancel()
        let ids = Activity<QuotaActivity>.activities.map(\.id)
        running = false
        message = nil
        Task {
            await Self.publish(nil, example: false, to: ids)
        }
    }

    func update(snapshot: CompanionSnapshot?, example: Bool) {
        guard let snapshot else {
            finish()
            return
        }
        let ids = Activity<QuotaActivity>.activities.map(\.id)
        guard !ids.isEmpty else { return }
        publishing?.cancel()
        let content = QuotaActivity.content(snapshot)
        publishing = Task {
            await Self.publish(content, example: example, to: ids)
        }
    }

    nonisolated private static func publish(
        _ content: ActivityContent<QuotaActivity.ContentState>?, example: Bool, to ids: [String]
    ) async {
        for activity in Activity<QuotaActivity>.activities where ids.contains(activity.id) {
            guard !Task.isCancelled else { return }
            if let content, activity.attributes.example == example {
                if activity.content.state != content.state {
                    await activity.update(content)
                }
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

struct LiveSessionRow: View {
    let store: CompanionStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        let live = store.live
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("phone.live.title", systemImage: "livephoto")
                Spacer()
                if live.running {
                    Button("phone.live.action.end", role: .destructive) { live.finish() }
                        .buttonStyle(.glass)
                } else if !live.enabled {
                    Button("phone.live.action.system_settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } else {
                    Button("phone.live.action.start") {
                        if let snapshot = store.snapshot {
                            live.start(snapshot: snapshot, example: store.showsDemoSnapshot)
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(store.snapshot == nil)
                }
            }
            .frame(minHeight: 56)
            if let message = live.message {
                Text(message).font(.footnote).foregroundStyle(.secondary).padding(.bottom, 8)
            }
        }
        .onAppear { live.reconnect() }
    }
}

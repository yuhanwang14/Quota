import Observation
import QuotaShared
import SwiftUI
import WatchConnectivity

@main
struct QuotaWatchApp: App {
    @State private var receiver = WatchReceiver()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WatchDashboard(receiver: receiver)
                .modifier(WatchLocaleModifier(languageCode: receiver.summary?.languageCode))
                .onChange(of: phase) { _, phase in
                    if phase == .active { receiver.readLatest() }
                }
        }
    }
}

private struct WatchLocaleModifier: ViewModifier {
    let languageCode: String?

    func body(content: Content) -> some View {
        if let languageCode, !languageCode.isEmpty {
            content.environment(\.locale, Locale(identifier: languageCode))
        } else {
            content
        }
    }
}

@MainActor
@Observable
final class WatchReceiver: NSObject, WCSessionDelegate {
    private(set) var summary: WatchSummary?
    private(set) var localModelResult: LocalModelResult?
    private var lastCommand: LocalModelCommand?
    @ObservationIgnored private var commandTimeout: Task<Void, Never>?

    var isChangingLocalModel: Bool {
        lastCommand != nil && (localModelResult == nil || localModelResult == .accepted)
    }

    var retryTarget: Bool? { isChangingLocalModel ? nil : lastCommand?.enabled }
    var requestID: UUID? { lastCommand?.id }

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--demo-data") {
            summary = WatchSummary(snapshot: .simulatedDashboard(), isExample: true)
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func readLatest() {
        guard summary?.isExample != true, WCSession.isSupported(),
              WCSession.default.activationState == .activated else { return }
        let latest = WatchSummary.read(WCSession.default.receivedApplicationContext)
        reconcileCommand(with: latest?.localModel)
        summary = latest
    }

    private func reconcileCommand(with model: LocalModelSummary?) {
        guard let command = lastCommand else { return }
        guard let model, model.remoteControlEnabled, model.state != .unavailable, model.state != .starting,
              model.state.isEnabled != command.enabled else {
            finishCommand(result: nil)
            return
        }
        if model.acknowledgedID == command.id {
            finishCommand(result: model.result == .accepted ? nil : model.result)
        } else if model.revision != command.revision || model.state != summary?.localModel?.state {
            finishCommand(result: nil)
        } else if isChangingLocalModel, !command.isFresh(at: .now) {
            finishCommand(result: .expired)
        }
    }

    func setLocalModelEnabled(_ enabled: Bool, revision: UUID) {
        guard !isChangingLocalModel, let summary, !summary.isExample,
              Date().timeIntervalSince(summary.generatedAt) < CompanionSnapshot.staleAge,
              let model = summary.localModel, model.remoteControlEnabled, model.revision == revision,
              model.state != .starting, model.state != .unavailable,
              enabled != model.state.isEnabled else { return }
        let command = LocalModelCommand(revision: revision, enabled: enabled)
        lastCommand = command
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else {
            localModelResult = .offline
            return
        }
        guard let data = try? command.encoded() else {
            localModelResult = .unavailable
            return
        }
        localModelResult = nil
        commandTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(LocalModelCommand.lifetime))
            guard !Task.isCancelled else { return }
            self?.receive(.expired, for: command)
        }
        WCSession.default.sendMessageData(data) { @Sendable data in
            let result = LocalModelResult(rawValue: String(decoding: data, as: UTF8.self)) ?? .unavailable
            Task { @MainActor in self.receive(result, for: command) }
        } errorHandler: { @Sendable _ in
            Task { @MainActor in self.receive(.offline, for: command) }
        }
    }

    private func receive(_ result: LocalModelResult, for command: LocalModelCommand) {
        guard isChangingLocalModel, lastCommand?.id == command.id else { return }
        if !command.isFresh(at: .now) {
            finishCommand(result: .expired)
        } else if result == .accepted {
            localModelResult = .accepted
        } else {
            finishCommand(result: result)
        }
    }

    private func finishCommand(result: LocalModelResult?) {
        commandTimeout?.cancel()
        commandTimeout = nil
        if result == nil { lastCommand = nil }
        localModelResult = result
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.readLatest() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.readLatest() }
    }
}

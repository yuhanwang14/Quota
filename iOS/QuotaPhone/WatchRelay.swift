import Observation
import QuotaShared
import WatchConnectivity

@MainActor
@Observable
final class WatchRelay: NSObject, WCSessionDelegate {
    enum State {
        case absent, ready, queued, failed

        var title: LocalizedStringResource {
            switch self {
            case .absent: "phone.watch.state.not_paired"
            case .ready: "phone.watch.state.ready"
            case .queued: "phone.watch.state.queued"
            case .failed: "phone.watch.state.failed"
            }
        }
    }

    private(set) var state: State = .absent
    @ObservationIgnored var onLocalModelRequest: (@MainActor @Sendable (LocalModelCommand) async -> LocalModelResult)?
    @ObservationIgnored private var context: [String: Data]?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func update(snapshot: CompanionSnapshot?, languageCode: String) {
        guard WCSession.isSupported() else { return }
        do {
            context = try WatchSummary.context(snapshot: snapshot, isExample: false, languageCode: languageCode)
            publish()
        } catch {
            context = nil
            state = .failed
        }
    }

    private func publish() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            state = .absent
            return
        }
        guard let context else {
            state = .ready
            return
        }
        do {
            try session.updateApplicationContext(context)
            state = context[WatchSummary.contextKey]?.isEmpty == true ? .ready : .queued
        } catch {
            state = .failed
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessageData messageData: Data,
        replyHandler: @escaping (Data) -> Void
    ) {
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            let result: LocalModelResult
            if let command = try? LocalModelCommand.decode(messageData), let handle = self.onLocalModelRequest {
                result = await handle(command)
            } else {
                result = .unavailable
            }
            reply(Data(result.rawValue.utf8))
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}

import Observation
import QuotaShared
import WatchConnectivity

@MainActor
@Observable
final class WatchRelay: NSObject, WCSessionDelegate {
    enum State {
        case absent, ready, queued, failed

        var title: String {
            switch self {
            case .absent: "未配对"
            case .ready: "等待数据"
            case .queued: "已送出摘要"
            case .failed: "等待重试"
            }
        }
    }

    private(set) var state: State = .absent
    @ObservationIgnored private var context: [String: Data]?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func update(snapshot: CompanionSnapshot?, isExample: Bool) {
        guard WCSession.isSupported() else { return }
        do {
            context = try WatchSummary.context(snapshot: snapshot, isExample: isExample)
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

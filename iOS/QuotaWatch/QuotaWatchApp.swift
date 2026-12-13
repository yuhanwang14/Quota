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
            WatchDashboard(summary: receiver.summary)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .onChange(of: phase) { _, phase in
                    if phase == .active { receiver.readLatest() }
                }
        }
    }
}

@MainActor
@Observable
final class WatchReceiver: NSObject, WCSessionDelegate {
    private(set) var summary: WatchSummary?

    override init() {
        super.init()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--demo-data") {
            summary = WatchSummary(snapshot: .demo(), isExample: true)
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func readLatest() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        summary = WatchSummary.read(WCSession.default.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.readLatest() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.readLatest() }
    }
}

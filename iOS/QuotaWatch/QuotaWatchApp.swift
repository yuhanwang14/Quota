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
        summary = WatchSummary.read(WCSession.default.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.readLatest() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.readLatest() }
    }
}

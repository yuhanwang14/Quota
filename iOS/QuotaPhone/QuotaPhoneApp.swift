import SwiftUI

@main
struct QuotaPhoneApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(store: appDelegate.store)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                return
            }
            appDelegate.store.syncLanguage()
            appDelegate.store.live.reconnect()
            Task {
                await appDelegate.store.refresh()
            }
        }
    }
}

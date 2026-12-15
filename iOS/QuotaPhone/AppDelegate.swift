import UIKit

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let store = CompanionStore()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        store.syncLanguage()
        application.registerForRemoteNotifications()
        Task {
            await store.refresh()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard CompanionCloudSync.isZoneChangeNotification(userInfo) else {
            completionHandler(.noData)
            return
        }
        Task {
            completionHandler(await store.refresh())
        }
    }
}

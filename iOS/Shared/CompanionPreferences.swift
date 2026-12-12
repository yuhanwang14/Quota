import Foundation
import QuotaShared

enum CompanionPreferences {
    private static let demoSnapshotKey = "showsDemoSnapshot"
    private static let subscribedUserKey = "subscribedUserHash"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: CompanionCloudSchema.appGroupIdentifier)
    }

    static var showsDemoSnapshot: Bool {
        get { defaults?.bool(forKey: demoSnapshotKey) ?? false }
        set { defaults?.set(newValue, forKey: demoSnapshotKey) }
    }

    static var subscribedUserHash: String? {
        get { defaults?.string(forKey: subscribedUserKey) }
        set { defaults?.set(newValue, forKey: subscribedUserKey) }
    }
}

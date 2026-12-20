import Foundation
import QuotaShared

enum LaunchArguments {
    static var previewSnapshot: CompanionSnapshot? {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--demo-data") {
            return .simulatedDashboard()
        }
        #endif
        return nil
    }

    static var initialTab: AppTab {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "--tab"),
              flagIndex + 1 < arguments.count,
              let tab = AppTab(rawValue: arguments[flagIndex + 1])
        else {
            return .quota
        }
        return tab
    }
}

import Foundation
import QuotaShared

enum LaunchArguments {
    static var initialUsageRange: CompanionUsageRange {
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--demo-data"), let index = arguments.firstIndex(of: "--preview-range"),
           arguments.indices.contains(index + 1), let range = CompanionUsageRange(rawValue: arguments[index + 1]) {
            return range
        }
        #endif
        return .sevenDays
    }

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

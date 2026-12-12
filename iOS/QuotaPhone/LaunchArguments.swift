import Foundation

enum LaunchArguments {
    static var showsDemoSnapshot: Bool {
        ProcessInfo.processInfo.arguments.contains("--demo-data")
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

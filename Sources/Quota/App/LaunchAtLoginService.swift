import Foundation
import ServiceManagement

struct LaunchAtLoginStatusSnapshot: Equatable, Sendable {
    let isAvailable: Bool
    let isEnabled: Bool
    let requiresApproval: Bool
}

@MainActor
enum LaunchAtLoginService {
    static var isInApplicationsFolder: Bool {
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        return bundlePath.hasPrefix("/Applications/") && bundlePath.hasSuffix(".app")
    }

    static func currentStatusSnapshot() -> LaunchAtLoginStatusSnapshot {
        let available = isInApplicationsFolder
        guard available else {
            return LaunchAtLoginStatusSnapshot(isAvailable: false, isEnabled: false, requiresApproval: false)
        }
        let status = SMAppService.mainApp.status
        return LaunchAtLoginStatusSnapshot(
            isAvailable: true,
            isEnabled: status == .enabled || status == .requiresApproval,
            requiresApproval: status == .requiresApproval
        )
    }

    static var isEnabled: Bool {
        currentStatusSnapshot().isEnabled
    }

    static var requiresApproval: Bool {
        currentStatusSnapshot().requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

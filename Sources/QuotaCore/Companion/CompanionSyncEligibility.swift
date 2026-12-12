import Foundation
import Security

public enum CompanionSyncEligibility: Equatable, Sendable {
    case eligible
    case localBuild

    public static let containerIdentifiersEntitlement = "com.apple.developer.icloud-container-identifiers"

    public var isEligible: Bool {
        self == .eligible
    }

    public static func evaluate(containerIdentifiersEntitlement value: Any?) -> CompanionSyncEligibility {
        guard let identifiers = value as? [String],
              identifiers.contains(CompanionCloudSchema.containerIdentifier)
        else {
            return .localBuild
        }
        return .eligible
    }

    public static func current() -> CompanionSyncEligibility {
        guard let task = SecTaskCreateFromSelf(nil) else {
            return .localBuild
        }
        let value = SecTaskCopyValueForEntitlement(task, containerIdentifiersEntitlement as CFString, nil)
        return evaluate(containerIdentifiersEntitlement: value)
    }
}

import Foundation

public enum CompanionCloudSchema {
    public static let containerIdentifier = "iCloud.com.yuhanwang.quota"
    public static let zoneName = "QuotaCompanion"
    public static let controlZoneName = "QuotaModelControl"
    public static let controlVersion = 1

    public static func acceptsMacRecordName(_ name: String) -> Bool {
        name.hasPrefix("mac-") && name.utf8.count == 40 && UUID(uuidString: String(name.dropFirst(4))) != nil
    }

    public static let recordType = "MacSnapshot"
    public static let payloadKey = "payload"
    public static let generatedAtKey = "generatedAt"
    public static let schemaVersionKey = "schemaVersion"
    public static let subscriptionIdentifier = "quota-companion-zone-changes"
    public static let appGroupIdentifier = "group.com.yuhanwang.quota"
    public static let macBundleIdentifier = "com.yuhanwang.quota"
    public static let phoneBundleIdentifier = "com.yuhanwang.quota.ios"
    public static let widgetBundleIdentifier = "com.yuhanwang.quota.ios.widgets"
}

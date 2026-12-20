import Foundation

public enum CompanionCloudSchema {
    public static let containerIdentifier = "iCloud.com.yuhanwang.quota"
    public static let zoneName = "QuotaCompanion"
    public static let legacyControlZoneName = "QuotaModelControl"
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

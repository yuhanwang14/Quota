import Foundation

public enum CompanionSyncFailure: Equatable, Sendable {
    case network
    case notAuthenticated
    case quotaExceeded
    case temporarilyUnavailable
    case accountRestricted
    case configuration
    case zoneDeletedByUser
    case payloadRejected
    case other(code: Int)

    public var shortChineseDescription: String {
        switch self {
        case .network:
            return "网络不可用"
        case .notAuthenticated:
            return "未登录 iCloud"
        case .quotaExceeded:
            return "iCloud 空间不足"
        case .temporarilyUnavailable:
            return "iCloud 暂时不可用"
        case .accountRestricted:
            return "iCloud 受限"
        case .configuration:
            return "iCloud 配置错误"
        case .zoneDeletedByUser:
            return "云端数据已在 iCloud 设置中删除"
        case .payloadRejected:
            return "同步数据无效"
        case .other(let code):
            return "同步失败（\(code)）"
        }
    }
}

public struct CompanionSyncError: Error, Equatable, Sendable {
    public let failure: CompanionSyncFailure
    public let retryAfterSeconds: TimeInterval?

    public init(failure: CompanionSyncFailure, retryAfterSeconds: TimeInterval? = nil) {
        self.failure = failure
        self.retryAfterSeconds = retryAfterSeconds
    }
}

public enum CompanionSyncStatus: Equatable, Sendable {
    case off
    case localBuild
    case waiting
    case notSignedIn
    case synced(Date)
    case failed(CompanionSyncFailure)
    case deleting
    case deletionFailed(CompanionSyncFailure)

    public var isError: Bool {
        switch self {
        case .failed, .deletionFailed:
            return true
        case .off, .localBuild, .waiting, .notSignedIn, .synced, .deleting:
            return false
        }
    }

    public func displayText(now: Date) -> String {
        switch self {
        case .off:
            return "已关闭"
        case .localBuild:
            return "本地构建，无法同步"
        case .waiting:
            return "等待同步"
        case .notSignedIn:
            return "未登录 iCloud"
        case .synced(let date):
            return "已同步 · \(MetricFormatters.formatRelativeAge(since: date, now: now, locale: Locale(identifier: "zh-Hans")))"
        case .failed(let failure):
            return failure.shortChineseDescription
        case .deleting:
            return "正在删除"
        case .deletionFailed(let failure):
            return "删除失败：\(failure.shortChineseDescription)"
        }
    }
}

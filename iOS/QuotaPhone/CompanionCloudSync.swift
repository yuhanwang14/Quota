import CloudKit
import CryptoKit
import Foundation
import QuotaShared

enum CompanionSyncStatus: Equatable, Sendable {
    case idle
    case synced
    case nothingSynced
    case needsAppUpdate
    case unreadable
    case noAccount
    case restricted
    case offline
    case unavailable

    var isFailure: Bool {
        switch self {
        case .unreadable, .offline, .unavailable: true
        default: false
        }
    }
}

enum CompanionCloudSync {
    static let accountChangedNotification = Notification.Name.CKAccountChanged

    struct Result: Sendable {
        let status: CompanionSyncStatus
        var userHash: String?
        var selection = CompanionSnapshotSelection()
        var subscribed = false
    }

    static func sync(verified: @MainActor @Sendable (String) -> Void) async -> Result {
        let container = CKContainer(identifier: CompanionCloudSchema.containerIdentifier)
        do {
            switch try await container.accountStatus() {
            case .available: break
            case .noAccount: return Result(status: .noAccount)
            case .restricted: return Result(status: .restricted)
            default: return Result(status: .unavailable)
            }
            let userHash = try await identity(in: container)
            try Task.checkCancellation()
            await verified(userHash)
            try Task.checkCancellation()
            let subscribed = await saveSubscriptionIfNeeded(in: container, userHash: userHash)
            try Task.checkCancellation()
            let records = try await fetchSnapshotRecords(from: container.privateCloudDatabase)
            guard try await identity(in: container) == userHash else {
                return Result(status: .noAccount)
            }
            var selection = CompanionSnapshotSelection()
            for record in records {
                selection.consider(
                    recordName: record.recordID.recordName,
                    generatedAt: record[CompanionCloudSchema.generatedAtKey] as? Date ?? record.modificationDate ?? .distantPast,
                    payload: record.encryptedValues[CompanionCloudSchema.payloadKey] as? Data
                )
            }
            let status: CompanionSyncStatus = switch selection.state {
            case .ready: .synced
            case .empty: .nothingSynced
            case .unsupported: .needsAppUpdate
            case .unreadable: .unreadable
            }
            return Result(status: status, userHash: userHash, selection: selection, subscribed: subscribed)
        } catch {
            return Result(status: status(for: error))
        }
    }

    static func isZoneChangeNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        CKNotification(fromRemoteNotificationDictionary: userInfo)?.subscriptionID == CompanionCloudSchema.subscriptionIdentifier
    }

    private static func identity(in container: CKContainer) async throws -> String {
        let userRecordID = try await container.userRecordID()
        let digest = SHA256.hash(data: Data(userRecordID.recordName.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func saveSubscriptionIfNeeded(in container: CKContainer, userHash: String) async -> Bool {
        guard CompanionPreferences.subscribedUserHash != userHash else { return true }
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        let subscription = CKDatabaseSubscription(subscriptionID: CompanionCloudSchema.subscriptionIdentifier)
        subscription.recordType = CompanionCloudSchema.recordType
        subscription.notificationInfo = notificationInfo
        guard !Task.isCancelled else { return false }
        let results = try? await container.privateCloudDatabase.modifySubscriptions(saving: [subscription], deleting: [])
        if case .success? = results?.saveResults[CompanionCloudSchema.subscriptionIdentifier] {
            return true
        }
        return false
    }

    private static func fetchSnapshotRecords(from database: CKDatabase) async throws -> [CKRecord] {
        let zoneID = CKRecordZone.ID(zoneName: CompanionCloudSchema.zoneName, ownerName: CKCurrentUserDefaultName)
        var recordsByID: [CKRecord.ID: CKRecord] = [:]
        var changeToken: CKServerChangeToken?
        var moreComing = true
        while moreComing {
            try Task.checkCancellation()
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: changeToken)
            for (recordID, result) in changes.modificationResultsByID {
                let record = try result.get().record
                if record.recordType == CompanionCloudSchema.recordType {
                    recordsByID[recordID] = record
                }
            }
            for deletion in changes.deletions {
                recordsByID[deletion.recordID] = nil
            }
            changeToken = changes.changeToken
            moreComing = changes.moreComing
        }
        return Array(recordsByID.values)
    }

    private static func status(for error: any Error) -> CompanionSyncStatus {
        switch underlyingCode(of: error) {
        case .zoneNotFound?, .userDeletedZone?:
            .nothingSynced
        case .notAuthenticated?:
            .noAccount
        case .networkUnavailable?, .networkFailure?, .serviceUnavailable?, .requestRateLimited?, .zoneBusy?:
            .offline
        default:
            .unavailable
        }
    }

    private static func underlyingCode(of error: any Error) -> CKError.Code? {
        guard let cloudError = error as? CKError else {
            return nil
        }
        if cloudError.code == .partialFailure,
           let partialError = cloudError.partialErrorsByItemID?.values.first as? CKError {
            return partialError.code
        }
        return cloudError.code
    }
}

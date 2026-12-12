import CloudKit
import CryptoKit
import Foundation
import QuotaShared
import WidgetKit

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

    static func sync() async -> CompanionSyncStatus {
        let container = CKContainer(identifier: CompanionCloudSchema.containerIdentifier)
        do {
            switch try await container.accountStatus() {
            case .available:
                break
            case .noAccount:
                forgetSubscription()
                return .noAccount
            case .restricted:
                return .restricted
            default:
                return .unavailable
            }
            let database = container.privateCloudDatabase
            await saveSubscriptionIfNeeded(in: container)
            let records = try await fetchSnapshotRecords(from: database)
            return storeNewestPayload(from: records)
        } catch {
            let status = status(for: error)
            if status == .nothingSynced {
                clearCache()
            }
            return status
        }
    }

    static func isZoneChangeNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        CKNotification(fromRemoteNotificationDictionary: userInfo)?.subscriptionID == CompanionCloudSchema.subscriptionIdentifier
    }

    static func forgetSubscription() {
        CompanionPreferences.subscribedUserHash = nil
    }

    private static func saveSubscriptionIfNeeded(in container: CKContainer) async {
        guard let userRecordID = try? await container.userRecordID() else {
            return
        }
        let digest = SHA256.hash(data: Data(userRecordID.recordName.utf8))
        let userHash = digest.map { String(format: "%02x", $0) }.joined()
        guard CompanionPreferences.subscribedUserHash != userHash else {
            return
        }
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        let subscription = CKDatabaseSubscription(subscriptionID: CompanionCloudSchema.subscriptionIdentifier)
        subscription.recordType = CompanionCloudSchema.recordType
        subscription.notificationInfo = notificationInfo
        let results = try? await container.privateCloudDatabase.modifySubscriptions(saving: [subscription], deleting: [])
        if case .success? = results?.saveResults[CompanionCloudSchema.subscriptionIdentifier] {
            CompanionPreferences.subscribedUserHash = userHash
        }
    }

    private static func fetchSnapshotRecords(from database: CKDatabase) async throws -> [CKRecord] {
        let zoneID = CKRecordZone.ID(zoneName: CompanionCloudSchema.zoneName, ownerName: CKCurrentUserDefaultName)
        var recordsByID: [CKRecord.ID: CKRecord] = [:]
        var changeToken: CKServerChangeToken?
        var moreComing = true
        while moreComing {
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

    private static func storeNewestPayload(from records: [CKRecord]) -> CompanionSyncStatus {
        guard !records.isEmpty else {
            clearCache()
            return .nothingSynced
        }
        var newest: (payload: Data, snapshot: CompanionSnapshot)?
        var newestUnsupportedAt: Date?
        var newestUnreadableAt: Date?
        for record in records {
            let recordGeneratedAt = record[CompanionCloudSchema.generatedAtKey] as? Date ?? record.modificationDate ?? .distantPast
            guard let payload = record.encryptedValues[CompanionCloudSchema.payloadKey] as? Data else {
                newestUnreadableAt = max(newestUnreadableAt ?? .distantPast, recordGeneratedAt)
                continue
            }
            do {
                let snapshot = try CompanionSnapshotCodec.decode(payload)
                if snapshot.generatedAt > newest?.snapshot.generatedAt ?? .distantPast {
                    newest = (payload, snapshot)
                }
            } catch CompanionSnapshotError.unsupportedSchema {
                newestUnsupportedAt = max(newestUnsupportedAt ?? .distantPast, recordGeneratedAt)
            } catch {
                newestUnreadableAt = max(newestUnreadableAt ?? .distantPast, recordGeneratedAt)
            }
        }
        guard let newest else {
            return newestUnsupportedAt == nil ? .unreadable : .needsAppUpdate
        }
        if CompanionSnapshotCache.load()?.generatedAt != newest.snapshot.generatedAt {
            do {
                try CompanionSnapshotCache.save(newest.payload)
            } catch {
                return .unavailable
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
        if let newestUnsupportedAt, newestUnsupportedAt > newest.snapshot.generatedAt {
            return .needsAppUpdate
        }
        if let newestUnreadableAt, newestUnreadableAt > newest.snapshot.generatedAt {
            return .unreadable
        }
        return .synced
    }

    private static func clearCache() {
        guard CompanionSnapshotCache.load() != nil else {
            return
        }
        CompanionSnapshotCache.remove()
        WidgetCenter.shared.reloadAllTimelines()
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

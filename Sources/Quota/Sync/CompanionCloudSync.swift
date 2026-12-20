import CloudKit
import Foundation
import QuotaCore

enum CompanionCloudAccountState: Equatable, Sendable {
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
}

struct CompanionCloudUpload: Sendable {
    let recordName: String
    let payload: Data
    let generatedAt: Date
    let schemaVersion: Int
}

actor CompanionCloudSync {
    nonisolated static let accountChangedNotification: Notification.Name = .CKAccountChanged

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID = CKRecordZone.ID(zoneName: CompanionCloudSchema.zoneName, ownerName: CKCurrentUserDefaultName)
    private let controlZoneID = CKRecordZone.ID(zoneName: CompanionCloudSchema.controlZoneName, ownerName: CKCurrentUserDefaultName)
    private var isZoneReady = false

    init?(eligibility: CompanionSyncEligibility) {
        guard eligibility.isEligible else { return nil }
        container = CKContainer(identifier: CompanionCloudSchema.containerIdentifier)
        database = container.privateCloudDatabase
    }

    func accountState() async -> CompanionCloudAccountState {
        guard let status = try? await container.accountStatus() else {
            return .temporarilyUnavailable
        }
        switch status {
        case .available:
            return .available
        case .noAccount:
            return .noAccount
        case .restricted:
            return .restricted
        case .couldNotDetermine, .temporarilyUnavailable:
            return .temporarilyUnavailable
        @unknown default:
            return .temporarilyUnavailable
        }
    }

    func save(_ upload: CompanionCloudUpload) async throws(CompanionSyncError) {
        do {
            try await saveCreatingZoneIfNeeded(upload)
        } catch {
            throw Self.syncError(from: error)
        }
    }

    func deleteRecord(named recordName: String) async throws(CompanionSyncError) {
        try await deleteRecord(named: recordName, in: zoneID)
        try await deleteRecord(named: recordName, in: controlZoneID)
    }

    func localModelCommand(named name: String) async throws(CompanionSyncError) -> LocalModelCommand? {
        guard CompanionCloudSchema.acceptsMacRecordName(name) else { return nil }
        do {
            let id = CKRecord.ID(recordName: name, zoneID: controlZoneID)
            let record = try await database.record(for: id)
            let now = Date()
            guard record.recordType == CompanionCloudSchema.recordType,
                  record[CompanionCloudSchema.schemaVersionKey] as? Int == CompanionCloudSchema.controlVersion,
                  let modified = record.modificationDate,
                  now.timeIntervalSince(modified) >= -5,
                  now.timeIntervalSince(modified) < LocalModelCommand.lifetime,
                  let bytes = record.encryptedValues[CompanionCloudSchema.payloadKey] as? Data,
                  let command = try? LocalModelCommand.decode(bytes),
                  command.isFresh(at: now) else { return nil }
            return command
        } catch let error as CKError where Self.hasCode(error, in: [.unknownItem, .zoneNotFound, .userDeletedZone]) {
            return nil
        } catch {
            throw Self.syncError(from: error)
        }
    }

    private func deleteRecord(named recordName: String, in zone: CKRecordZone.ID) async throws(CompanionSyncError) {
        let recordID = CKRecord.ID(recordName: recordName, zoneID: zone)
        do {
            let results = try await database.modifyRecords(saving: [], deleting: [recordID])
            try results.deleteResults[recordID]?.get()
        } catch let error as CKError where Self.hasCode(error, in: [.unknownItem, .zoneNotFound, .userDeletedZone]) {
            return
        } catch {
            throw Self.syncError(from: error)
        }
    }

    private func saveCreatingZoneIfNeeded(_ upload: CompanionCloudUpload) async throws {
        if !isZoneReady {
            try await createZone()
        }
        do {
            try await saveRecord(upload)
        } catch let error as CKError where Self.hasCode(error, in: [.zoneNotFound]) {
            isZoneReady = false
            try await createZone()
            try await saveRecord(upload)
        }
    }

    private func createZone() async throws {
        let results = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        _ = try results.saveResults[zoneID]?.get()
        isZoneReady = true
    }

    private func saveRecord(_ upload: CompanionCloudUpload) async throws {
        let recordID = CKRecord.ID(recordName: upload.recordName, zoneID: zoneID)
        let record = CKRecord(recordType: CompanionCloudSchema.recordType, recordID: recordID)
        record.encryptedValues[CompanionCloudSchema.payloadKey] = upload.payload
        record[CompanionCloudSchema.generatedAtKey] = upload.generatedAt
        record[CompanionCloudSchema.schemaVersionKey] = upload.schemaVersion
        let results = try await database.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: .allKeys,
            atomically: true
        )
        _ = try results.saveResults[recordID]?.get()
    }

    private static func hasCode(_ error: CKError, in codes: Set<CKError.Code>) -> Bool {
        if codes.contains(error.code) {
            return true
        }
        let itemErrors = error.partialErrorsByItemID?.values.compactMap { $0 as? CKError } ?? []
        return !itemErrors.isEmpty && itemErrors.allSatisfy { codes.contains($0.code) }
    }

    private static func syncError(from error: any Error) -> CompanionSyncError {
        guard let cloudError = error as? CKError else {
            return CompanionSyncError(failure: .other(code: -1))
        }
        if cloudError.code == .partialFailure,
           let itemError = cloudError.partialErrorsByItemID?.values.first {
            return syncError(from: itemError)
        }
        return CompanionSyncError(failure: failure(for: cloudError.code), retryAfterSeconds: cloudError.retryAfterSeconds)
    }

    private static func failure(for code: CKError.Code) -> CompanionSyncFailure {
        switch code {
        case .networkUnavailable, .networkFailure, .serverResponseLost:
            return .network
        case .notAuthenticated:
            return .notAuthenticated
        case .quotaExceeded:
            return .quotaExceeded
        case .serviceUnavailable, .requestRateLimited, .zoneBusy, .accountTemporarilyUnavailable:
            return .temporarilyUnavailable
        case .badContainer, .missingEntitlement, .permissionFailure, .badDatabase, .invalidArguments:
            return .configuration
        case .managedAccountRestricted:
            return .accountRestricted
        case .userDeletedZone:
            return .zoneDeletedByUser
        default:
            return .other(code: code.rawValue)
        }
    }
}

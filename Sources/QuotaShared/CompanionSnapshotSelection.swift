import Foundation

public struct CompanionSnapshotSelection: Sendable {
    public enum State: Sendable, Equatable {
        case empty, ready, unsupported, unreadable
    }

    public private(set) var snapshot: CompanionSnapshot?
    public private(set) var payload: Data?
    public private(set) var recordName = ""
    private var unsupportedAt: Date?
    private var unreadableAt: Date?

    public init() {}

    public var state: State {
        if let unsupportedAt, unsupportedAt > (snapshot?.generatedAt ?? .distantPast) || snapshot == nil {
            return .unsupported
        }
        if let unreadableAt, unreadableAt > (snapshot?.generatedAt ?? .distantPast) || snapshot == nil {
            return .unreadable
        }
        return snapshot == nil ? .empty : .ready
    }

    public mutating func consider(recordName: String, generatedAt: Date, payload: Data?) {
        do {
            guard let payload else { throw CompanionSnapshotError.unreadablePayload }
            let candidate = try CompanionSnapshotCodec.decode(payload)
            if let snapshot, (candidate.generatedAt, recordName) <= (snapshot.generatedAt, self.recordName) {
                return
            }
            self.recordName = recordName
            self.snapshot = candidate
            self.payload = payload
        } catch CompanionSnapshotError.unsupportedSchema {
            unsupportedAt = max(unsupportedAt ?? .distantPast, generatedAt)
        } catch {
            unreadableAt = max(unreadableAt ?? .distantPast, generatedAt)
        }
    }
}

public struct CompanionCacheEntry: Codable, Sendable {
    private let userHash: String
    private let payload: Data

    public init(userHash: String, payload: Data) {
        self.userHash = userHash
        self.payload = payload
    }

    public func snapshot(for verifiedUser: String?) -> CompanionSnapshot? {
        guard !userHash.isEmpty, verifiedUser == userHash else { return nil }
        return try? CompanionSnapshotCodec.decode(payload)
    }
}

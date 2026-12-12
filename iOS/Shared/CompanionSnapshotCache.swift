import Foundation
import QuotaShared

enum CompanionSnapshotCache {
    private static let fileName = "CompanionSnapshot.lzfse"

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: CompanionCloudSchema.appGroupIdentifier)?
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    static func load() -> CompanionSnapshot? {
        guard let fileURL, let payload = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? CompanionSnapshotCodec.decode(payload)
    }

    static func save(_ payload: Data) throws {
        guard let fileURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        try payload.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func remove() {
        guard let fileURL else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

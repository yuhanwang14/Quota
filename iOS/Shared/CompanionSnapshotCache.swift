#if os(iOS)
import Foundation
import QuotaShared

enum CompanionSnapshotCache {
    private static let fileName = "CompanionSnapshot.lzfse"

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: CompanionCloudSchema.appGroupIdentifier)?
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    static func load(for verifiedUser: String?) -> CompanionSnapshot? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let entry = try? PropertyListDecoder().decode(CompanionCacheEntry.self, from: data) else {
            return nil
        }
        return entry.snapshot(for: verifiedUser)
    }

    static func save(_ payload: Data, for userHash: String) throws {
        guard let fileURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        let data = try PropertyListEncoder().encode(CompanionCacheEntry(userHash: userHash, payload: payload))
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        CompanionPreferences.cachedUserHash = userHash
    }

    static func remove() {
        CompanionPreferences.cachedUserHash = nil
        guard let fileURL else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
#endif

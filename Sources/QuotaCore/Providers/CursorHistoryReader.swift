import Foundation

public struct CursorHistoryReader: Sendable {
    private let stateVscdbPath: String
    private let aiTrackingDbPath: String
    private let homeDirectory: String
    private let usesDefaultHomeRoot: Bool

    private static let trackingBusinessTables = [
        "ai_code_hashes",
        "scored_commits",
        "conversation_summaries",
        "tracked_file_content",
        "ai_deleted_files"
    ]

    public init(
        stateVscdbPath: String? = nil,
        aiTrackingDbPath: String? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.homeDirectory = homeDirectory
        self.usesDefaultHomeRoot = (stateVscdbPath == nil && aiTrackingDbPath == nil)
        let homeURL = URL(fileURLWithPath: homeDirectory)
        self.stateVscdbPath = stateVscdbPath ?? homeURL
            .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
            .path
        self.aiTrackingDbPath = aiTrackingDbPath ?? homeURL
            .appendingPathComponent(".cursor/ai-tracking/ai-code-tracking.db")
            .path
    }

    public var isRootInstalled: Bool {
        if usesDefaultHomeRoot {
            let homeURL = URL(fileURLWithPath: homeDirectory)
            let appSupportDir = homeURL.appendingPathComponent("Library/Application Support/Cursor", isDirectory: true).path
            let dotCursorDir = homeURL.appendingPathComponent(".cursor", isDirectory: true).path
            return SourceRootCheck.directoryExists(atPath: appSupportDir)
                || SourceRootCheck.directoryExists(atPath: dotCursorDir)
        }
        return SourceRootCheck.fileExists(atPath: stateVscdbPath)
            || SourceRootCheck.fileExists(atPath: aiTrackingDbPath)
    }

    public func modificationDate() -> Date? {
        let d1 = ReadOnlySQLite.combinedModificationDate(atPath: stateVscdbPath)
        let d2 = ReadOnlySQLite.combinedModificationDate(atPath: aiTrackingDbPath)
        switch (d1, d2) {
        case (let a?, let b?): return max(a, b)
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (nil, nil): return nil
        }
    }

    public var resolvedStateVscdbPath: String {
        stateVscdbPath
    }

    public var resolvedAiTrackingDbPath: String {
        aiTrackingDbPath
    }

    public func readSummary() throws -> CursorLocalSummary {
        let fm = FileManager.default
        let hasStateDB = fm.fileExists(atPath: stateVscdbPath)
        let hasTrackingDB = fm.fileExists(atPath: aiTrackingDbPath)

        guard hasStateDB || hasTrackingDB else {
            return CursorLocalSummary(
                composerRecordCount: 0,
                trackingRowCount: 0,
                hasLocalDatabase: false
            )
        }

        var composerCount = 0
        if hasStateDB {
            composerCount = try ReadOnlySQLite.withConnection(atPath: stateVscdbPath) { db in
                guard try db.tableExists("cursorDiskKV") else { return 0 }
                let sql = "SELECT COUNT(*) FROM cursorDiskKV WHERE key LIKE 'composerData:%'"
                return SaturatingMath.clampedInt(from: max(0, try db.queryScalarInt64(sql) ?? 0))
            }
        }

        var trackingRows = 0
        if hasTrackingDB {
            trackingRows = try ReadOnlySQLite.withConnection(atPath: aiTrackingDbPath) { db in
                var total = 0
                for table in Self.trackingBusinessTables {
                    if try db.tableExists(table) {
                        let count = try db.queryScalarInt64("SELECT COUNT(*) FROM \(table)") ?? 0
                        total = SaturatingMath.addInt(total, SaturatingMath.clampedInt(from: max(0, count)))
                    }
                }
                return total
            }
        }

        return CursorLocalSummary(
            composerRecordCount: composerCount,
            trackingRowCount: trackingRows,
            hasLocalDatabase: true
        )
    }
}

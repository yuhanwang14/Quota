import Foundation

public struct CursorHistoryReader: Sendable {
    private let stateVscdbPath: String
    private let aiTrackingDbPath: String
    private let homeDirectory: String
    private let usesDefaultHomeRoot: Bool
    private let hasCustomStateVscdbPath: Bool
    private let hasCustomAiTrackingDbPath: Bool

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
        self.hasCustomStateVscdbPath = (stateVscdbPath != nil)
        self.hasCustomAiTrackingDbPath = (aiTrackingDbPath != nil)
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
        let d1 = (try? resolveStateVscdbTarget()).flatMap {
            ReadOnlySQLite.combinedModificationDate(atPath: $0.filePath, expectedContainmentDirectory: $0.containmentDirectory)
        }
        let d2 = (try? resolveAiTrackingTarget()).flatMap {
            ReadOnlySQLite.combinedModificationDate(atPath: $0.filePath, expectedContainmentDirectory: $0.containmentDirectory)
        }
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

    public func readSummary(timeZone: TimeZone = .current) throws -> CursorLocalSummary {
        let stateTarget = try resolveStateVscdbTarget()
        let trackingTarget = try resolveAiTrackingTarget()

        guard stateTarget != nil || trackingTarget != nil else {
            return CursorLocalSummary(
                composerRecordCount: 0,
                trackingRowCount: 0,
                hasLocalDatabase: false,
                timeZoneIdentifier: timeZone.identifier
            )
        }

        var hasStateDB = false
        var composerCount = 0
        var creations: [String: Int] = [:]
        if let stateTarget {
            do {
                composerCount = try ReadOnlySQLite.withConnection(
                    atPath: stateTarget.filePath,
                    expectedContainmentDirectory: stateTarget.containmentDirectory
                ) { db in
                    guard try db.tableExists("cursorDiskKV") else { return 0 }
                    let sql = """
                    SELECT CASE WHEN length(value) <= 4194304 AND json_valid(CAST(value AS TEXT))
                        THEN json_extract(CAST(value AS TEXT), '$.createdAt') END
                    FROM cursorDiskKV WHERE key GLOB 'composerData:*'
                    """
                    var count = 0
                    try db.forEachRow(sql) { row in
                        count = SaturatingMath.addInt(count, 1)
                        guard let ms = row.int64(at: 0), (946_684_800_000..<4_102_444_800_000).contains(ms) else { return }
                        let date = Date(timeIntervalSince1970: Double(ms) / 1000)
                        let day = TimestampNormalizer.dayString(from: date, timeZone: timeZone)
                        creations[day] = SaturatingMath.addInt(creations[day] ?? 0, 1)
                    }
                    return count
                }
                hasStateDB = true
            } catch SourceError.fileMissing {
                hasStateDB = false
            }
        }

        var hasTrackingDB = false
        var trackingRows = 0
        if let trackingTarget {
            do {
                trackingRows = try ReadOnlySQLite.withConnection(
                    atPath: trackingTarget.filePath,
                    expectedContainmentDirectory: trackingTarget.containmentDirectory
                ) { db in
                    var total = 0
                    for table in Self.trackingBusinessTables {
                        if try db.tableExists(table) {
                            let count = try db.queryScalarInt64("SELECT COUNT(*) FROM \(table)") ?? 0
                            total = SaturatingMath.addInt(total, SaturatingMath.clampedInt(from: max(0, count)))
                        }
                    }
                    return total
                }
                hasTrackingDB = true
            } catch SourceError.fileMissing {
                hasTrackingDB = false
            }
        }

        guard hasStateDB || hasTrackingDB else {
            return CursorLocalSummary(
                composerRecordCount: 0,
                trackingRowCount: 0,
                hasLocalDatabase: false,
                timeZoneIdentifier: timeZone.identifier
            )
        }

        return CursorLocalSummary(
            composerRecordCount: composerCount,
            trackingRowCount: trackingRows,
            hasLocalDatabase: true,
            composerCreations: creations.isEmpty ? nil : creations,
            timeZoneIdentifier: timeZone.identifier
        )
    }

    private func resolveStateVscdbTarget() throws -> LocalFileGuard.VerifiedTarget? {
        let trustedRoot = URL(fileURLWithPath: homeDirectory)
            .appendingPathComponent("Library/Application Support/Cursor", isDirectory: true)
            .path
        return try resolveTarget(
            customPath: hasCustomStateVscdbPath ? stateVscdbPath : nil,
            trustedRootPath: trustedRoot,
            relativeComponents: ["User", "globalStorage"],
            fileName: "state.vscdb"
        )
    }

    private func resolveAiTrackingTarget() throws -> LocalFileGuard.VerifiedTarget? {
        let trustedRoot = URL(fileURLWithPath: homeDirectory)
            .appendingPathComponent(".cursor", isDirectory: true)
            .path
        return try resolveTarget(
            customPath: hasCustomAiTrackingDbPath ? aiTrackingDbPath : nil,
            trustedRootPath: trustedRoot,
            relativeComponents: ["ai-tracking"],
            fileName: "ai-code-tracking.db"
        )
    }

    private func resolveTarget(
        customPath: String?,
        trustedRootPath: String,
        relativeComponents: [String],
        fileName: String
    ) throws -> LocalFileGuard.VerifiedTarget? {
        let result: Result<LocalFileGuard.VerifiedTarget, LocalFileGuard.GuardError>
        if let customPath {
            result = LocalFileGuard.resolveCustomTarget(forFilePath: customPath)
        } else {
            result = LocalFileGuard.resolveTrustedTarget(
                rootPath: trustedRootPath,
                relativeComponents: relativeComponents,
                fileName: fileName
            )
        }
        switch result {
        case .success(let target):
            return target
        case .failure(.missing):
            return nil
        case .failure(.rejected(let reason)), .failure(.failed(let reason)):
            throw SourceError.databaseOpenFailed(summary: TextSanitizer.sanitizeErrorSummary(reason))
        }
    }
}

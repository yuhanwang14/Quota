import CryptoKit
import Darwin
import Foundation
import QuotaShared
import os

public struct CodexRolloutScanResult: Equatable, Sendable {
    public let summary: CodexRolloutHistorySummary
    public let updatedCache: [String: CodexRolloutFileCacheEntry]

    public init(summary: CodexRolloutHistorySummary, updatedCache: [String: CodexRolloutFileCacheEntry]) {
        self.summary = summary
        self.updatedCache = updatedCache
    }
}

public struct CodexRolloutReader: Sendable {
    public static let currentReaderVersion = 3
    public static let defaultMaxDecompressedBytesPerFile: Int64 = 512 * 1024 * 1024
    public static let defaultMaxLineBytes: Int = 4 * 1024 * 1024
    public static let defaultFileTimeoutSeconds: TimeInterval = 10

    private static let ioQueue = DispatchQueue(label: "com.yuhanwang.quota.codex-rollout-io", qos: .utility)

    private static let needleSessionMeta = Array("\"session_meta\"".utf8)
    private static let needleTurnContext = Array("\"turn_context\"".utf8)
    private static let needleTokenCount = Array("\"token_count\"".utf8)

    private let customDatabasePath: String?
    private let homeDirectory: String
    private let fixedTimeZone: TimeZone?
    private let priceCatalogVersion: String
    private let toolLocator: ToolLocator
    private let maxDecompressedBytesPerFile: Int64?
    private let maxLineBytes: Int
    private let fileTimeoutSeconds: TimeInterval

    public init(
        databasePath: String? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        timeZone: TimeZone? = nil,
        priceCatalogVersion: String = ModelPriceCatalog.version,
        toolLocator: ToolLocator = ToolLocator(),
        maxDecompressedBytesPerFile: Int64? = nil,
        maxLineBytes: Int = defaultMaxLineBytes,
        fileTimeoutSeconds: TimeInterval = defaultFileTimeoutSeconds
    ) {
        self.customDatabasePath = databasePath
        self.homeDirectory = homeDirectory
        self.fixedTimeZone = timeZone
        self.priceCatalogVersion = priceCatalogVersion
        self.toolLocator = toolLocator
        self.maxDecompressedBytesPerFile = maxDecompressedBytesPerFile.map { max(1, $0) }
        self.maxLineBytes = max(64, maxLineBytes)
        self.fileTimeoutSeconds = max(0.05, fileTimeoutSeconds)
    }

    public var effectiveTimeZone: TimeZone {
        fixedTimeZone ?? (TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current)
    }

    public var isRootInstalled: Bool {
        if let customDatabasePath {
            return SourceRootCheck.isCustomDatabaseInstalled(path: customDatabasePath, expectedParentName: ".codex")
        }
        let codexDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex", isDirectory: true).path
        return SourceRootCheck.directoryExists(atPath: codexDir)
    }

    public func diagnosticsFileItem(for summary: CodexRolloutHistorySummary?) -> LocalFileDiagnosticItem {
        let fm = FileManager.default
        let sessionsDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex/sessions", isDirectory: true).path
        let archivedDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex/archived_sessions", isDirectory: true).path
        let exists = fm.fileExists(atPath: sessionsDir) || fm.fileExists(atPath: archivedDir)

        let noteKind: LocalFileNoteKind? = summary.map {
            .codexRolloutSummary(
                resolved: $0.resolvedFileCount,
                reused: $0.reusedCachedFileCount,
                missing: $0.missingFileCount,
                missingZstd: $0.missingZstdFileCount,
                overLimit: $0.overLimitFileCount,
                timedOut: $0.timedOutFileCount,
                failed: $0.failedFileCount,
                skippedLines: $0.skippedLineCount
            )
        }
        let item = LocalFileDiagnosticItem(
            label: LocalFileDiagnosticKind.codexRolloutLogs.localizedLabel(locale: Locale(identifier: "en")),
            labelKind: .codexRolloutLogs,
            displayPath: "~/.codex/sessions + ~/.codex/archived_sessions",
            exists: exists,
            byteSize: nil,
            modifiedAt: nil,
            note: nil,
            noteKind: noteKind
        )
        return LocalFileDiagnosticItem(
            label: item.label,
            labelKind: item.labelKind,
            displayPath: item.displayPath,
            exists: item.exists,
            byteSize: item.byteSize,
            modifiedAt: item.modifiedAt,
            note: item.localizedNote(locale: Locale(identifier: "en")),
            noteKind: noteKind
        )
    }

    public static func inactiveDiagnosticsFileItem(availability: DataSourceAvailability) -> LocalFileDiagnosticItem {
        LocalFileDiagnosticItem(
            label: LocalFileDiagnosticKind.codexRolloutLogs.localizedLabel(locale: Locale(identifier: "en")),
            labelKind: .codexRolloutLogs,
            displayPath: "~/.codex/sessions + ~/.codex/archived_sessions",
            exists: false,
            byteSize: nil,
            modifiedAt: nil,
            availability: availability
        )
    }

    public func needsRescan(
        cutoffDate: Date?,
        cachedEntries: [String: CodexRolloutFileCacheEntry],
        summary: CodexRolloutHistorySummary?
    ) async -> Bool {
        let dbPathOverride = customDatabasePath
        let home = homeDirectory
        let tz = effectiveTimeZone
        return await withCheckedContinuation { continuation in
            Self.ioQueue.async {
                let result = Self.checkNeedsRescan(
                    customDatabasePath: dbPathOverride,
                    homeDirectory: home,
                    cutoffDate: cutoffDate,
                    timeZone: tz,
                    cachedEntries: cachedEntries,
                    summary: summary
                )
                continuation.resume(returning: result)
            }
        }
    }

    public func scan(
        cutoffDate: Date?,
        cachedEntries: [String: CodexRolloutFileCacheEntry] = [:],
        scanUpperBound: Date? = nil
    ) async throws -> CodexRolloutScanResult {
        let dbPathOverride = customDatabasePath
        let home = homeDirectory
        let tz = effectiveTimeZone
        let resolvedZstdPath = await toolLocator.resolve(.zstd)
        let maxBytes = maxDecompressedBytesPerFile
        let maxLine = maxLineBytes
        let timeoutSec = fileTimeoutSeconds
        let cancelFlag = OSAllocatedUnfairLock(initialState: false)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                Self.ioQueue.async {
                    do {
                        let result = try Self.performScan(
                            customDatabasePath: dbPathOverride,
                            homeDirectory: home,
                            cutoffDate: cutoffDate,
                            scanUpperBound: scanUpperBound,
                            timeZone: tz,
                            zstdPath: resolvedZstdPath,
                            maxDecompressedBytesPerFile: maxBytes,
                            maxLineBytes: maxLine,
                            fileTimeoutSeconds: timeoutSec,
                            cachedEntries: cachedEntries,
                            isCancelled: { cancelFlag.withLock { $0 } }
                        )
                        continuation.resume(returning: result)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancelFlag.withLock { $0 = true }
        }
    }

    private static func checkNeedsRescan(
        customDatabasePath: String?,
        homeDirectory: String,
        cutoffDate: Date?,
        timeZone: TimeZone,
        cachedEntries: [String: CodexRolloutFileCacheEntry],
        summary: CodexRolloutHistorySummary?
    ) -> Bool {
        guard let summary else {
            return true
        }
        if summary.hasPartialFailure {
            return true
        }

        let checkUpperBound: Date?
        if let existingUpper = summary.scanUpperBound {
            guard let cutoffDate, cutoffDate == existingUpper else {
                return true
            }
            checkUpperBound = existingUpper
        } else if summary.events != nil {
            checkUpperBound = cutoffDate
        } else {
            guard summary.cutoffDate == cutoffDate else {
                return true
            }
            checkUpperBound = cutoffDate
        }

        guard let dbTarget = try? CodexHistoryReader(
            databasePath: customDatabasePath,
            homeDirectory: homeDirectory,
            timeZone: timeZone
        ).resolveVerifiedDatabaseTarget() else {
            return true
        }
        guard let threadRows = try? readThreadRows(
            fromDatabaseAt: dbTarget.filePath,
            containmentDirectory: dbTarget.containmentDirectory
        ) else {
            return true
        }

        let allowedRoots = openAllowedRolloutRoots(homeDirectory: homeDirectory)
        defer { allowedRoots.closeAll() }

        var seenResolvedPaths = Set<String>()
        var seenPathHashes = Set<String>()

        for row in threadRows {
            if let checkUpperBound, row.createdAt >= checkUpperBound {
                continue
            }
            guard let rawPath = row.rolloutPath,
                  !rawPath.isEmpty else {
                continue
            }
            switch resolveRolloutFile(rawPath: rawPath, allowedRoots: allowedRoots) {
            case .found(var resolved):
                defer { resolved.closeParentFDIfOwned() }
                guard seenResolvedPaths.insert(resolved.resolvedPath).inserted else { continue }
                seenPathHashes.insert(resolved.lstatFingerprint.pathHash)
                guard let cached = cachedEntries[resolved.lstatFingerprint.pathHash],
                      isCacheCompatible(cached, fingerprint: resolved.lstatFingerprint) else {
                    return true
                }
            case .missing, .rejected, .failed:
                return true
            }
        }

        return seenPathHashes != Set(cachedEntries.keys)
    }

    static func defaultByteLimit(createdAt: Date, updatedAt: Date, upperBound: Date?) -> Int64 {
        guard let upperBound, createdAt < upperBound, updatedAt >= upperBound else {
            return defaultMaxDecompressedBytesPerFile
        }
        return 1_024 * 1_024 * 1_024
    }

    private static func performScan(
        customDatabasePath: String?,
        homeDirectory: String,
        cutoffDate: Date?,
        scanUpperBound: Date?,
        timeZone: TimeZone,
        zstdPath: String?,
        maxDecompressedBytesPerFile: Int64?,
        maxLineBytes: Int,
        fileTimeoutSeconds: TimeInterval,
        cachedEntries: [String: CodexRolloutFileCacheEntry],
        isCancelled: () -> Bool
    ) throws -> CodexRolloutScanResult {
        if isCancelled() {
            throw CancellationError()
        }

        guard let dbTarget = try CodexHistoryReader(
            databasePath: customDatabasePath,
            homeDirectory: homeDirectory,
            timeZone: timeZone
        ).resolveVerifiedDatabaseTarget() else {
            throw SourceError.fileMissing
        }

        let effectiveScanUpperBound = scanUpperBound ?? cutoffDate
        let threadRows = try readThreadRows(
            fromDatabaseAt: dbTarget.filePath,
            containmentDirectory: dbTarget.containmentDirectory
        )
        var scannedThreads: [ThreadIndexRow] = []
        var threadMetas: [CodexRolloutThreadMeta] = []

        for row in threadRows {
            if let effectiveScanUpperBound, row.createdAt >= effectiveScanUpperBound {
                continue
            }
            let isSub = CodexHistoryReader.isSubagent(
                agentRole: row.agentRole,
                threadSource: row.threadSource,
                source: row.source
            )
            threadMetas.append(
                CodexRolloutThreadMeta(
                    createdAt: row.createdAt.timeIntervalSince1970,
                    updatedAt: row.updatedAt.timeIntervalSince1970,
                    isSubagent: isSub
                )
            )
            scannedThreads.append(row)
        }

        let allowedRoots = openAllowedRolloutRoots(homeDirectory: homeDirectory)
        defer { allowedRoots.closeAll() }

        var seenResolvedPaths = Set<String>()
        var newCache: [String: CodexRolloutFileCacheEntry] = [:]
        var activeJobs: [(entry: CodexRolloutFileCacheEntry, fallbackModel: String?)] = []
        var resolvedFileCount = 0
        var missingFileCount = 0
        var missingZstdFileCount = 0
        var reusedCachedFileCount = 0
        var failedFileCount = 0
        var overLimitFileCount = 0
        var timedOutFileCount = 0
        var skippedLineCount = 0

        for thread in scannedThreads {
            if isCancelled() {
                throw CancellationError()
            }
            guard let rawPath = thread.rolloutPath, !rawPath.isEmpty else {
                continue
            }

            switch resolveRolloutFile(rawPath: rawPath, allowedRoots: allowedRoots) {
            case .found(var resolved):
                defer { resolved.closeParentFDIfOwned() }
                guard seenResolvedPaths.insert(resolved.resolvedPath).inserted else {
                    continue
                }
                resolvedFileCount = SaturatingMath.addInt(resolvedFileCount, 1)

                if let cached = cachedEntries[resolved.lstatFingerprint.pathHash],
                   isCacheCompatible(cached, fingerprint: resolved.lstatFingerprint) {
                    newCache[resolved.lstatFingerprint.pathHash] = cached
                    activeJobs.append((cached, thread.model))
                    reusedCachedFileCount = SaturatingMath.addInt(reusedCachedFileCount, 1)
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, cached.skippedLineCount)
                    continue
                }

                if resolved.isCompressed && zstdPath == nil {
                    missingZstdFileCount = SaturatingMath.addInt(missingZstdFileCount, 1)
                    continue
                }

                let openedFile: OpenedRolloutFile
                switch openVerifiedRolloutDescriptor(resolved: resolved) {
                case .opened(let opened):
                    openedFile = opened
                case .missing:
                    resolvedFileCount = max(0, resolvedFileCount - 1)
                    missingFileCount = SaturatingMath.addInt(missingFileCount, 1)
                    continue
                case .rejected, .failed:
                    failedFileCount = SaturatingMath.addInt(failedFileCount, 1)
                    continue
                }

                if let cached = cachedEntries[openedFile.fingerprint.pathHash],
                   isCacheCompatible(cached, fingerprint: openedFile.fingerprint) {
                    Darwin.close(openedFile.fd)
                    newCache[openedFile.fingerprint.pathHash] = cached
                    activeJobs.append((cached, thread.model))
                    reusedCachedFileCount = SaturatingMath.addInt(reusedCachedFileCount, 1)
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, cached.skippedLineCount)
                    continue
                }

                let parsedOutcome = parseRolloutFile(
                    openedFile: openedFile,
                    thread: thread,
                    zstdPath: zstdPath,
                    maxDecompressedBytesPerFile: maxDecompressedBytesPerFile ?? defaultByteLimit(
                        createdAt: thread.createdAt, updatedAt: thread.updatedAt, upperBound: effectiveScanUpperBound
                    ),
                    maxLineBytes: maxLineBytes,
                    fileTimeoutSeconds: fileTimeoutSeconds,
                    isCancelled: isCancelled
                )

                switch parsedOutcome {
                case .success(let entry):
                    let sanitized = entry.sanitized()
                    newCache[openedFile.fingerprint.pathHash] = sanitized
                    activeJobs.append((sanitized, thread.model))
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, sanitized.skippedLineCount)
                case .overLimit:
                    overLimitFileCount = SaturatingMath.addInt(overLimitFileCount, 1)
                case .timedOut:
                    timedOutFileCount = SaturatingMath.addInt(timedOutFileCount, 1)
                case .failed:
                    failedFileCount = SaturatingMath.addInt(failedFileCount, 1)
                case .cancelled:
                    throw CancellationError()
                }
            case .missing:
                missingFileCount = SaturatingMath.addInt(missingFileCount, 1)
                continue
            case .rejected, .failed:
                failedFileCount = SaturatingMath.addInt(failedFileCount, 1)
                continue
            }
        }

        if missingZstdFileCount > 0 && activeJobs.isEmpty
            && failedFileCount == 0 && missingFileCount == 0
            && overLimitFileCount == 0 && timedOutFileCount == 0 {
            throw SourceError.binaryNotFound(tool: "zstd")
        }

        let summary = buildSummary(
            jobs: activeJobs,
            cutoffDate: cutoffDate,
            scanUpperBound: effectiveScanUpperBound,
            timeZone: timeZone,
            threadMetas: threadMetas,
            resolvedFileCount: resolvedFileCount,
            missingFileCount: missingFileCount,
            missingZstdFileCount: missingZstdFileCount,
            reusedCachedFileCount: reusedCachedFileCount,
            failedFileCount: failedFileCount,
            overLimitFileCount: overLimitFileCount,
            timedOutFileCount: timedOutFileCount,
            skippedLineCount: skippedLineCount
        )

        return CodexRolloutScanResult(summary: summary, updatedCache: newCache)
    }

    private struct ThreadIndexRow {
        let threadID: String
        let createdAt: Date
        let updatedAt: Date
        let model: String?
        let rolloutPath: String?
        let agentRole: String?
        let threadSource: String?
        let source: String?
    }

    private static func readThreadRows(fromDatabaseAt dbPath: String, containmentDirectory: String) throws -> [ThreadIndexRow] {
        try ReadOnlySQLite.withConnection(atPath: dbPath, expectedContainmentDirectory: containmentDirectory) { db in
            let cols = try db.tableColumns("threads")
            guard cols.contains("created_at") else {
                throw SourceError.decodeFailed(summary: "threads schema missing created_at")
            }

            let idExpr = cols.contains("id") ? "id" : "NULL"
            let updatedExpr = cols.contains("updated_at") ? "updated_at" : "created_at"
            let modelExpr = cols.contains("model") ? "model" : "NULL"
            let rolloutPathExpr = cols.contains("rollout_path") ? "rollout_path" : "NULL"
            let roleExpr = cols.contains("agent_role") ? "agent_role" : "NULL"
            let threadSourceExpr = cols.contains("thread_source") ? "thread_source" : "NULL"
            let sourceExpr = cols.contains("source") ? "source" : "NULL"

            let sql = """
            SELECT \(idExpr), created_at, \(updatedExpr), \(modelExpr), \(rolloutPathExpr), \(roleExpr), \(threadSourceExpr), \(sourceExpr)
            FROM threads
            """
            var rowIndex = 0
            return try db.queryRows(sql) { row in
                defer { rowIndex += 1 }
                let rawID = row.text(at: 0)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let threadID = (rawID?.isEmpty == false) ? rawID! : "row-\(rowIndex)"
                let createdSec = row.double(at: 1) ?? 0
                let updatedSec = row.double(at: 2) ?? createdSec
                let createdAt = TimestampNormalizer.date(fromNumeric: createdSec) ?? Date(timeIntervalSince1970: createdSec)
                let updatedAt = TimestampNormalizer.date(fromNumeric: updatedSec) ?? Date(timeIntervalSince1970: updatedSec)
                return ThreadIndexRow(
                    threadID: threadID,
                    createdAt: createdAt,
                    updatedAt: updatedAt,
                    model: row.text(at: 3),
                    rolloutPath: row.text(at: 4),
                    agentRole: row.text(at: 5),
                    threadSource: row.text(at: 6),
                    source: row.text(at: 7)
                )
            }
        }
    }

    private enum RolloutRootKind {
        case sessions
        case archived
    }

    private final class AllowedRolloutRoots {
        var sessionsFD: Int32
        let sessionsCanonical: String?
        let sessionsCanonicalPrefix: String?
        let sessionsRawPrefixes: [String]

        var archivedFD: Int32
        let archivedCanonical: String?
        let archivedCanonicalPrefix: String?
        let archivedRawPrefixes: [String]

        init(
            sessionsFD: Int32,
            sessionsCanonical: String?,
            sessionsRawDirs: [String],
            archivedFD: Int32,
            archivedCanonical: String?,
            archivedRawDirs: [String]
        ) {
            self.sessionsFD = sessionsFD
            self.sessionsCanonical = sessionsCanonical
            self.sessionsCanonicalPrefix = sessionsCanonical.map { $0 == "/" ? "/" : $0 + "/" }
            self.sessionsRawPrefixes = Self.deduplicatedPrefixes(sessionsRawDirs)

            self.archivedFD = archivedFD
            self.archivedCanonical = archivedCanonical
            self.archivedCanonicalPrefix = archivedCanonical.map { $0 == "/" ? "/" : $0 + "/" }
            self.archivedRawPrefixes = Self.deduplicatedPrefixes(archivedRawDirs)
        }

        func closeAll() {
            if sessionsFD >= 0 {
                Darwin.close(sessionsFD)
                sessionsFD = -1
            }
            if archivedFD >= 0 {
                Darwin.close(archivedFD)
                archivedFD = -1
            }
        }

        deinit {
            closeAll()
        }

        func matchRawPath(_ trimmedPath: String) -> (rootKind: RolloutRootKind, components: [String])? {
            if let canonicalPrefix = sessionsCanonicalPrefix, trimmedPath.hasPrefix(canonicalPrefix) {
                let rel = String(trimmedPath.dropFirst(canonicalPrefix.count))
                return (.sessions, rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init))
            }
            for rawPrefix in sessionsRawPrefixes where trimmedPath.hasPrefix(rawPrefix) {
                let rel = String(trimmedPath.dropFirst(rawPrefix.count))
                return (.sessions, rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init))
            }
            if let canonicalPrefix = archivedCanonicalPrefix, trimmedPath.hasPrefix(canonicalPrefix) {
                let rel = String(trimmedPath.dropFirst(canonicalPrefix.count))
                return (.archived, rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init))
            }
            for rawPrefix in archivedRawPrefixes where trimmedPath.hasPrefix(rawPrefix) {
                let rel = String(trimmedPath.dropFirst(rawPrefix.count))
                return (.archived, rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init))
            }
            return nil
        }

        private static func deduplicatedPrefixes(_ dirs: [String]) -> [String] {
            var seen = Set<String>()
            var result: [String] = []
            for dir in dirs {
                let prefix = directoryPrefix(dir)
                if seen.insert(prefix).inserted {
                    result.append(prefix)
                }
            }
            return result
        }

        private static func directoryPrefix(_ path: String) -> String {
            var trimmed = path
            while trimmed.count > 1 && trimmed.hasSuffix("/") {
                trimmed.removeLast()
            }
            return trimmed == "/" ? "/" : trimmed + "/"
        }
    }

    private struct ResolvedRolloutFile {
        var parentFD: Int32
        var ownsParentFD: Bool
        let leafComponent: String
        let matchedPrefix: String
        let resolvedPath: String
        let isCompressed: Bool
        let device: UInt64
        let inode: UInt64
        let lstatFingerprint: CodexRolloutFileFingerprint

        mutating func closeParentFDIfOwned() {
            if ownsParentFD && parentFD >= 0 {
                Darwin.close(parentFD)
            }
            ownsParentFD = false
            parentFD = -1
        }
    }

    private struct OpenedRolloutFile {
        let fd: Int32
        let fileSize: Int64
        let isCompressed: Bool
        let fingerprint: CodexRolloutFileFingerprint
    }

    private enum RolloutResolution {
        case found(ResolvedRolloutFile)
        case missing
        case rejected
        case failed
    }

    private enum RolloutOpenResult {
        case opened(OpenedRolloutFile)
        case missing
        case rejected
        case failed
    }

    private static func openAllowedRolloutRoots(homeDirectory: String) -> AllowedRolloutRoots {
        let codexRawDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex", isDirectory: true).path
        let sessionsRawDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex/sessions", isDirectory: true).path
        let archivedRawDir = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex/archived_sessions", isDirectory: true).path
        var sessionsRawDirs = [sessionsRawDir]
        var archivedRawDirs = [archivedRawDir]
        if let canonicalHome = canonicalDirectoryRoot(atPath: homeDirectory), canonicalHome != homeDirectory {
            sessionsRawDirs.append(URL(fileURLWithPath: canonicalHome).appendingPathComponent(".codex/sessions", isDirectory: true).path)
            archivedRawDirs.append(URL(fileURLWithPath: canonicalHome).appendingPathComponent(".codex/archived_sessions", isDirectory: true).path)
        }

        guard case .success(let codexDir) = LocalFileGuard.openVerifiedTrustedRoot(
            rootPath: codexRawDir,
            relativeComponents: []
        ) else {
            return AllowedRolloutRoots(
                sessionsFD: -1, sessionsCanonical: nil, sessionsRawDirs: sessionsRawDirs,
                archivedFD: -1, archivedCanonical: nil, archivedRawDirs: archivedRawDirs
            )
        }
        var codexFD = codexDir.fd
        guard ensureFDAboveStderr(&codexFD) else {
            if codexFD >= 0 { Darwin.close(codexFD) }
            return AllowedRolloutRoots(
                sessionsFD: -1, sessionsCanonical: nil, sessionsRawDirs: sessionsRawDirs,
                archivedFD: -1, archivedCanonical: nil, archivedRawDirs: archivedRawDirs
            )
        }
        defer { Darwin.close(codexFD) }

        let sessions = openPinnedRootSubdir(parentFD: codexFD, name: "sessions")
        let archived = openPinnedRootSubdir(parentFD: codexFD, name: "archived_sessions")
        return AllowedRolloutRoots(
            sessionsFD: sessions.fd,
            sessionsCanonical: sessions.canonicalPath,
            sessionsRawDirs: sessionsRawDirs,
            archivedFD: archived.fd,
            archivedCanonical: archived.canonicalPath,
            archivedRawDirs: archivedRawDirs
        )
    }

    private static func openPinnedRootSubdir(parentFD: Int32, name: String) -> (fd: Int32, canonicalPath: String?) {
        var fd = Darwin.openat(parentFD, name, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else {
            return (-1, nil)
        }
        guard ensureFDAboveStderr(&fd) else {
            if fd >= 0 { Darwin.close(fd) }
            return (-1, nil)
        }
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFDIR,
              let canonical = pathFromFD(fd) else {
            Darwin.close(fd)
            return (-1, nil)
        }
        return (fd, canonical)
    }

    private static func resolveRolloutFile(rawPath: String, allowedRoots: AllowedRolloutRoots) -> RolloutResolution {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("\0"),
              !containsDotDotSegment(trimmed) else {
            return .rejected
        }

        guard let matched = allowedRoots.matchRawPath(trimmed) else {
            return .rejected
        }
        guard !matched.components.isEmpty,
              matched.components.allSatisfy({ isSafeSingleFilenameComponent($0) }) else {
            return .rejected
        }

        let primaryComponents = matched.components
        var primaryVariants: [[String]] = [primaryComponents]
        if let last = primaryComponents.last, !last.hasSuffix(".zst") {
            var zstVariant = primaryComponents
            zstVariant[zstVariant.count - 1] = last + ".zst"
            primaryVariants.append(zstVariant)
        }

        var sawFailed = false
        switch matched.rootKind {
        case .sessions:
            for variant in primaryVariants {
                switch inspectRolloutCandidate(
                    rootFD: allowedRoots.sessionsFD,
                    rootPrefix: allowedRoots.sessionsCanonicalPrefix,
                    components: variant
                ) {
                case .found(let resolved):
                    return .found(resolved)
                case .rejected:
                    return .rejected
                case .missing:
                    continue
                case .failed:
                    sawFailed = true
                    continue
                }
            }

            if let baseName = primaryComponents.last, isSafeSingleFilenameComponent(baseName) {
                var archivedVariants: [[String]] = [[baseName]]
                if !baseName.hasSuffix(".zst") {
                    archivedVariants.append([baseName + ".zst"])
                }
                for variant in archivedVariants {
                    switch inspectRolloutCandidate(
                        rootFD: allowedRoots.archivedFD,
                        rootPrefix: allowedRoots.archivedCanonicalPrefix,
                        components: variant
                    ) {
                    case .found(let resolved):
                        return .found(resolved)
                    case .rejected:
                        return .rejected
                    case .missing:
                        continue
                    case .failed:
                        sawFailed = true
                        continue
                    }
                }
            }

        case .archived:
            for variant in primaryVariants {
                switch inspectRolloutCandidate(
                    rootFD: allowedRoots.archivedFD,
                    rootPrefix: allowedRoots.archivedCanonicalPrefix,
                    components: variant
                ) {
                case .found(let resolved):
                    return .found(resolved)
                case .rejected:
                    return .rejected
                case .missing:
                    continue
                case .failed:
                    sawFailed = true
                    continue
                }
            }
        }

        return sawFailed ? .failed : .missing
    }

    private static func inspectRolloutCandidate(
        rootFD: Int32,
        rootPrefix: String?,
        components: [String]
    ) -> RolloutResolution {
        guard rootFD >= 0, let rootPrefix else {
            return .missing
        }
        guard !components.isEmpty,
              components.allSatisfy({ isSafeSingleFilenameComponent($0) }) else {
            return .rejected
        }

        var dirFD = rootFD
        var ownsDirFD = false
        func closeOwnedDir() {
            if ownsDirFD && dirFD >= 0 {
                Darwin.close(dirFD)
            }
            ownsDirFD = false
            dirFD = -1
        }

        for dirComponent in components.dropLast() {
            var nextFD = Darwin.openat(dirFD, dirComponent, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            if nextFD < 0 {
                let err = errno
                closeOwnedDir()
                if err == ENOENT {
                    return .missing
                }
                if err == ELOOP || err == ENOTDIR {
                    return .rejected
                }
                return .failed
            }
            guard ensureFDAboveStderr(&nextFD) else {
                closeOwnedDir()
                if nextFD >= 0 { Darwin.close(nextFD) }
                return .failed
            }
            closeOwnedDir()
            dirFD = nextFD
            ownsDirFD = true
        }

        let leafComponent = components[components.count - 1]
        var st = stat()
        if Darwin.fstatat(dirFD, leafComponent, &st, AT_SYMLINK_NOFOLLOW) != 0 {
            let err = errno
            closeOwnedDir()
            if err == ENOENT || err == ENOTDIR {
                return .missing
            }
            if err == ELOOP {
                return .rejected
            }
            return .failed
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            closeOwnedDir()
            return .rejected
        }
        guard let parentPath = pathFromFD(dirFD) else {
            closeOwnedDir()
            return .failed
        }
        let resolvedPath = parentPath == "/" ? "/\(leafComponent)" : "\(parentPath)/\(leafComponent)"
        guard resolvedPath.hasPrefix(rootPrefix) else {
            closeOwnedDir()
            return .rejected
        }

        let dev = UInt64(st.st_dev)
        let ino = UInt64(st.st_ino)
        let fileSize = max(0, Int64(st.st_size))
        let mtimeSec = Int64(st.st_mtimespec.tv_sec)
        let mtimeNsec = Int64(st.st_mtimespec.tv_nsec)
        let pathHash = sha256HexPrefix(resolvedPath, length: 16)

        return .found(
            ResolvedRolloutFile(
                parentFD: dirFD,
                ownsParentFD: ownsDirFD,
                leafComponent: leafComponent,
                matchedPrefix: rootPrefix,
                resolvedPath: resolvedPath,
                isCompressed: resolvedPath.hasSuffix(".zst"),
                device: dev,
                inode: ino,
                lstatFingerprint: CodexRolloutFileFingerprint(
                    pathHash: pathHash,
                    fileSize: fileSize,
                    mtimeSec: mtimeSec,
                    mtimeNsec: mtimeNsec,
                    device: dev,
                    inode: ino
                )
            )
        )
    }

    private static func openVerifiedRolloutDescriptor(resolved: ResolvedRolloutFile) -> RolloutOpenResult {
        switch openVerifiedRegularLeaf(
            parentFD: resolved.parentFD,
            leafComponent: resolved.leafComponent,
            expectedDevice: resolved.device,
            expectedInode: resolved.inode,
            expectedPath: resolved.resolvedPath,
            matchedPrefix: resolved.matchedPrefix
        ) {
        case .opened(let fd, let fdSt):
            let dev = UInt64(fdSt.st_dev)
            let ino = UInt64(fdSt.st_ino)
            let fileSize = max(0, Int64(fdSt.st_size))
            let fingerprint = CodexRolloutFileFingerprint(
                pathHash: resolved.lstatFingerprint.pathHash,
                fileSize: fileSize,
                mtimeSec: Int64(fdSt.st_mtimespec.tv_sec),
                mtimeNsec: Int64(fdSt.st_mtimespec.tv_nsec),
                device: dev,
                inode: ino
            )
            return .opened(
                OpenedRolloutFile(
                    fd: fd,
                    fileSize: fileSize,
                    isCompressed: resolved.isCompressed,
                    fingerprint: fingerprint
                )
            )
        case .missing:
            return .missing
        case .rejected:
            return .rejected
        case .failed:
            return .failed
        }
    }

    enum VerifiedLeafOpenOutcome {
        case opened(fd: Int32, stat: stat)
        case missing
        case rejected
        case failed
    }

    static func openVerifiedRegularLeaf(
        parentFD: Int32,
        leafComponent: String,
        expectedDevice: UInt64?,
        expectedInode: UInt64?,
        expectedPath: String?,
        matchedPrefix: String?
    ) -> VerifiedLeafOpenOutcome {
        guard parentFD >= 0, isSafeSingleFilenameComponent(leafComponent) else {
            return .rejected
        }
        var fd = Darwin.openat(parentFD, leafComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 {
            let err = errno
            if err == ENOENT {
                return .missing
            }
            if err == ELOOP || err == ENOTDIR || err == EISDIR {
                return .rejected
            }
            return .failed
        }

        guard ensureFDAboveStderr(&fd) else {
            if fd >= 0 { Darwin.close(fd) }
            return .failed
        }

        var fdSt = stat()
        guard Darwin.fstat(fd, &fdSt) == 0 else {
            Darwin.close(fd)
            return .failed
        }
        guard (fdSt.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(fd)
            return .rejected
        }
        if let expectedDevice, UInt64(fdSt.st_dev) != expectedDevice {
            Darwin.close(fd)
            return .rejected
        }
        if let expectedInode, UInt64(fdSt.st_ino) != expectedInode {
            Darwin.close(fd)
            return .rejected
        }
        if expectedPath != nil || matchedPrefix != nil {
            guard let fdPath = pathFromFD(fd) else {
                Darwin.close(fd)
                return .rejected
            }
            if let expectedPath, fdPath != expectedPath {
                Darwin.close(fd)
                return .rejected
            }
            if let matchedPrefix, !fdPath.hasPrefix(matchedPrefix) {
                Darwin.close(fd)
                return .rejected
            }
        }

        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        guard flags >= 0 else {
            Darwin.close(fd)
            return .failed
        }
        if (flags & O_NONBLOCK) != 0 {
            guard Darwin.fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) == 0 else {
                Darwin.close(fd)
                return .failed
            }
        }

        return .opened(fd: fd, stat: fdSt)
    }

    @discardableResult
    static func ensureFDAboveStderr(_ fd: inout Int32) -> Bool {
        guard fd >= 0 else { return false }
        if fd > STDERR_FILENO {
            let flags = Darwin.fcntl(fd, F_GETFD, 0)
            guard flags >= 0, Darwin.fcntl(fd, F_SETFD, flags | FD_CLOEXEC) == 0 else {
                return false
            }
            return true
        }
        let lifted = Darwin.fcntl(fd, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
        Darwin.close(fd)
        fd = lifted
        return lifted > STDERR_FILENO
    }

    private static func pathFromFD(_ fd: Int32) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let ok = pathBuffer.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return Darwin.fcntl(fd, F_GETPATH, base) == 0
        }
        guard ok else { return nil }
        return pathBuffer.withUnsafeBufferPointer { buf -> String in
            guard let base = buf.baseAddress else { return "" }
            return String(cString: base)
        }
    }

    private static func canonicalDirectoryRoot(atPath path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            return nil
        }
        return resolveRealPathWithErrno(path).path
    }

    private static func containsDotDotSegment(_ path: String) -> Bool {
        path.split(separator: "/").contains("..")
    }

    private static func isSafeSingleFilenameComponent(_ name: String) -> Bool {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\0") else {
            return false
        }
        return (name as NSString).lastPathComponent == name
    }

    private static func resolveRealPathWithErrno(_ path: String) -> (path: String?, err: Int32) {
        errno = 0
        guard let ptr = realpath(path, nil) else {
            return (nil, errno)
        }
        defer { free(ptr) }
        return (String(cString: ptr), 0)
    }

    private static func sha256HexPrefix(_ input: String, length: Int) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(length))
    }

    private static func isCacheCompatible(
        _ entry: CodexRolloutFileCacheEntry,
        fingerprint: CodexRolloutFileFingerprint
    ) -> Bool {
        entry.readerVersion == currentReaderVersion
            && entry.fingerprint.hasFileIdentity
            && fingerprint.hasFileIdentity
            && entry.fingerprint == fingerprint
            && entry.events.allSatisfy { $0.timestamp != nil }
    }

    private enum ParseOutcome {
        case success(CodexRolloutFileCacheEntry)
        case overLimit
        case timedOut
        case failed
        case cancelled
    }

    private enum StreamReadStatus {
        case ok
        case overLimit
        case timedOut
        case failed
        case cancelled
    }

    private final class LineParserState {
        var sessionID: String
        var forkedFromID: String?
        var currentModel: String?
        var seenTotalTuples = Set<CodexTotalUsageTuple>()
        var orderedTotalTuples: [CodexTotalUsageTuple] = []
        var events: [CodexCachedTokenEvent] = []
        var skippedLineCount = 0

        private let decoder = JSONDecoder()

        init(defaultThreadID: String) {
            self.sessionID = defaultThreadID
        }

        func consumeLine(_ rawSlice: Data) {
            var trimmed = rawSlice
            if trimmed.last == 0x0D {
                trimmed.removeLast()
            }
            guard !trimmed.isEmpty else { return }
            guard Self.matchesTargetNeedle(trimmed) else { return }

            guard let header = try? decoder.decode(RawLineHeader.self, from: trimmed) else {
                skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                return
            }

            switch header.type {
            case "session_meta":
                guard let line = try? decoder.decode(RawSessionMetaLine.self, from: trimmed) else {
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                    return
                }
                if let id = line.payload?.id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
                    sessionID = id
                }
                if let forked = line.payload?.forkedFromID?.trimmingCharacters(in: .whitespacesAndNewlines), !forked.isEmpty {
                    forkedFromID = forked
                }

            case "turn_context":
                currentModel = nil
                guard let line = try? decoder.decode(RawTurnContextLine.self, from: trimmed) else {
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                    return
                }
                if let model = line.payload?.model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
                    currentModel = model
                }

            case "event_msg":
                guard let typeOnly = try? decoder.decode(RawEventMsgTypeLine.self, from: trimmed) else {
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                    return
                }
                guard typeOnly.payload?.type == "token_count" else {
                    return
                }
                guard let tokenLine = try? decoder.decode(RawTokenCountLine.self, from: trimmed) else {
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                    return
                }
                guard let info = tokenLine.payload?.info,
                      let last = info.lastTokenUsage else {
                    return
                }
                guard let eventTimestamp = header.timestamp?.date else {
                    skippedLineCount = SaturatingMath.addInt(skippedLineCount, 1)
                    return
                }

                var tupleIndex: Int?
                if let total = info.totalTokenUsage {
                    let tuple = CodexTotalUsageTuple(
                        inputTokens: max(0, total.inputTokens ?? 0),
                        cachedInputTokens: max(0, total.cachedInputTokens ?? 0),
                        outputTokens: max(0, total.outputTokens ?? 0),
                        reasoningOutputTokens: max(0, total.reasoningOutputTokens ?? 0),
                        totalTokens: max(0, total.totalTokens ?? 0)
                    )
                    guard seenTotalTuples.insert(tuple).inserted else {
                        return
                    }
                    tupleIndex = orderedTotalTuples.count
                    orderedTotalTuples.append(tuple)
                }

                let rawInput = max(0, last.inputTokens ?? 0)
                let rawCached = max(0, last.cachedInputTokens ?? 0)
                let rawOutput = max(0, last.outputTokens ?? 0)
                let rawReasoning = max(0, last.reasoningOutputTokens ?? 0)

                if rawInput == 0 && rawOutput == 0 {
                    return
                }

                let cachedModel = currentModel.map { ModelCanonicalizer.canonicalID($0) } ?? ""
                let nonCachedInput = SaturatingMath.clampedSub(rawInput, rawCached)

                events.append(
                    CodexCachedTokenEvent(
                        totalTupleIndex: tupleIndex,
                        timestamp: eventTimestamp.timeIntervalSince1970,
                        day: nil,
                        model: cachedModel,
                        nonCachedInputTokens: nonCachedInput,
                        cachedInputTokens: rawCached,
                        cacheWriteTokens: 0,
                        outputTokens: rawOutput,
                        reasoningOutputTokens: rawReasoning
                    )
                )

            default:
                return
            }
        }

        private static func matchesTargetNeedle(_ data: Data) -> Bool {
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return false }
                let count = rawBuf.count
                return containsNeedle(base, count, needleTokenCount)
                    || containsNeedle(base, count, needleTurnContext)
                    || containsNeedle(base, count, needleSessionMeta)
            }
        }

        private static func containsNeedle(_ base: UnsafeRawPointer, _ length: Int, _ needle: [UInt8]) -> Bool {
            guard length >= needle.count else { return false }
            return needle.withUnsafeBytes { needleBuf in
                guard let needlePtr = needleBuf.baseAddress else { return false }
                return Darwin.memmem(base, length, needlePtr, needle.count) != nil
            }
        }
    }

    private struct RawLineHeader: Decodable {
        let timestamp: FlexibleTimestamp?
        let type: String?
    }

    private struct RawSessionMetaPayload: Decodable {
        let id: String?
        let forkedFromID: String?

        enum CodingKeys: String, CodingKey {
            case id
            case forkedFromID = "forked_from_id"
        }
    }

    private struct RawSessionMetaLine: Decodable {
        let payload: RawSessionMetaPayload?
    }

    private struct RawTurnContextPayload: Decodable {
        let model: String?
    }

    private struct RawTurnContextLine: Decodable {
        let payload: RawTurnContextPayload?
    }

    private struct RawEventTypeOnly: Decodable {
        let type: String?
    }

    private struct RawEventMsgTypeLine: Decodable {
        let payload: RawEventTypeOnly?
    }

    private struct RawTokenUsage: Decodable {
        let inputTokens: Int64?
        let cachedInputTokens: Int64?
        let outputTokens: Int64?
        let reasoningOutputTokens: Int64?
        let totalTokens: Int64?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case cachedInputTokens = "cached_input_tokens"
            case outputTokens = "output_tokens"
            case reasoningOutputTokens = "reasoning_output_tokens"
            case totalTokens = "total_tokens"
        }
    }

    private struct RawTokenCountInfo: Decodable {
        let totalTokenUsage: RawTokenUsage?
        let lastTokenUsage: RawTokenUsage?

        enum CodingKeys: String, CodingKey {
            case totalTokenUsage = "total_token_usage"
            case lastTokenUsage = "last_token_usage"
        }
    }

    private struct RawTokenCountPayload: Decodable {
        let info: RawTokenCountInfo?
    }

    private struct RawTokenCountLine: Decodable {
        let payload: RawTokenCountPayload?
    }

    private struct LineBufferState {
        let maxBytes: Int
        var buffer: Data
        var isDiscardingOverlongLine: Bool = false

        init(maxBytes: Int) {
            self.maxBytes = max(64, maxBytes)
            self.buffer = Data()
            self.buffer.reserveCapacity(min(65536, self.maxBytes))
        }

        mutating func resetBufferForReuse() {
            if buffer.count > 65536 {
                buffer = Data()
                buffer.reserveCapacity(min(65536, maxBytes))
            } else {
                buffer.removeAll(keepingCapacity: true)
            }
        }
    }

    private static func parseRolloutFile(
        openedFile: OpenedRolloutFile,
        thread: ThreadIndexRow,
        zstdPath: String?,
        maxDecompressedBytesPerFile: Int64,
        maxLineBytes: Int,
        fileTimeoutSeconds: TimeInterval,
        isCancelled: () -> Bool
    ) -> ParseOutcome {
        let parser = LineParserState(defaultThreadID: thread.threadID)
        var lineState = LineBufferState(maxBytes: maxLineBytes)

        let status: StreamReadStatus
        if openedFile.isCompressed {
            guard let zstdPath else {
                Darwin.close(openedFile.fd)
                return .failed
            }
            status = streamCompressedLines(
                inputFD: openedFile.fd,
                zstdPath: zstdPath,
                maxDecompressedBytes: maxDecompressedBytesPerFile,
                timeoutSeconds: fileTimeoutSeconds,
                isCancelled: isCancelled
            ) { bytes in
                feedLineBytes(
                    bytes,
                    into: &lineState,
                    onLine: { line in parser.consumeLine(line) },
                    onOverlongLine: { parser.skippedLineCount = SaturatingMath.addInt(parser.skippedLineCount, 1) }
                )
            }
        } else {
            status = streamPlainLines(
                fd: openedFile.fd,
                fileSize: openedFile.fileSize,
                maxBytes: maxDecompressedBytesPerFile,
                timeoutSeconds: fileTimeoutSeconds,
                isCancelled: isCancelled
            ) { bytes in
                feedLineBytes(
                    bytes,
                    into: &lineState,
                    onLine: { line in parser.consumeLine(line) },
                    onOverlongLine: { parser.skippedLineCount = SaturatingMath.addInt(parser.skippedLineCount, 1) }
                )
            }
        }

        switch status {
        case .ok:
            if !lineState.isDiscardingOverlongLine && !lineState.buffer.isEmpty {
                parser.consumeLine(lineState.buffer)
            }
            return .success(
                CodexRolloutFileCacheEntry(
                    readerVersion: currentReaderVersion,
                    fingerprint: openedFile.fingerprint,
                    threadID: parser.sessionID,
                    forkedFromID: parser.forkedFromID,
                    totalTuples: parser.orderedTotalTuples,
                    events: parser.events,
                    skippedLineCount: parser.skippedLineCount
                )
            )
        case .overLimit:
            return .overLimit
        case .timedOut:
            return .timedOut
        case .failed:
            return .failed
        case .cancelled:
            return .cancelled
        }
    }

    private static func feedLineBytes(
        _ chunk: UnsafeBufferPointer<UInt8>,
        into state: inout LineBufferState,
        onLine: (Data) -> Void,
        onOverlongLine: () -> Void
    ) {
        guard let base = chunk.baseAddress, chunk.count > 0 else { return }
        var start = 0
        let count = chunk.count

        while start < count {
            let remaining = count - start
            let newlinePtr = Darwin.memchr(base.advanced(by: start), 0x0A, remaining)

            if state.isDiscardingOverlongLine {
                if let newlinePtr {
                    let newlineOffset = start + base.advanced(by: start).distance(to: newlinePtr.assumingMemoryBound(to: UInt8.self))
                    state.isDiscardingOverlongLine = false
                    start = newlineOffset + 1
                    continue
                } else {
                    return
                }
            }

            if let newlinePtr {
                let newlineOffset = start + base.advanced(by: start).distance(to: newlinePtr.assumingMemoryBound(to: UInt8.self))
                let segmentLength = newlineOffset - start
                if state.buffer.isEmpty {
                    if segmentLength > state.maxBytes {
                        onOverlongLine()
                    } else if segmentLength > 0 {
                        let slice = Data(bytes: base.advanced(by: start), count: segmentLength)
                        onLine(slice)
                    }
                } else if state.buffer.count + segmentLength > state.maxBytes {
                    state.buffer = Data()
                    state.buffer.reserveCapacity(min(65536, state.maxBytes))
                    onOverlongLine()
                } else {
                    if segmentLength > 0 {
                        state.buffer.append(base.advanced(by: start), count: segmentLength)
                    }
                    onLine(state.buffer)
                    state.resetBufferForReuse()
                }
                start = newlineOffset + 1
            } else {
                if state.buffer.count + remaining > state.maxBytes {
                    state.isDiscardingOverlongLine = true
                    state.buffer = Data()
                    state.buffer.reserveCapacity(min(65536, state.maxBytes))
                    onOverlongLine()
                } else {
                    state.buffer.append(base.advanced(by: start), count: remaining)
                }
                break
            }
        }
    }

    private static func streamPlainLines(
        fd: Int32,
        fileSize: Int64,
        maxBytes: Int64,
        timeoutSeconds: TimeInterval,
        isCancelled: () -> Bool,
        onChunk: (UnsafeBufferPointer<UInt8>) -> Void
    ) -> StreamReadStatus {
        defer { Darwin.close(fd) }

        if fileSize > maxBytes {
            return .overLimit
        }

        let deadlineNanos = computeDeadlineNanos(timeoutSeconds: timeoutSeconds)
        var buffer = [UInt8](repeating: 0, count: 65536)
        var totalRead: Int64 = 0

        while true {
            if isCancelled() {
                return .cancelled
            }
            if DispatchTime.now().uptimeNanoseconds >= deadlineNanos {
                return .timedOut
            }
            let n = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                guard let ptr = rawBuf.baseAddress else { return -1 }
                return Darwin.read(fd, ptr, rawBuf.count)
            }
            if n > 0 {
                totalRead += Int64(n)
                if totalRead > maxBytes {
                    return .overLimit
                }
                buffer.withUnsafeBufferPointer { buf in
                    onChunk(UnsafeBufferPointer(start: buf.baseAddress, count: n))
                }
            } else if n == 0 {
                return .ok
            } else {
                if errno == EINTR {
                    continue
                }
                return .failed
            }
        }
    }

    private static func spawnZstdDecompress(
        zstdPath: String,
        inputFD: Int32,
        stdoutReadFD: Int32,
        stdoutWriteFD: Int32
    ) -> pid_t? {
        guard inputFD > STDERR_FILENO,
              stdoutReadFD > STDERR_FILENO,
              stdoutWriteFD > STDERR_FILENO else {
            return nil
        }

        var fileActions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&fileActions) == 0 else {
            return nil
        }
        defer { _ = posix_spawn_file_actions_destroy(&fileActions) }
        guard posix_spawn_file_actions_adddup2(&fileActions, inputFD, STDIN_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&fileActions, stdoutWriteFD, STDOUT_FILENO) == 0,
              posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0,
              posix_spawn_file_actions_addclose(&fileActions, inputFD) == 0,
              posix_spawn_file_actions_addclose(&fileActions, stdoutReadFD) == 0,
              posix_spawn_file_actions_addclose(&fileActions, stdoutWriteFD) == 0 else {
            return nil
        }

        var attr: posix_spawnattr_t?
        guard posix_spawnattr_init(&attr) == 0 else {
            return nil
        }
        defer { _ = posix_spawnattr_destroy(&attr) }
        let spawnFlags = Int16(POSIX_SPAWN_SETPGROUP) | Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        guard posix_spawnattr_setflags(&attr, spawnFlags) == 0,
              posix_spawnattr_setpgroup(&attr, 0) == 0 else {
            return nil
        }

        let argvStrings = [zstdPath, "-dc"]
        var cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgv { free(ptr) }
        }
        guard !cArgv.dropLast().contains(where: { $0 == nil }) else {
            return nil
        }

        let env = CommandRunner.buildEnvironment(forExecutablePath: zstdPath)
        let envStrings = env.map { "\($0.key)=\($0.value)" }
        var cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cEnv { free(ptr) }
        }
        guard !cEnv.dropLast().contains(where: { $0 == nil }) else {
            return nil
        }

        var spawnedPid: pid_t = 0
        let spawnRC = posix_spawn(&spawnedPid, zstdPath, &fileActions, &attr, &cArgv, &cEnv)
        guard spawnRC == 0, spawnedPid > 0 else {
            return nil
        }
        return spawnedPid
    }

    private static func streamCompressedLines(
        inputFD: Int32,
        zstdPath: String,
        maxDecompressedBytes: Int64,
        timeoutSeconds: TimeInterval,
        isCancelled: () -> Bool,
        onChunk: (UnsafeBufferPointer<UInt8>) -> Void
    ) -> StreamReadStatus {
        var ownedInputFD = inputFD
        var stdoutFDs: [Int32] = [-1, -1]
        defer {
            if ownedInputFD >= 0 {
                Darwin.close(ownedInputFD)
            }
            if stdoutFDs[0] >= 0 {
                Darwin.close(stdoutFDs[0])
            }
            if stdoutFDs[1] >= 0 {
                Darwin.close(stdoutFDs[1])
            }
        }

        guard ensureFDAboveStderr(&ownedInputFD) else {
            return .failed
        }
        guard Darwin.pipe(&stdoutFDs) == 0 else {
            return .failed
        }
        guard ensureFDAboveStderr(&stdoutFDs[0]),
              ensureFDAboveStderr(&stdoutFDs[1]) else {
            return .failed
        }

        let currentFlags = Darwin.fcntl(stdoutFDs[0], F_GETFL, 0)
        guard currentFlags >= 0,
              Darwin.fcntl(stdoutFDs[0], F_SETFL, currentFlags | O_NONBLOCK) == 0 else {
            return .failed
        }

        let spawnedPid = spawnZstdDecompress(
            zstdPath: zstdPath,
            inputFD: ownedInputFD,
            stdoutReadFD: stdoutFDs[0],
            stdoutWriteFD: stdoutFDs[1]
        )

        Darwin.close(stdoutFDs[1])
        stdoutFDs[1] = -1
        if ownedInputFD >= 0 {
            Darwin.close(ownedInputFD)
            ownedInputFD = -1
        }

        guard let pid = spawnedPid else {
            return .failed
        }
        var readFD = stdoutFDs[0]
        stdoutFDs[0] = -1
        defer {
            if readFD >= 0 {
                Darwin.close(readFD)
            }
        }

        let deadlineNanos = computeDeadlineNanos(timeoutSeconds: timeoutSeconds)
        var buffer = [UInt8](repeating: 0, count: 65536)
        var totalDecompressed: Int64 = 0

        readLoop: while true {
            if isCancelled() {
                terminateAndReap(pid: pid, readFD: &readFD)
                return .cancelled
            }
            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadlineNanos {
                terminateAndReap(pid: pid, readFD: &readFD)
                return .timedOut
            }

            let remainingMs = Int32(max(1, min(100, Int((deadlineNanos - now) / 1_000_000))))
            var pfd = pollfd(fd: readFD, events: Int16(POLLIN), revents: 0)
            let pollRC = Darwin.poll(&pfd, 1, remainingMs)
            if pollRC < 0 {
                if errno == EINTR {
                    continue
                }
                terminateAndReap(pid: pid, readFD: &readFD)
                return .failed
            }
            if pollRC == 0 {
                continue
            }

            drainLoop: while true {
                if isCancelled() {
                    terminateAndReap(pid: pid, readFD: &readFD)
                    return .cancelled
                }
                if DispatchTime.now().uptimeNanoseconds >= deadlineNanos {
                    terminateAndReap(pid: pid, readFD: &readFD)
                    return .timedOut
                }
                let n = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                    guard let ptr = rawBuf.baseAddress else { return -1 }
                    return Darwin.read(readFD, ptr, rawBuf.count)
                }
                if n > 0 {
                    totalDecompressed += Int64(n)
                    if totalDecompressed > maxDecompressedBytes {
                        terminateAndReap(pid: pid, readFD: &readFD)
                        return .overLimit
                    }
                    buffer.withUnsafeBufferPointer { buf in
                        onChunk(UnsafeBufferPointer(start: buf.baseAddress, count: n))
                    }
                } else if n == 0 {
                    break readLoop
                } else {
                    let err = errno
                    if err == EAGAIN || err == EWOULDBLOCK {
                        break drainLoop
                    }
                    if err == EINTR {
                        continue drainLoop
                    }
                    terminateAndReap(pid: pid, readFD: &readFD)
                    return .failed
                }
            }
        }

        if readFD >= 0 {
            Darwin.close(readFD)
            readFD = -1
        }

        var status: Int32 = 0
        while true {
            if isCancelled() {
                terminateAndReap(pid: pid, readFD: &readFD)
                return .cancelled
            }
            let waited = Darwin.waitpid(pid, &status, WNOHANG)
            if waited == pid {
                let exitCode = decodeExitStatus(status)
                return exitCode == 0 ? .ok : .failed
            }
            if waited < 0 {
                if errno == EINTR {
                    continue
                }
                return .failed
            }
            if DispatchTime.now().uptimeNanoseconds >= deadlineNanos {
                terminateAndReap(pid: pid, readFD: &readFD)
                return .timedOut
            }
            usleep(2000)
        }
    }

    private static func computeDeadlineNanos(timeoutSeconds: TimeInterval) -> UInt64 {
        let now = DispatchTime.now().uptimeNanoseconds
        let durationNanos = UInt64(max(0.05, timeoutSeconds) * 1_000_000_000.0)
        return durationNanos > UInt64.max - now ? UInt64.max : now + durationNanos
    }

    private static func isProcessGroupAlive(_ pgid: pid_t) -> Bool {
        if Darwin.kill(-pgid, 0) == 0 {
            return true
        }
        return errno != ESRCH
    }

    private static func terminateAndReap(pid: pid_t, readFD: inout Int32) {
        if readFD >= 0 {
            Darwin.close(readFD)
            readFD = -1
        }
        guard pid > 0 else { return }
        _ = Darwin.kill(-pid, SIGTERM)

        var leaderReaped = false
        var groupAlive = true
        var status: Int32 = 0

        for _ in 0..<20 {
            if !leaderReaped {
                let waited = Darwin.waitpid(pid, &status, WNOHANG)
                if waited == pid || (waited < 0 && errno != EINTR) {
                    leaderReaped = true
                }
            }
            groupAlive = isProcessGroupAlive(pid)
            if leaderReaped && !groupAlive {
                return
            }
            usleep(10_000)
        }

        if !leaderReaped || groupAlive {
            _ = Darwin.kill(-pid, SIGKILL)
        }
        if !leaderReaped {
            while true {
                let waited = Darwin.waitpid(pid, &status, 0)
                if waited == pid || (waited < 0 && errno != EINTR) {
                    leaderReaped = true
                    break
                }
            }
        }
    }

    private static func decodeExitStatus(_ status: Int32) -> Int32 {
        let low7 = status & 0x7F
        if low7 == 0 {
            return (status >> 8) & 0xFF
        }
        if low7 != 0x7F {
            return 128 + low7
        }
        return status
    }

    private static func buildSummary(
        jobs: [(entry: CodexRolloutFileCacheEntry, fallbackModel: String?)],
        cutoffDate: Date?,
        scanUpperBound: Date?,
        timeZone: TimeZone,
        threadMetas: [CodexRolloutThreadMeta],
        resolvedFileCount: Int,
        missingFileCount: Int,
        missingZstdFileCount: Int,
        reusedCachedFileCount: Int,
        failedFileCount: Int,
        overLimitFileCount: Int,
        timedOutFileCount: Int,
        skippedLineCount: Int
    ) -> CodexRolloutHistorySummary {
        var entryByThreadID: [String: CodexRolloutFileCacheEntry] = [:]
        for (entry, _) in jobs where !entry.threadID.isEmpty {
            entryByThreadID[entry.threadID] = entry
        }

        var ancestorTuplesCache: [String: Set<CodexTotalUsageTuple>] = [:]
        func collectAncestorTuples(for entry: CodexRolloutFileCacheEntry) -> Set<CodexTotalUsageTuple> {
            if let existing = ancestorTuplesCache[entry.threadID] {
                return existing
            }
            var tuples = Set<CodexTotalUsageTuple>()
            var cursor = entry.forkedFromID
            var visited: Set<String> = [entry.threadID]
            while let parentID = cursor, !parentID.isEmpty, visited.insert(parentID).inserted {
                guard let parent = entryByThreadID[parentID] else {
                    break
                }
                tuples.formUnion(parent.totalTuples)
                cursor = parent.forkedFromID
            }
            ancestorTuplesCache[entry.threadID] = tuples
            return tuples
        }

        var allEvents: [CodexRolloutEvent] = []
        for (entry, fallbackModel) in jobs {
            let sanitizedFallback = fallbackModel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let ancestorTuples = collectAncestorTuples(for: entry)
            for event in entry.events {
                if let idx = event.totalTupleIndex,
                   idx >= 0,
                   idx < entry.totalTuples.count,
                   ancestorTuples.contains(entry.totalTuples[idx]) {
                    continue
                }
                guard let timestamp = event.timestamp else {
                    continue
                }

                let resolvedModel: String
                if !event.model.isEmpty {
                    resolvedModel = event.model
                } else if let sanitizedFallback, !sanitizedFallback.isEmpty {
                    resolvedModel = ModelCanonicalizer.canonicalID(sanitizedFallback)
                } else {
                    resolvedModel = ModelCanonicalizer.unclassifiedID
                }

                allEvents.append(
                    CodexRolloutEvent(
                        timestamp: timestamp,
                        model: resolvedModel,
                        nonCachedInputTokens: event.nonCachedInputTokens,
                        cachedInputTokens: event.cachedInputTokens,
                        cacheWriteTokens: event.cacheWriteTokens,
                        outputTokens: event.outputTokens,
                        reasoningOutputTokens: event.reasoningOutputTokens
                    )
                )
            }
        }
        allEvents.sort { $0.timestamp < $1.timestamp }

        let aggregated = CodexRolloutSummaryBuilder.aggregateEvents(
            allEvents,
            cutoffDate: cutoffDate,
            timeZone: timeZone
        )
        let threadStats = CodexRolloutSummaryBuilder.computeThreadStats(
            threadMetas,
            cutoffDate: cutoffDate
        )

        return CodexRolloutHistorySummary(
            cutoffDate: cutoffDate,
            scanUpperBound: scanUpperBound,
            totals: aggregated.totals,
            span: aggregated.span,
            threadCount: threadStats.threadCount,
            mainThreadCount: threadStats.mainThreadCount,
            subagentThreadCount: threadStats.subagentThreadCount,
            straddlingThreadCount: threadStats.straddlingThreadCount,
            resolvedFileCount: resolvedFileCount,
            missingFileCount: missingFileCount,
            missingZstdFileCount: missingZstdFileCount,
            reusedCachedFileCount: reusedCachedFileCount,
            failedFileCount: failedFileCount,
            overLimitFileCount: overLimitFileCount,
            timedOutFileCount: timedOutFileCount,
            skippedLineCount: skippedLineCount,
            models: aggregated.models,
            dailyByDate: aggregated.dailyByDate,
            events: allEvents,
            threads: threadMetas
        )
    }
}

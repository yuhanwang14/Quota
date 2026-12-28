import Darwin
import Foundation

public struct CodexHistoryReader: Sendable {
    private let customDatabasePath: String?
    private let homeDirectory: String
    let fixedTimeZone: TimeZone?

    var configuredDatabasePath: String? { customDatabasePath }
    var configuredHomeDirectory: String { homeDirectory }

    public init(
        databasePath: String? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        timeZone: TimeZone? = nil
    ) {
        self.customDatabasePath = databasePath
        self.homeDirectory = homeDirectory
        self.fixedTimeZone = timeZone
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

    public func resolveDatabasePath() -> String? {
        try? resolveVerifiedDatabaseTarget()?.filePath
    }

    func resolveVerifiedDatabaseTarget() throws -> LocalFileGuard.VerifiedTarget? {
        if let customDatabasePath {
            switch LocalFileGuard.resolveCustomTarget(forFilePath: customDatabasePath) {
            case .success(let target):
                return target
            case .failure(.missing):
                return nil
            case .failure(.rejected(let reason)), .failure(.failed(let reason)):
                throw SourceError.databaseOpenFailed(summary: TextSanitizer.sanitizeErrorSummary(reason))
            }
        }

        let dirFD: Int32
        let canonicalDir: String
        let codexRoot = URL(fileURLWithPath: homeDirectory).appendingPathComponent(".codex", isDirectory: true).path
        switch LocalFileGuard.openVerifiedTrustedRoot(rootPath: codexRoot, relativeComponents: []) {
        case .success(let dir):
            dirFD = dir.fd
            canonicalDir = dir.canonicalPath
        case .failure(.missing):
            return nil
        case .failure(.rejected(let reason)), .failure(.failed(let reason)):
            throw SourceError.databaseOpenFailed(summary: TextSanitizer.sanitizeErrorSummary(reason))
        }
        defer { Darwin.close(dirFD) }

        guard let entries = LocalFileGuard.listDirectoryEntries(fd: dirFD) else {
            return nil
        }

        let stateFiles = entries.compactMap { name -> (version: Int, name: String)? in
            guard LocalFileGuard.isSafeSingleFilenameComponent(name),
                  name.hasPrefix("state_"),
                  name.hasSuffix(".sqlite") else {
                return nil
            }
            let start = name.index(name.startIndex, offsetBy: "state_".count)
            let end = name.index(name.endIndex, offsetBy: -".sqlite".count)
            guard start < end, let version = Int(name[start..<end]) else {
                return nil
            }
            return (version, name)
        }
        guard let selected = stateFiles.sorted(by: { $0.version > $1.version }).first else {
            return nil
        }

        switch LocalFileGuard.verifyLeafTarget(inDirectoryFD: dirFD, canonicalDirectory: canonicalDir, fileName: selected.name) {
        case .success(let target):
            return target
        case .failure(.missing):
            return nil
        case .failure(.rejected(let reason)), .failure(.failed(let reason)):
            throw SourceError.databaseOpenFailed(summary: TextSanitizer.sanitizeErrorSummary(reason))
        }
    }

    public func modificationDate() -> Date? {
        guard let target = try? resolveVerifiedDatabaseTarget() else { return nil }
        return ReadOnlySQLite.combinedModificationDate(
            atPath: target.filePath,
            expectedContainmentDirectory: target.containmentDirectory
        )
    }

    public static func computeCutoffDate(
        ocxAll: UsageReport?,
        ocxToday: UsageReport?,
        timeZone: TimeZone? = nil
    ) -> Date? {
        computeCutoffDate(
            ocxAll: ocxAll,
            fallbackWindowStart: ocxToday?.snapshotWindowStart,
            timeZone: timeZone
        )
    }

    public static func computeCutoffDate(
        ocxAll: UsageReport?,
        fallbackWindowStart: Date?,
        timeZone: TimeZone? = nil
    ) -> Date? {
        let tz = timeZone ?? (TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current)
        let windowStart = ocxAll?.snapshotWindowStart ?? fallbackWindowStart
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let firstCoveredDay = windowStart.map { calendar.startOfDay(for: $0) }
        let dayStart = ocxAll?.days.compactMap { point -> Date? in
            guard let date = TimestampNormalizer.startOfDay(dateString: point.date, timeZone: tz) else { return nil }
            if let firstCoveredDay, date < firstCoveredDay,
               point.requests == 0, point.totalTokens == 0, point.models.isEmpty,
               (point.ocxNativeCostUsd ?? 0) == 0, (point.estimatedCostUsd ?? 0) == 0 {
                return nil
            }
            return date
        }.min()
        switch (dayStart, windowStart) {
        case (let d?, let w?):
            return min(d, w)
        case (let d?, nil):
            return d
        case (nil, let w?):
            return w
        case (nil, nil):
            return nil
        }
    }

    public static func resolveCutoffDate(
        ocxAll: UsageReport?,
        fallbackWindowStart: Date?,
        fallbackTimeZone: TimeZone
    ) -> Date? {
        guard let ocxAll else { return nil }
        let ocxTimeZone = ocxAll.generatedTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? fallbackTimeZone
        return computeCutoffDate(
            ocxAll: ocxAll,
            fallbackWindowStart: fallbackWindowStart,
            timeZone: ocxTimeZone
        )
    }

    public func readSummary(cutoffDate: Date) throws -> CodexLegacySummary {
        guard let target = try resolveVerifiedDatabaseTarget() else {
            throw SourceError.fileMissing
        }

        struct RawThreadRow {
            let createdAt: Date
            let updatedAt: Date
            let tokensUsed: Int64
            let model: String
            let agentRole: String?
            let threadSource: String?
            let source: String?
        }

        let rows: [RawThreadRow] = try ReadOnlySQLite.withConnection(
            atPath: target.filePath,
            expectedContainmentDirectory: target.containmentDirectory
        ) { db in
            let cols = try db.tableColumns("threads")
            guard cols.contains("created_at"), cols.contains("tokens_used") else {
                throw SourceError.decodeFailed(summary: "threads schema missing required columns")
            }

            let updatedExpr = cols.contains("updated_at") ? "updated_at" : "created_at"
            let modelExpr = cols.contains("model") ? "model" : "NULL"
            let roleExpr = cols.contains("agent_role") ? "agent_role" : "NULL"
            let threadSourceExpr = cols.contains("thread_source") ? "thread_source" : "NULL"
            let sourceExpr = cols.contains("source") ? "source" : "NULL"

            let sql = """
            SELECT created_at, \(updatedExpr), tokens_used, \(modelExpr), \(roleExpr), \(threadSourceExpr), \(sourceExpr)
            FROM threads
            """
            return try db.queryRows(sql) { row in
                let createdSec = row.double(at: 0) ?? 0
                let updatedSec = row.double(at: 1) ?? createdSec
                let createdDate = TimestampNormalizer.date(fromNumeric: createdSec) ?? Date(timeIntervalSince1970: createdSec)
                let updatedDate = TimestampNormalizer.date(fromNumeric: updatedSec) ?? Date(timeIntervalSince1970: updatedSec)
                let tokens = row.int64(at: 2) ?? 0
                let modelRaw = row.text(at: 3)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let model = modelRaw.isEmpty ? ModelCanonicalizer.unclassifiedID : TextSanitizer.sanitize(modelRaw)
                return RawThreadRow(
                    createdAt: createdDate,
                    updatedAt: updatedDate,
                    tokensUsed: max(0, tokens),
                    model: model,
                    agentRole: row.text(at: 4),
                    threadSource: row.text(at: 5),
                    source: row.text(at: 6)
                )
            }
        }

        var threadCount = 0
        var mainThreadCount = 0
        var subagentThreadCount = 0
        var straddlingThreadCount = 0
        var cumulativeTokensUsed: Int64 = 0

        var modelCounts: [String: (count: Int, tokens: Int64)] = [:]
        var dailyCounts: [String: (count: Int, tokens: Int64)] = [:]

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = effectiveTimeZone

        for row in rows {
            guard row.createdAt < cutoffDate else {
                continue
            }
            if row.updatedAt >= cutoffDate {
                straddlingThreadCount += 1
                continue
            }

            threadCount = SaturatingMath.addInt(threadCount, 1)
            cumulativeTokensUsed = SaturatingMath.add(cumulativeTokensUsed, row.tokensUsed)

            if Self.isSubagent(agentRole: row.agentRole, threadSource: row.threadSource, source: row.source) {
                subagentThreadCount = SaturatingMath.addInt(subagentThreadCount, 1)
            } else {
                mainThreadCount = SaturatingMath.addInt(mainThreadCount, 1)
            }

            let canonicalModel = ModelCanonicalizer.canonicalID(row.model)
            let m = modelCounts[canonicalModel] ?? (0, 0)
            modelCounts[canonicalModel] = (
                SaturatingMath.addInt(m.count, 1),
                SaturatingMath.add(m.tokens, row.tokensUsed)
            )

            let comps = calendar.dateComponents([.year, .month, .day], from: row.createdAt)
            let dayStr = String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
            let d = dailyCounts[dayStr] ?? (0, 0)
            dailyCounts[dayStr] = (
                SaturatingMath.addInt(d.count, 1),
                SaturatingMath.add(d.tokens, row.tokensUsed)
            )
        }

        let modelBreakdown = modelCounts.map { key, val in
            CodexLegacyModelRow(model: key, threadCount: val.count, cumulativeTokensUsed: val.tokens)
        }
        .sorted { $0.cumulativeTokensUsed > $1.cumulativeTokensUsed }

        let dailyPoints = dailyCounts.map { key, val in
            CodexLegacyDayPoint(date: key, threadCount: val.count, cumulativeTokensUsed: val.tokens)
        }
        .sorted { $0.date < $1.date }

        let span: DateSpan?
        if let first = dailyPoints.first?.date, let last = dailyPoints.last?.date {
            span = DateSpan(start: first, end: last)
        } else {
            span = nil
        }

        return CodexLegacySummary(
            cutoffDate: cutoffDate,
            span: span,
            threadCount: threadCount,
            mainThreadCount: mainThreadCount,
            subagentThreadCount: subagentThreadCount,
            straddlingThreadCount: straddlingThreadCount,
            cumulativeTokensUsed: cumulativeTokensUsed,
            modelBreakdown: modelBreakdown,
            dailyByCreatedDate: dailyPoints,
            timeZoneIdentifier: calendar.timeZone.identifier
        )
    }

    static func isSubagent(agentRole: String?, threadSource: String?, source: String?) -> Bool {
        let role = agentRole?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !role.isEmpty {
            return true
        }
        let ts = threadSource?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if !ts.isEmpty && ts != "user" && ts != "realtime_voice" && ts != "agent_forked_thread" {
            return true
        }
        if let source, source.contains("\"subagent\"") {
            return true
        }
        return false
    }
}

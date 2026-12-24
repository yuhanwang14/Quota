import Darwin
import Foundation

public struct AgyHistoryReader: Sendable {
    static let roots = ["antigravity-cli", "antigravity", "antigravity-ide", "antigravity-backup", "antigravity-acp"]

    private var additionalDatabases: [String] {
        guard usesDefaultHomeRoot else { return [] }
        return Self.roots.dropFirst().compactMap { name in
            guard let dir = try? LocalFileGuard.openVerifiedDirectory(
                basePath: homeDirectory, relativeComponents: [".gemini", name]
            ).get() else { return nil }
            defer { Darwin.close(dir.fd) }
            guard LocalFileGuard.regularFileModificationDate(
                inDirectoryFD: dir.fd, fileName: "conversation_summaries.db"
            ) != nil else { return nil }
            return dir.canonicalPath + "/conversation_summaries.db"
        }
    }

    private struct SummaryRow {
        let conversationID: String?
        let stepCount: Int
        let lastModifiedRaw: String?
        let parentConversationID: String?
        let workspaceURIsRaw: String?
    }

    private let databasePath: String
    private let homeDirectory: String
    private let usesDefaultHomeRoot: Bool
    private let accountDiscovery: AgyAccountDiscovery?

    public init(
        databasePath: String? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) {
        self.homeDirectory = homeDirectory
        if let databasePath {
            self.databasePath = databasePath
            self.usesDefaultHomeRoot = false
            self.accountDiscovery = nil
        } else {
            self.databasePath = URL(fileURLWithPath: homeDirectory)
                .appendingPathComponent(".gemini/antigravity-cli/conversation_summaries.db")
                .path
            self.usesDefaultHomeRoot = true
            self.accountDiscovery = AgyAccountDiscovery(homeDirectory: homeDirectory)
        }
    }

    public var isRootInstalled: Bool {
        if usesDefaultHomeRoot {
            let primaryDir = URL(fileURLWithPath: homeDirectory)
                .appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
                .path
            if SourceRootCheck.directoryExists(atPath: primaryDir) || !additionalDatabases.isEmpty {
                return true
            }
            return !(accountDiscovery?.extraAccounts().isEmpty ?? true)
        }
        return SourceRootCheck.isAgyCustomDatabaseInstalled(path: databasePath)
    }

    public func historyFileStamp() -> HistoryFileStamp {
        let legacy = additionalDatabases
        let extras = accountDiscovery?.extraAccounts() ?? []
        let paths = [databasePath] + legacy + extras.map(\.summaryDatabasePath)
        let dates = paths.map { ReadOnlySQLite.combinedModificationDate(atPath: $0) }
        let components = zip(paths, dates).map { path, stamp in
            path + ":" + String(stamp?.timeIntervalSinceReferenceDate ?? 0)
        }
        return HistoryFileStamp(
            path: legacy.isEmpty
                ? (extras.isEmpty ? nil : extras.map(\.name).joined(separator: ","))
                : components.joined(separator: ","),
            modificationDate: dates.compactMap { $0 }.max()
        )
    }

    public var resolvedDatabasePath: String {
        databasePath
    }

    public var resolvedDatabasePaths: [String] {
        [databasePath] + additionalDatabases + (accountDiscovery?.extraAccounts().map(\.summaryDatabasePath) ?? [])
    }

    public func readSummary() throws -> AntigravityArchiveSummary {
        let legacy = additionalDatabases
        let paths = [databasePath] + legacy + (accountDiscovery?.extraAccounts().map(\.summaryDatabasePath) ?? [])
        var collectedRows: [SummaryRow] = []
        var loaded = false
        var legacyError: Error?
        for path in paths {
            do {
                let rows = try Self.readRows(atPath: path)
                collectedRows.append(contentsOf: rows)
                loaded = true
            } catch SourceError.fileMissing {
                continue
            } catch {
                guard legacy.contains(path) else { throw error }
                legacyError = error
            }
        }
        if !loaded { throw legacyError ?? SourceError.fileMissing }

        var seenConversationIDs = Set<String>()
        let rows = collectedRows.filter { row in
            let conversationID = row.conversationID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return conversationID.isEmpty || seenConversationIDs.insert(conversationID).inserted
        }

        var totalConversations = 0
        var topLevelConversations = 0
        var subagentConversations = 0
        var undatedConversationCount = 0
        var totalSteps = 0
        var dailyBuckets: [String: (count: Int, steps: Int)] = [:]
        var workspaceBuckets: [String: (count: Int, steps: Int)] = [:]

        for row in rows {
            totalConversations = SaturatingMath.addInt(totalConversations, 1)
            let steps = max(0, row.stepCount)
            totalSteps = SaturatingMath.addInt(totalSteps, steps)

            let parent = row.parentConversationID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if parent.isEmpty {
                topLevelConversations = SaturatingMath.addInt(topLevelConversations, 1)
            } else {
                subagentConversations = SaturatingMath.addInt(subagentConversations, 1)
            }

            let workspaceNames = Self.extractWorkspaceNames(from: row.workspaceURIsRaw)
            if workspaceNames.isEmpty {
                let prev = workspaceBuckets[AntigravityWorkspaceRow.unspecifiedKey] ?? (0, 0)
                workspaceBuckets[AntigravityWorkspaceRow.unspecifiedKey] = (
                    SaturatingMath.addInt(prev.count, 1),
                    SaturatingMath.addInt(prev.steps, steps)
                )
            } else {
                for name in workspaceNames {
                    let prev = workspaceBuckets[name] ?? (0, 0)
                    workspaceBuckets[name] = (SaturatingMath.addInt(prev.count, 1), SaturatingMath.addInt(prev.steps, steps))
                }
            }

            let parsed = TimestampNormalizer.parseTimestamp(row.lastModifiedRaw)
            if parsed.isZeroYear || parsed.date == nil {
                undatedConversationCount = SaturatingMath.addInt(undatedConversationCount, 1)
            } else if let date = parsed.date {
                let day = TimestampNormalizer.utcDayString(from: date)
                let prev = dailyBuckets[day] ?? (0, 0)
                dailyBuckets[day] = (SaturatingMath.addInt(prev.count, 1), SaturatingMath.addInt(prev.steps, steps))
            }
        }

        let dailyPoints = dailyBuckets.map { day, value in
            AntigravityDayPoint(date: day, conversationCount: value.count, stepCount: value.steps)
        }
        .sorted { $0.date < $1.date }

        let workspaces = workspaceBuckets.map { name, value in
            AntigravityWorkspaceRow(workspaceName: name, conversationCount: value.count, stepCount: value.steps)
        }
        .sorted { lhs, rhs in
            if lhs.conversationCount != rhs.conversationCount {
                return lhs.conversationCount > rhs.conversationCount
            }
            if lhs.stepCount != rhs.stepCount {
                return lhs.stepCount > rhs.stepCount
            }
            return lhs.workspaceName < rhs.workspaceName
        }

        let span: DateSpan?
        if let first = dailyPoints.first?.date, let last = dailyPoints.last?.date {
            span = DateSpan(start: first, end: last)
        } else {
            span = nil
        }

        return AntigravityArchiveSummary(
            totalConversations: totalConversations,
            topLevelConversations: topLevelConversations,
            subagentConversations: subagentConversations,
            undatedConversationCount: undatedConversationCount,
            totalSteps: totalSteps,
            span: span,
            dailyByModifiedDate: dailyPoints,
            workspaces: workspaces
        )
    }

    private static func readRows(atPath path: String) throws -> [SummaryRow] {
        let antigravityDirectory = (path as NSString).deletingLastPathComponent
        return try ReadOnlySQLite.withConnection(atPath: path, expectedContainmentDirectory: antigravityDirectory) { db in
            let cols = try db.tableColumns("conversation_summaries")
            let conversationIDExpr = cols.contains("conversation_id") ? "conversation_id" : "NULL"
            let workspaceExpr = cols.contains("workspace_uris") ? "workspace_uris" : "NULL"
            let parentExpr = cols.contains("parent_conversation_id") ? "parent_conversation_id" : "NULL"
            let sql = """
            SELECT \(conversationIDExpr), step_count, last_modified_time, \(parentExpr), \(workspaceExpr)
            FROM conversation_summaries
            """
            return try db.queryRows(sql) { row in
                SummaryRow(
                    conversationID: row.text(at: 0),
                    stepCount: SaturatingMath.clampedInt(from: row.int64(at: 1) ?? 0),
                    lastModifiedRaw: row.text(at: 2),
                    parentConversationID: row.text(at: 3),
                    workspaceURIsRaw: row.text(at: 4)
                )
            }
        }
    }

    static func extractWorkspaceNames(from raw: String?) -> [String] {
        guard let raw else { return [] }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "[]" else { return [] }

        let uris: [String]
        if trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            uris = decoded
        } else {
            uris = [trimmed]
        }

        var seen = Set<String>()
        var result: [String] = []
        for entry in uris {
            let clean = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let path: String
            if let url = URL(string: clean), !url.path.isEmpty {
                path = url.path
            } else {
                path = clean
            }
            let normalized = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            let lastSegment = (normalized as NSString).lastPathComponent
            let display = lastSegment.isEmpty ? normalized : lastSegment
            let safe = TextSanitizer.sanitizeField(display.trimmingCharacters(in: .whitespacesAndNewlines))
            if !safe.isEmpty && seen.insert(safe).inserted {
                result.append(safe)
            }
        }
        return result
    }
}

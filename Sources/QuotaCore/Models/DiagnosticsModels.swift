import Foundation
import QuotaShared

public enum LocalFileDiagnosticKind: String, Codable, Sendable {
    case codexStateDB
    case codexRolloutLogs
    case claudeStatsCache
    case agySummaryDB
    case agyConversationDBs
    case cursorStateDB
    case cursorTrackDB
    case quotaSnapshotCache

    public func localizedLabel(locale: Locale = .current) -> String {
        switch self {
        case .codexStateDB: return CoreL10n.string("diagnostics.file.codex_state_db", locale: locale)
        case .codexRolloutLogs: return CoreL10n.string("diagnostics.file.codex_rollout_logs", locale: locale)
        case .claudeStatsCache: return CoreL10n.string("diagnostics.file.claude_stats_cache", locale: locale)
        case .agySummaryDB: return CoreL10n.string("diagnostics.file.agy_summary_db", locale: locale)
        case .agyConversationDBs: return CoreL10n.string("diagnostics.file.agy_conversation_dbs", locale: locale)
        case .cursorStateDB: return CoreL10n.string("diagnostics.file.cursor_state_db", locale: locale)
        case .cursorTrackDB: return CoreL10n.string("diagnostics.file.cursor_track_db", locale: locale)
        case .quotaSnapshotCache: return CoreL10n.string("diagnostics.file.quota_snapshot_cache", locale: locale)
        }
    }
}

public enum LocalFileNoteKind: Equatable, Codable, Sendable {
    case codexStateDBMissing
    case codexRolloutSummary(
        resolved: Int,
        reused: Int,
        missing: Int,
        missingZstd: Int,
        overLimit: Int,
        timedOut: Int,
        failed: Int,
        skippedLines: Int
    )
    case agyConversationDBCount(files: Int, extraDirectories: Int)

    public func localizedText(locale: Locale = .current) -> String? {
        switch self {
        case .codexStateDBMissing:
            return CoreL10n.string("diagnostics.file.note.codex_state_missing", locale: locale)
        case .codexRolloutSummary(
            let resolved,
            let reused,
            let missing,
            let missingZstd,
            let overLimit,
            let timedOut,
            let failed,
            let skippedLines
        ):
            var parts: [String] = []
            let resolvedRes = CoreL10n.resource("diagnostics.rollout.parsed_files", defaultValue: "Parsed \(resolved) files")
            parts.append(AppLocalization.string(resolvedRes, locale: locale))
            if reused > 0 {
                let res = CoreL10n.resource("diagnostics.rollout.reused_cache", defaultValue: "Reused \(reused) cached files")
                parts.append(AppLocalization.string(res, locale: locale))
            }
            if missing > 0 {
                parts.append(CoreL10n.format("diagnostics.rollout.missing", locale: locale, missing))
            }
            if missingZstd > 0 {
                parts.append(CoreL10n.format("diagnostics.rollout.missing_zstd", locale: locale, missingZstd))
            }
            if overLimit > 0 {
                parts.append(CoreL10n.format("diagnostics.rollout.over_limit", locale: locale, overLimit))
            }
            if timedOut > 0 {
                parts.append(CoreL10n.format("diagnostics.rollout.timed_out", locale: locale, timedOut))
            }
            if failed > 0 {
                parts.append(CoreL10n.format("diagnostics.rollout.failed", locale: locale, failed))
            }
            if skippedLines > 0 {
                let res = CoreL10n.resource("diagnostics.rollout.skipped_lines", defaultValue: "Skipped \(skippedLines) lines")
                parts.append(AppLocalization.string(res, locale: locale))
            }
            return parts.joined(separator: " / ")
        case .agyConversationDBCount(let files, let extraDirectories):
            guard files > 0 else { return nil }
            let dirSuffix: String
            if extraDirectories > 0 {
                let dirRes = CoreL10n.resource("diagnostics.file.note.agy_extra_dirs", defaultValue: " (+\(extraDirectories) other dirs)")
                dirSuffix = AppLocalization.string(dirRes, locale: locale)
            } else {
                dirSuffix = ""
            }
            let key = files == 1 ? "diagnostics.file.note.agy_db_count.one" : "diagnostics.file.note.agy_db_count.other"
            return CoreL10n.format(key, locale: locale, files, dirSuffix)
        }
    }
}

public enum SourceDiagnosticKind: String, Codable, Sendable {
    case ocxQuota
    case agyQuota
    case ocxToday
    case ocxSevenDays
    case ocxThirtyDays
    case ocxAll
    case codexLegacy
    case codexRollout
    case claudeHistory
    case agyHistory
    case agyTokenScan
    case cursorHistory

    public func localizedLabel(locale: Locale = .current) -> String {
        switch self {
        case .ocxQuota: return CoreL10n.string("diagnostics.source.ocx_quota", locale: locale)
        case .agyQuota: return CoreL10n.string("diagnostics.source.agy_quota", locale: locale)
        case .ocxToday: return CoreL10n.string("diagnostics.source.ocx_today", locale: locale)
        case .ocxSevenDays: return CoreL10n.string("diagnostics.source.ocx_7d", locale: locale)
        case .ocxThirtyDays: return CoreL10n.string("diagnostics.source.ocx_30d", locale: locale)
        case .ocxAll: return CoreL10n.string("diagnostics.source.ocx_all", locale: locale)
        case .codexLegacy: return CoreL10n.string("diagnostics.source.codex_legacy", locale: locale)
        case .codexRollout: return CoreL10n.string("diagnostics.source.codex_rollout", locale: locale)
        case .claudeHistory: return CoreL10n.string("diagnostics.source.claude_history", locale: locale)
        case .agyHistory: return CoreL10n.string("diagnostics.source.agy_history", locale: locale)
        case .agyTokenScan: return CoreL10n.string("diagnostics.source.agy_token_scan", locale: locale)
        case .cursorHistory: return CoreL10n.string("diagnostics.source.cursor_history", locale: locale)
        }
    }
}

public enum SourceDiagnosticStatusKind: Equatable, Codable, Sendable {
    case disabled
    case notInstalled
    case refreshing
    case partialRead(SourceError)
    case errorCached(SourceError)
    case error(SourceError)
    case expired(fetchedAt: Date?)
    case healthy
    case notLoaded

    public func localizedText(now: Date = Date(), locale: Locale = .current) -> String {
        switch self {
        case .disabled:
            return CoreL10n.string("diagnostics.status.disabled", locale: locale)
        case .notInstalled:
            return CoreL10n.string("diagnostics.status.not_installed", locale: locale)
        case .refreshing:
            return CoreL10n.string("diagnostics.status.refreshing", locale: locale)
        case .partialRead(let err):
            return CoreL10n.format("diagnostics.status.partial_read", locale: locale, err.shortDescription(locale: locale))
        case .errorCached(let err):
            return CoreL10n.format("diagnostics.status.error_cached", locale: locale, err.shortDescription(locale: locale))
        case .error(let err):
            return CoreL10n.format("diagnostics.status.error", locale: locale, err.shortDescription(locale: locale))
        case .expired(let fetchedAt):
            let ageText = Self.formatExpiredAge(since: fetchedAt, now: now, locale: locale)
            return CoreL10n.format("diagnostics.status.expired", locale: locale, ageText)
        case .healthy:
            return CoreL10n.string("diagnostics.status.healthy", locale: locale)
        case .notLoaded:
            return CoreL10n.string("diagnostics.status.not_loaded", locale: locale)
        }
    }

    public static func formatExpiredAge(since date: Date?, now: Date, locale: Locale = .current) -> String {
        guard let date else { return CoreL10n.string("diagnostics.status.unknown_time", locale: locale) }
        let interval = max(0, now.timeIntervalSince(date))
        guard interval.isFinite else { return CoreL10n.string("diagnostics.status.unknown_time", locale: locale) }
        if interval < 3_600 {
            let minutes = max(1, Int(interval) / 60)
            let res = CoreL10n.resource("metric.relative.minutes_ago_full", defaultValue: "\(minutes)m ago")
            return AppLocalization.string(res, locale: locale)
        }
        return MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale)
    }
}

public struct LocalFileDiagnosticItem: Identifiable, Equatable, Codable, Sendable {
    public var id: String { labelKind?.rawValue ?? label }
    public let label: String
    public let labelKind: LocalFileDiagnosticKind?
    public let displayPath: String
    public let exists: Bool
    public let byteSize: Int64?
    public let modifiedAt: Date?
    public let note: String?
    public let noteKind: LocalFileNoteKind?
    public let availability: DataSourceAvailability

    public init(
        label: String,
        labelKind: LocalFileDiagnosticKind? = nil,
        displayPath: String,
        exists: Bool,
        byteSize: Int64?,
        modifiedAt: Date?,
        note: String? = nil,
        noteKind: LocalFileNoteKind? = nil,
        availability: DataSourceAvailability = .installed
    ) {
        self.label = label
        self.labelKind = labelKind
        self.displayPath = displayPath
        self.exists = exists
        self.byteSize = byteSize
        self.modifiedAt = modifiedAt
        self.note = note
        self.noteKind = noteKind
        self.availability = availability
    }

    public func localizedLabel(locale: Locale = .current) -> String {
        labelKind?.localizedLabel(locale: locale) ?? label
    }

    public func localizedNote(locale: Locale = .current) -> String? {
        noteKind?.localizedText(locale: locale) ?? note
    }

    public var isMissingError: Bool {
        !exists && availability == .installed
    }

    public var missingStatusText: String {
        missingStatusText(locale: .current)
    }

    public func missingStatusText(locale: Locale = .current) -> String {
        switch availability {
        case .installed: return CoreL10n.string("diagnostics.availability.missing", locale: locale)
        case .notInstalled: return CoreL10n.string("diagnostics.availability.not_installed", locale: locale)
        case .disabled: return CoreL10n.string("diagnostics.availability.disabled", locale: locale)
        }
    }
}

public struct SourceDiagnosticEntry: Identifiable, Equatable, Sendable {
    public var id: String { labelKind?.rawValue ?? label }
    public let label: String
    public let labelKind: SourceDiagnosticKind?
    public let statusText: String
    public let statusKind: SourceDiagnosticStatusKind?
    public let isError: Bool
    public let isStale: Bool
    public let fetchedAt: Date?
    public let lastDurationMs: Int?
    public let consecutiveFailures: Int

    public init(
        label: String,
        labelKind: SourceDiagnosticKind? = nil,
        statusText: String,
        statusKind: SourceDiagnosticStatusKind? = nil,
        isError: Bool,
        isStale: Bool = false,
        fetchedAt: Date?,
        lastDurationMs: Int?,
        consecutiveFailures: Int
    ) {
        self.label = label
        self.labelKind = labelKind
        self.statusText = statusText
        self.statusKind = statusKind
        self.isError = isError
        self.isStale = isStale
        self.fetchedAt = fetchedAt
        self.lastDurationMs = lastDurationMs
        self.consecutiveFailures = consecutiveFailures
    }

    public func localizedLabel(locale: Locale = .current) -> String {
        labelKind?.localizedLabel(locale: locale) ?? label
    }

    public func localizedStatusText(now: Date = Date(), locale: Locale = .current) -> String {
        statusKind?.localizedText(now: now, locale: locale) ?? statusText
    }
}

public struct DiagnosticsSnapshot: Equatable, Sendable {
    public let ocxTool: ToolDiscoveryInfo
    public let agyTool: ToolDiscoveryInfo
    public let zstdTool: ToolDiscoveryInfo
    public let localFiles: [LocalFileDiagnosticItem]
    public let sources: [SourceDiagnosticEntry]
    public let generatedAt: Date

    public init(
        ocxTool: ToolDiscoveryInfo,
        agyTool: ToolDiscoveryInfo,
        zstdTool: ToolDiscoveryInfo = ToolDiscoveryInfo(tool: .zstd, resolvedPath: nil, method: .notFound),
        localFiles: [LocalFileDiagnosticItem],
        sources: [SourceDiagnosticEntry],
        generatedAt: Date
    ) {
        self.ocxTool = ocxTool
        self.agyTool = agyTool
        self.zstdTool = zstdTool
        self.localFiles = localFiles
        self.sources = sources
        self.generatedAt = generatedAt
    }
}

public enum DiagnosticsFormatter {
    public static func sanitizePath(
        _ rawPath: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return TextSanitizer.sanitizeSecretsOnly(trimmed) }
        let pathOnly = redactStandalonePath(trimmed, homeDirectory: homeDirectory)
        return TextSanitizer.sanitizeSecretsOnly(forceRemoveUsersPrefix(pathOnly))
    }

    public static func sanitizeDiagnosticText(
        _ text: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        guard !text.isEmpty else { return text }
        var result = replaceHomeDirectoryOccurrences(in: text, homeDirectory: homeDirectory)
        result = replaceRemainingUsersPaths(in: result)
        result = redactOtherAbsolutePaths(in: result)
        result = TextSanitizer.sanitizeSecretsOnly(result)
        result = forceRemoveUsersPrefix(result)
        return result
    }

    public static func finalizeForClipboard(
        _ text: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        sanitizeDiagnosticText(text, homeDirectory: homeDirectory)
    }

    public static func formatByteSize(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }

    public static func buildSanitizedSummary(
        snapshot: CoordinatorSnapshot,
        diagnostics: DiagnosticsSnapshot,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        locale: Locale = .current
    ) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var lines: [String] = []
        lines.append(CoreL10n.format("diagnostics.summary.title", locale: locale, iso.string(from: diagnostics.generatedAt)))
        lines.append("")
        lines.append(CoreL10n.string("diagnostics.summary.section.tools", locale: locale))
        lines.append(formatToolLine(name: "ocx", info: diagnostics.ocxTool, homeDirectory: homeDirectory, locale: locale))
        lines.append(formatToolLine(name: "agy", info: diagnostics.agyTool, homeDirectory: homeDirectory, locale: locale))
        lines.append(formatToolLine(name: "zstd", info: diagnostics.zstdTool, homeDirectory: homeDirectory, locale: locale))

        lines.append("")
        lines.append(CoreL10n.string("diagnostics.summary.section.sources", locale: locale))
        for entry in diagnostics.sources {
            let durText = entry.lastDurationMs.map { "\($0) ms" } ?? "—"
            let timeText = entry.fetchedAt.map { iso.string(from: $0) }
                ?? CoreL10n.string("diagnostics.summary.not_fetched", locale: locale)
            let failText: String
            if entry.consecutiveFailures > 0 {
                let failRes = CoreL10n.resource(
                    "diagnostics.summary.consecutive_failures",
                    defaultValue: " · \(entry.consecutiveFailures) consecutive failures"
                )
                failText = AppLocalization.string(failRes, locale: locale)
            } else {
                failText = ""
            }
            let safeLabel = sanitizeDiagnosticText(entry.localizedLabel(locale: locale), homeDirectory: homeDirectory)
            let safeStatus = sanitizeDiagnosticText(
                entry.localizedStatusText(now: diagnostics.generatedAt, locale: locale),
                homeDirectory: homeDirectory
            )
            lines.append(
                CoreL10n.format(
                    "diagnostics.summary.source_line",
                    locale: locale,
                    safeLabel,
                    safeStatus,
                    durText,
                    timeText,
                    failText
                )
            )
        }

        lines.append("")
        lines.append(CoreL10n.string("diagnostics.summary.section.coverage", locale: locale))
        if let today = snapshot.ocxUsageToday.value {
            let t = today.truncation
            let truncatedText = today.mayBeTruncated
                ? CoreL10n.string("common.yes", locale: locale)
                : CoreL10n.string("common.no", locale: locale)
            lines.append(
                CoreL10n.format(
                    "diagnostics.summary.coverage_today",
                    locale: locale,
                    MetricFormatters.formatPercent(today.summary.coverageRatio),
                    today.summary.measuredRequests,
                    today.summary.requests,
                    today.summary.unreportedRequests,
                    truncatedText
                )
            )
            if t.isAnyTruncated {
                lines.append("  historyTruncated=\(t.historyTruncated), entriesTruncated=\(t.entriesTruncated), entriesDropped=\(t.entriesDropped), usageIncomplete=\(t.usageIncomplete)")
                if let reason = t.usageIncompleteReason, !reason.isEmpty {
                    lines.append("  reason=\(sanitizeDiagnosticText(reason, homeDirectory: homeDirectory))")
                }
            }
        } else {
            lines.append(CoreL10n.string("diagnostics.summary.today_no_data", locale: locale))
        }
        if let all = snapshot.ocxUsageAll.value {
            let t = all.truncation
            let coverageText = MetricFormatters.formatPercent(all.summary.coverageRatio)
            let covRes = CoreL10n.resource(
                "diagnostics.summary.coverage_all",
                defaultValue: "- All Time: coverage \(coverageText) (measured \(all.summary.measuredRequests)/\(all.summary.requests)) · \(all.days.count) days"
            )
            lines.append(AppLocalization.string(covRes, locale: locale))
            lines.append("  historyTruncated=\(t.historyTruncated), entriesTruncated=\(t.entriesTruncated), entriesDropped=\(t.entriesDropped), usageIncomplete=\(t.usageIncomplete), daysLimitHit=\(all.days.count >= 366)")
            if let reason = t.usageIncompleteReason, !reason.isEmpty {
                lines.append("  reason=\(sanitizeDiagnosticText(reason, homeDirectory: homeDirectory))")
            }
        } else {
            lines.append(CoreL10n.string("diagnostics.summary.all_no_data", locale: locale))
        }

        lines.append("")
        lines.append(CoreL10n.string("diagnostics.summary.section.files", locale: locale))
        for file in diagnostics.localFiles {
            let safePath = sanitizePath(file.displayPath, homeDirectory: homeDirectory)
            let stateText = file.exists
                ? CoreL10n.string("diagnostics.file.exists", locale: locale)
                : file.missingStatusText(locale: locale)
            let sizeText = formatByteSize(file.byteSize)
            let mtimeText = file.modifiedAt.map { iso.string(from: $0) } ?? "—"
            let noteText = file.localizedNote(locale: locale).map { " · \(sanitizeDiagnosticText($0, homeDirectory: homeDirectory))" } ?? ""
            let safeLabel = sanitizeDiagnosticText(file.localizedLabel(locale: locale), homeDirectory: homeDirectory)
            lines.append(
                CoreL10n.format(
                    "diagnostics.summary.file_line",
                    locale: locale,
                    safeLabel,
                    safePath,
                    stateText,
                    sizeText,
                    mtimeText,
                    noteText
                )
            )
        }

        return finalizeForClipboard(lines.joined(separator: "\n"), homeDirectory: homeDirectory)
    }

    private static func formatToolLine(
        name: String,
        info: ToolDiscoveryInfo,
        homeDirectory: String,
        locale: Locale
    ) -> String {
        let pathText = info.resolvedPath.map { sanitizePath($0, homeDirectory: homeDirectory) }
            ?? CoreL10n.string("diagnostics.tool.not_detected", locale: locale)
        return CoreL10n.format(
            "diagnostics.summary.tool_line",
            locale: locale,
            name,
            pathText,
            info.method.displayTitle(locale: locale)
        )
    }

    private static func redactStandalonePath(_ rawPath: String, homeDirectory: String) -> String {
        if rawPath == "~" || rawPath.hasPrefix("~/") {
            return rawPath
        }
        let normalizedHome = (homeDirectory as NSString).standardizingPath
        let path = (rawPath as NSString).standardizingPath
        if !normalizedHome.isEmpty && normalizedHome != "/" {
            if path == normalizedHome {
                return "~"
            }
            if path.hasPrefix(normalizedHome + "/") {
                return "~" + String(path.dropFirst(normalizedHome.count))
            }
        }
        if path == "/Users" || path == "/Users/" {
            return "~"
        }
        if path.hasPrefix("/Users/") {
            let comps = path.split(separator: "/", omittingEmptySubsequences: false)
            if comps.count >= 3 {
                let tail = comps.dropFirst(3).joined(separator: "/")
                return tail.isEmpty ? "~" : "~/" + tail
            }
        }
        if path.hasPrefix("/") {
            return collapseOtherAbsolutePath(path)
        }
        return path
    }

    private static func collapseOtherAbsolutePath(_ path: String) -> String {
        let comps = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !comps.isEmpty else { return "/" }
        if comps.count > 2 {
            return ".../" + comps.suffix(2).joined(separator: "/")
        }
        return comps.joined(separator: "/")
    }

    private static func replaceHomeDirectoryOccurrences(in text: String, homeDirectory: String) -> String {
        let normalizedHome = (homeDirectory as NSString).standardizingPath
        guard !normalizedHome.isEmpty, normalizedHome != "/", text.contains(normalizedHome) else {
            return text
        }
        var output = ""
        output.reserveCapacity(text.count)
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: normalizedHome, range: searchStart..<text.endIndex) {
            let beforeOK: Bool
            if range.lowerBound == text.startIndex {
                beforeOK = true
            } else {
                let prev = text[text.index(before: range.lowerBound)]
                beforeOK = !isIdentifierOrPathChar(prev)
            }

            let afterOK: Bool
            if range.upperBound == text.endIndex {
                afterOK = true
            } else {
                let next = text[range.upperBound]
                afterOK = next == "/" || !isIdentifierOrPathChar(next)
            }

            if beforeOK && afterOK {
                output.append(contentsOf: text[searchStart..<range.lowerBound])
                output.append("~")
                searchStart = range.upperBound
            } else {
                output.append(contentsOf: text[searchStart...range.lowerBound])
                searchStart = text.index(after: range.lowerBound)
            }
        }
        if searchStart < text.endIndex {
            output.append(contentsOf: text[searchStart..<text.endIndex])
        }
        return output
    }

    private static func replaceRemainingUsersPaths(in text: String) -> String {
        guard text.contains("/Users/") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        var searchStart = text.startIndex

        while searchStart < text.endIndex,
              let range = text.range(of: "/Users/", range: searchStart..<text.endIndex) {
            let hasValidBoundary: Bool
            if range.lowerBound == text.startIndex {
                hasValidBoundary = true
            } else {
                let prefix = text[searchStart..<range.lowerBound]
                let prev = text[text.index(before: range.lowerBound)]
                hasValidBoundary = prefix.hasSuffix("file://") || !isIdentifierOrPathChar(prev)
            }

            guard hasValidBoundary else {
                output.append(contentsOf: text[searchStart...range.lowerBound])
                searchStart = text.index(after: range.lowerBound)
                continue
            }

            output.append(contentsOf: text[searchStart..<range.lowerBound])
            var userEnd = range.upperBound
            while userEnd < text.endIndex {
                let ch = text[userEnd]
                if ch == "/" || isPathDelimiter(ch) {
                    break
                }
                userEnd = text.index(after: userEnd)
            }
            if userEnd == range.upperBound {
                output.append("~/")
            } else {
                output.append("~")
            }
            searchStart = userEnd
        }

        if searchStart < text.endIndex {
            output.append(contentsOf: text[searchStart..<text.endIndex])
        }
        return output
    }

    private static func redactOtherAbsolutePaths(in text: String) -> String {
        guard text.contains("/") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex

        while idx < text.endIndex {
            if text[idx] == "/" {
                let isFileScheme = text[..<idx].hasSuffix("file://")
                let validStart: Bool
                if isFileScheme {
                    validStart = true
                } else if idx == text.startIndex {
                    validStart = true
                } else {
                    let prev = text[text.index(before: idx)]
                    validStart = isPathStartDelimiter(prev)
                }

                if validStart {
                    var end = text.index(after: idx)
                    while end < text.endIndex && !isPathDelimiter(text[end]) {
                        end = text.index(after: end)
                    }
                    while end > text.index(after: idx), text[text.index(before: end)] == "." {
                        end = text.index(before: end)
                    }

                    let token = String(text[idx..<end])
                    let comps = token.split(separator: "/", omittingEmptySubsequences: true)
                    if comps.count >= 2 && !token.hasPrefix("//") {
                        output.append(collapseOtherAbsolutePath(token))
                        idx = end
                        continue
                    }
                }
            }
            output.append(text[idx])
            idx = text.index(after: idx)
        }
        return output
    }

    private static func forceRemoveUsersPrefix(_ text: String) -> String {
        guard text.contains("/Users/") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = text.range(of: "/Users/", range: cursor..<text.endIndex) {
            result.append(contentsOf: text[cursor..<range.lowerBound])
            var userEnd = range.upperBound
            while userEnd < text.endIndex {
                let ch = text[userEnd]
                if ch == "/" || isPathDelimiter(ch) {
                    break
                }
                userEnd = text.index(after: userEnd)
            }
            result.append(userEnd == range.upperBound ? "~/" : "~")
            cursor = userEnd
        }
        if cursor < text.endIndex {
            result.append(contentsOf: text[cursor..<text.endIndex])
        }
        return result
    }

    private static func isIdentifierOrPathChar(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == ".")
    }

    private static func isPathStartDelimiter(_ ch: Character) -> Bool {
        ch.isWhitespace || "=:( [{'\"`,，：；（）「」【】\n\t".contains(ch)
    }

    private static func isPathDelimiter(_ ch: Character) -> Bool {
        ch.isWhitespace || "\"'`,;:)]}），；：）】」".contains(ch)
    }
}

public enum DetailTemplateEmptyMode: Equatable, Sendable {
    case content
    case missingTokensLayout
    case placeholder(isRefreshing: Bool, error: SourceError?, emptyMessage: LocalizedStringResource, retryKey: RefreshSourceKey)
}

public struct DetailSubSourceBannerState: Equatable, Sendable {
    public let message: LocalizedStringResource
    public let retryKey: RefreshSourceKey

    public init(message: LocalizedStringResource, retryKey: RefreshSourceKey) {
        self.message = message
        self.retryKey = retryKey
    }
}

public struct CodexDetailRenderPolicy: Equatable, Sendable {
    public let isZstdMissing: Bool
    public let mode: DetailTemplateEmptyMode
    public let rolloutBanner: DetailSubSourceBannerState?
    public let legacyBanner: DetailSubSourceBannerState?
    public let missingRolloutSubtitle: LocalizedStringResource

    public static func resolve(
        rolloutState: SourceFetchState<CodexRolloutHistorySummary>,
        legacyState: SourceFetchState<CodexLegacySummary>
    ) -> CodexDetailRenderPolicy {
        let isZstdMissing: Bool = {
            if case .binaryNotFound(let tool) = rolloutState.lastError, tool == "zstd" {
                return true
            }
            return false
        }()

        let mode: DetailTemplateEmptyMode = {
            if rolloutState.value != nil {
                return .content
            }
            if rolloutState.isRefreshing || rolloutState.lastError != nil {
                return .placeholder(
                    isRefreshing: rolloutState.isRefreshing,
                    error: rolloutState.lastError,
                    emptyMessage: CoreL10n.resource("detail.codex.empty", defaultValue: "No local Codex logs detected"),
                    retryKey: .codexTokenHistory
                )
            }
            if legacyState.value != nil {
                return .missingTokensLayout
            }
            return .placeholder(
                isRefreshing: legacyState.isRefreshing,
                error: legacyState.lastError,
                emptyMessage: CoreL10n.resource("detail.codex.empty", defaultValue: "No local Codex logs detected"),
                retryKey: .codexTokenHistory
            )
        }()

        let rolloutBanner: DetailSubSourceBannerState? = {
            if let err = rolloutState.lastError, rolloutState.value != nil {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource(
                        "detail.codex.banner.rollout_refresh_failed_cached",
                        defaultValue: "Daily log refresh failed (\(err.localizedShortDescription)), showing cached data"
                    ),
                    retryKey: .codexTokenHistory
                )
            }
            if let rollout = rolloutState.value, rollout.hasPartialFailure {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource("detail.codex.banner.partial_read_failed", defaultValue: "Some logs failed to read"),
                    retryKey: .codexTokenHistory
                )
            }
            return nil
        }()

        let legacyBanner: DetailSubSourceBannerState? = {
            guard let err = legacyState.lastError else { return nil }
            if legacyState.value != nil {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource(
                        "detail.codex.banner.legacy_refresh_failed_cached",
                        defaultValue: "History total refresh failed (\(err.localizedShortDescription)), showing cached data"
                    ),
                    retryKey: .codexHistory
                )
            }
            if rolloutState.value != nil {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource(
                        "detail.codex.banner.legacy_read_failed",
                        defaultValue: "History total read failed (\(err.localizedShortDescription))"
                    ),
                    retryKey: .codexHistory
                )
            }
            return nil
        }()

        let missingRolloutSubtitle: LocalizedStringResource = {
            if isZstdMissing {
                return CoreL10n.resource("detail.codex.missing_rollout.zstd_missing", defaultValue: "zstd not found")
            }
            if rolloutState.isRefreshing {
                return CoreL10n.resource("detail.codex.missing_rollout.scanning", defaultValue: "Scanning…")
            }
            if let err = rolloutState.lastError {
                return err.localizedShortDescription
            }
            return CoreL10n.resource("detail.codex.missing_rollout.no_daily", defaultValue: "No daily breakdown")
        }()

        return CodexDetailRenderPolicy(
            isZstdMissing: isZstdMissing,
            mode: mode,
            rolloutBanner: rolloutBanner,
            legacyBanner: legacyBanner,
            missingRolloutSubtitle: missingRolloutSubtitle
        )
    }
}

public struct AntigravityDetailRenderPolicy: Equatable, Sendable {
    public let mode: DetailTemplateEmptyMode
    public let tokenBanner: DetailSubSourceBannerState?
    public let metaBanner: DetailSubSourceBannerState?
    public let showsWorkspaceLoadingCard: Bool

    public static func resolve(
        tokenState: SourceFetchState<AgyTokenHistorySummary>,
        metaState: SourceFetchState<AntigravityArchiveSummary>
    ) -> AntigravityDetailRenderPolicy {
        let mode: DetailTemplateEmptyMode = {
            if tokenState.value != nil {
                return .content
            }
            if tokenState.isRefreshing || tokenState.lastError != nil {
                return .placeholder(
                    isRefreshing: tokenState.isRefreshing,
                    error: tokenState.lastError,
                    emptyMessage: CoreL10n.resource("detail.agy.empty_tokens", defaultValue: "No Antigravity token records detected"),
                    retryKey: .agyTokenHistory
                )
            }
            if metaState.value != nil {
                return .missingTokensLayout
            }
            return .placeholder(
                isRefreshing: metaState.isRefreshing,
                error: metaState.lastError,
                emptyMessage: CoreL10n.resource("detail.agy.empty_local", defaultValue: "No local Antigravity records detected"),
                retryKey: .agyHistory
            )
        }()

        let tokenBanner: DetailSubSourceBannerState? = {
            guard let err = tokenState.lastError, tokenState.value != nil else { return nil }
            return DetailSubSourceBannerState(
                message: CoreL10n.resource(
                    "detail.agy.banner.token_scan_failed_cached",
                    defaultValue: "Token scan failed (\(err.localizedShortDescription)), showing cached data"
                ),
                retryKey: .agyTokenHistory
            )
        }()

        let metaBanner: DetailSubSourceBannerState? = {
            guard let err = metaState.lastError else { return nil }
            if metaState.value != nil {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource(
                        "detail.agy.banner.workspace_read_failed_cached",
                        defaultValue: "Workspace read failed (\(err.localizedShortDescription)), showing cached data"
                    ),
                    retryKey: .agyHistory
                )
            }
            if tokenState.value != nil {
                return DetailSubSourceBannerState(
                    message: CoreL10n.resource(
                        "detail.agy.banner.workspace_read_failed",
                        defaultValue: "Workspace read failed (\(err.localizedShortDescription))"
                    ),
                    retryKey: .agyHistory
                )
            }
            return nil
        }()

        let showsWorkspaceLoadingCard = (metaState.value == nil && metaState.isRefreshing && tokenState.value != nil)
        return AntigravityDetailRenderPolicy(
            mode: mode,
            tokenBanner: tokenBanner,
            metaBanner: metaBanner,
            showsWorkspaceLoadingCard: showsWorkspaceLoadingCard
        )
    }
}

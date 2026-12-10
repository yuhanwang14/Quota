import Foundation

public struct LocalFileDiagnosticItem: Identifiable, Equatable, Codable, Sendable {
    public var id: String { label }
    public let label: String
    public let displayPath: String
    public let exists: Bool
    public let byteSize: Int64?
    public let modifiedAt: Date?
    public let note: String?
    public let availability: DataSourceAvailability

    public init(
        label: String,
        displayPath: String,
        exists: Bool,
        byteSize: Int64?,
        modifiedAt: Date?,
        note: String? = nil,
        availability: DataSourceAvailability = .installed
    ) {
        self.label = label
        self.displayPath = displayPath
        self.exists = exists
        self.byteSize = byteSize
        self.modifiedAt = modifiedAt
        self.note = note
        self.availability = availability
    }

    public var isMissingError: Bool {
        !exists && availability == .installed
    }

    public var missingStatusText: String {
        switch availability {
        case .installed: return "缺失"
        case .notInstalled: return "未安装"
        case .disabled: return "已关闭"
        }
    }
}

public struct SourceDiagnosticEntry: Identifiable, Equatable, Sendable {
    public var id: String { label }
    public let label: String
    public let statusText: String
    public let isError: Bool
    public let isStale: Bool
    public let fetchedAt: Date?
    public let lastDurationMs: Int?
    public let consecutiveFailures: Int

    public init(
        label: String,
        statusText: String,
        isError: Bool,
        isStale: Bool = false,
        fetchedAt: Date?,
        lastDurationMs: Int?,
        consecutiveFailures: Int
    ) {
        self.label = label
        self.statusText = statusText
        self.isError = isError
        self.isStale = isStale
        self.fetchedAt = fetchedAt
        self.lastDurationMs = lastDurationMs
        self.consecutiveFailures = consecutiveFailures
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
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var lines: [String] = []
        lines.append("Quota 数据源诊断摘要（\(iso.string(from: diagnostics.generatedAt))）")
        lines.append("")
        lines.append("【命令行工具】")
        lines.append(formatToolLine(name: "ocx", info: diagnostics.ocxTool, homeDirectory: homeDirectory))
        lines.append(formatToolLine(name: "agy", info: diagnostics.agyTool, homeDirectory: homeDirectory))
        lines.append(formatToolLine(name: "zstd", info: diagnostics.zstdTool, homeDirectory: homeDirectory))

        lines.append("")
        lines.append("【数据源状态与耗时】")
        for entry in diagnostics.sources {
            let durText = entry.lastDurationMs.map { "\($0) ms" } ?? "—"
            let timeText = entry.fetchedAt.map { iso.string(from: $0) } ?? "未读取"
            let failText = entry.consecutiveFailures > 0 ? " · 连续失败 \(entry.consecutiveFailures) 次" : ""
            let safeLabel = sanitizeDiagnosticText(entry.label, homeDirectory: homeDirectory)
            let safeStatus = sanitizeDiagnosticText(entry.statusText, homeDirectory: homeDirectory)
            lines.append("- \(safeLabel)：\(safeStatus) · 耗时 \(durText) · 更新 \(timeText)\(failText)")
        }

        lines.append("")
        lines.append("【ocx 覆盖率与截断标志】")
        if let today = snapshot.ocxUsageToday.value {
            let t = today.truncation
            lines.append("- 今日：覆盖 \(MetricFormatters.formatPercent(today.summary.coverageRatio))（测得 \(today.summary.measuredRequests)/\(today.summary.requests)，未上报 \(today.summary.unreportedRequests)）· 截断=\(today.mayBeTruncated ? "是" : "否")")
            if t.isAnyTruncated {
                lines.append("  historyTruncated=\(t.historyTruncated), entriesTruncated=\(t.entriesTruncated), entriesDropped=\(t.entriesDropped), usageIncomplete=\(t.usageIncomplete)")
                if let reason = t.usageIncompleteReason, !reason.isEmpty {
                    lines.append("  reason=\(sanitizeDiagnosticText(reason, homeDirectory: homeDirectory))")
                }
            }
        } else {
            lines.append("- 今日：暂无数据")
        }
        if let all = snapshot.ocxUsageAll.value {
            let t = all.truncation
            lines.append("- 全部：覆盖 \(MetricFormatters.formatPercent(all.summary.coverageRatio))（测得 \(all.summary.measuredRequests)/\(all.summary.requests)）· 天数 \(all.days.count)")
            lines.append("  historyTruncated=\(t.historyTruncated), entriesTruncated=\(t.entriesTruncated), entriesDropped=\(t.entriesDropped), usageIncomplete=\(t.usageIncomplete), daysLimitHit=\(all.days.count >= 366)")
            if let reason = t.usageIncompleteReason, !reason.isEmpty {
                lines.append("  reason=\(sanitizeDiagnosticText(reason, homeDirectory: homeDirectory))")
            }
        } else {
            lines.append("- 全部：暂无数据")
        }

        lines.append("")
        lines.append("【本地文件元数据】")
        for file in diagnostics.localFiles {
            let safePath = sanitizePath(file.displayPath, homeDirectory: homeDirectory)
            let stateText = file.exists ? "存在" : file.missingStatusText
            let sizeText = formatByteSize(file.byteSize)
            let mtimeText = file.modifiedAt.map { iso.string(from: $0) } ?? "—"
            let noteText = file.note.map { " · \(sanitizeDiagnosticText($0, homeDirectory: homeDirectory))" } ?? ""
            let safeLabel = sanitizeDiagnosticText(file.label, homeDirectory: homeDirectory)
            lines.append("- \(safeLabel)：\(safePath) [\(stateText)] 大小 \(sizeText) · 修改 \(mtimeText)\(noteText)")
        }

        return finalizeForClipboard(lines.joined(separator: "\n"), homeDirectory: homeDirectory)
    }

    private static func formatToolLine(
        name: String,
        info: ToolDiscoveryInfo,
        homeDirectory: String
    ) -> String {
        let pathText = info.resolvedPath.map { sanitizePath($0, homeDirectory: homeDirectory) } ?? "未检测到"
        return "- \(name)：\(pathText)（\(info.method.rawValue)）"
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
    case placeholder(isRefreshing: Bool, error: SourceError?, emptyMessage: String, retryKey: RefreshSourceKey)
}

public struct DetailSubSourceBannerState: Equatable, Sendable {
    public let message: String
    public let retryKey: RefreshSourceKey

    public init(message: String, retryKey: RefreshSourceKey) {
        self.message = message
        self.retryKey = retryKey
    }
}

public struct CodexDetailRenderPolicy: Equatable, Sendable {
    public let isZstdMissing: Bool
    public let mode: DetailTemplateEmptyMode
    public let rolloutBanner: DetailSubSourceBannerState?
    public let legacyBanner: DetailSubSourceBannerState?
    public let missingRolloutSubtitle: String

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
                    emptyMessage: "未检测到 Codex 本地日志",
                    retryKey: .codexTokenHistory
                )
            }
            if legacyState.value != nil {
                return .missingTokensLayout
            }
            return .placeholder(
                isRefreshing: legacyState.isRefreshing,
                error: legacyState.lastError,
                emptyMessage: "未检测到 Codex 本地日志",
                retryKey: .codexTokenHistory
            )
        }()

        let rolloutBanner: DetailSubSourceBannerState? = {
            if let err = rolloutState.lastError, rolloutState.value != nil {
                return DetailSubSourceBannerState(
                    message: "逐日日志刷新失败（\(err.shortChineseDescription)），当前显示缓存",
                    retryKey: .codexTokenHistory
                )
            }
            if let rollout = rolloutState.value, rollout.hasPartialFailure {
                return DetailSubSourceBannerState(
                    message: "部分日志读取失败",
                    retryKey: .codexTokenHistory
                )
            }
            return nil
        }()

        let legacyBanner: DetailSubSourceBannerState? = {
            guard let err = legacyState.lastError else { return nil }
            if legacyState.value != nil {
                return DetailSubSourceBannerState(
                    message: "历史累计刷新失败（\(err.shortChineseDescription)），当前显示缓存",
                    retryKey: .codexHistory
                )
            }
            if rolloutState.value != nil {
                return DetailSubSourceBannerState(
                    message: "历史累计读取失败（\(err.shortChineseDescription)）",
                    retryKey: .codexHistory
                )
            }
            return nil
        }()

        let missingRolloutSubtitle: String = {
            if isZstdMissing {
                return "未找到 zstd"
            }
            if rolloutState.isRefreshing {
                return "扫描中…"
            }
            if let err = rolloutState.lastError {
                return err.shortChineseDescription
            }
            return "无逐日明细"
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
                    emptyMessage: "未检测到 Antigravity Token 记录",
                    retryKey: .agyTokenHistory
                )
            }
            if metaState.value != nil {
                return .missingTokensLayout
            }
            return .placeholder(
                isRefreshing: metaState.isRefreshing,
                error: metaState.lastError,
                emptyMessage: "未检测到 Antigravity 本地记录",
                retryKey: .agyHistory
            )
        }()

        let tokenBanner: DetailSubSourceBannerState? = {
            guard let err = tokenState.lastError, tokenState.value != nil else { return nil }
            return DetailSubSourceBannerState(
                message: "Token 扫描失败（\(err.shortChineseDescription)），当前显示缓存",
                retryKey: .agyTokenHistory
            )
        }()

        let metaBanner: DetailSubSourceBannerState? = {
            guard let err = metaState.lastError else { return nil }
            if metaState.value != nil {
                return DetailSubSourceBannerState(
                    message: "工作区读取失败（\(err.shortChineseDescription)），当前显示缓存",
                    retryKey: .agyHistory
                )
            }
            if tokenState.value != nil {
                return DetailSubSourceBannerState(
                    message: "工作区读取失败（\(err.shortChineseDescription)）",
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

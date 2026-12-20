import CryptoKit
import Foundation

public enum TextSanitizer {
    public static let redactedPlaceholder = "[已隐藏]"
    public static let pathRedactedPlaceholder = "本地路径"
    public static let defaultErrorSummaryLimit = 120

    public static func sanitize(_ text: String) -> String {
        sanitize(text, redactPaths: true, allowStandaloneWholeFieldPath: true)
    }

    public static func sanitizeField(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, matchesPathRootPrefix(trimmed) {
            return pathRedactedPlaceholder
        }
        return sanitize(text, redactPaths: true, allowStandaloneWholeFieldPath: true)
    }

    static func sanitizeSecretsOnly(_ text: String) -> String {
        sanitize(text, redactPaths: false, allowStandaloneWholeFieldPath: false)
    }

    private static func sanitize(
        _ text: String,
        redactPaths: Bool,
        allowStandaloneWholeFieldPath: Bool
    ) -> String {
        guard !text.isEmpty else { return text }
        var result = text
        if redactPaths {
            if allowStandaloneWholeFieldPath {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, isLikelyStandaloneLocalPath(trimmed) {
                    return pathRedactedPlaceholder
                }
            }
            result = redactQuotedPaths(in: result)
            result = redactFileURLs(in: result)
            result = redactWindowsAndUNCPaths(in: result)
            result = redactHomePaths(in: result)
            result = redactAbsolutePaths(in: result)
        }
        result = redactEmails(in: result)
        result = redactSkTokens(in: result)
        result = redactFourStarTokens(in: result)
        result = redactLongAlphanumericRuns(in: result, minLength: 24)
        return result
    }

    public static func sanitizeErrorSummary(_ text: String, maxLength: Int = defaultErrorSummaryLimit) -> String {
        let sanitized = sanitize(text, redactPaths: true, allowStandaloneWholeFieldPath: false)
        let collapsed = sanitized
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard maxLength > 0 else { return "" }
        if collapsed.count <= maxLength {
            return collapsed
        }
        return String(collapsed.prefix(maxLength))
    }

    public static func maskedEmailLocalPart(_ email: String) -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let atIndex = trimmed.lastIndex(of: "@") else { return nil }
        let localPart = String(trimmed[..<atIndex])
        let domain = trimmed[trimmed.index(after: atIndex)...]
        guard !localPart.isEmpty, !domain.isEmpty, localPart.unicodeScalars.allSatisfy(isEmailLocalScalar) else {
            return nil
        }
        return maskEmailLocal(localPart)
    }

    static func providerAccountTag(provider: ProviderID, id: String) -> String {
        sha256HexPrefix("\(provider.rawValue):\(id)", length: 6)
    }

    static func safeAccountIDComponent(_ rawID: String) -> String {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "unknown" }
        if isHexOrUUIDIdentifier(trimmed) {
            return trimmed
        }
        if sanitize(trimmed) == trimmed && !trimmed.contains(where: { $0.isNewline }) {
            return trimmed
        }
        return "id-\(sha256HexPrefix(trimmed, length: 12))"
    }

    private static func isLikelyStandaloneLocalPath(_ trimmed: String) -> Bool {
        guard matchesPathRootPrefix(trimmed) else { return false }
        if trimmed.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\t" || $0 == "\"" || $0 == "'" }) {
            return false
        }
        if trimmed.contains(": ") || trimmed.contains("; ") || trimmed.contains(", ") {
            return false
        }
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex {
            if trimmed[idx].isWhitespace {
                var afterWS = trimmed.index(after: idx)
                while afterWS < trimmed.endIndex && trimmed[afterWS].isWhitespace {
                    afterWS = trimmed.index(after: afterWS)
                }
                if afterWS < trimmed.endIndex, matchesPathRootPrefix(trimmed[afterWS...]) {
                    return false
                }
                idx = afterWS
                continue
            }
            idx = trimmed.index(after: idx)
        }
        return true
    }

    private static func matchesPathRootPrefix<S: StringProtocol>(_ slice: S) -> Bool {
        guard let first = slice.first else { return false }
        let start = slice.startIndex
        if slice.lowercased().hasPrefix("file://") {
            let afterScheme = slice.index(start, offsetBy: 7)
            return afterScheme < slice.endIndex && !slice[afterScheme].isWhitespace
        }
        if let _ = matchWindowsDrivePrefix(in: slice, at: start) {
            return true
        }
        if let _ = matchUNCRootPrefix(in: slice, at: start) {
            return true
        }
        if first == "~" {
            let afterTilde = slice.index(after: start)
            if afterTilde < slice.endIndex {
                if slice[afterTilde] == "/" || slice[afterTilde] == "\\" {
                    return true
                }
                if isHomeUsernameChar(slice[afterTilde]) {
                    var userEnd = slice.index(after: afterTilde)
                    while userEnd < slice.endIndex && isHomeUsernameChar(slice[userEnd]) {
                        userEnd = slice.index(after: userEnd)
                    }
                    if userEnd < slice.endIndex && (slice[userEnd] == "/" || slice[userEnd] == "\\") {
                        return true
                    }
                }
            }
        }
        if first == "/" {
            var scanStart = slice.index(after: start)
            while scanStart < slice.endIndex && slice[scanStart] == "/" {
                scanStart = slice.index(after: scanStart)
            }
            if scanStart < slice.endIndex && !isPathDelimiter(slice[scanStart]) {
                return true
            }
        }
        return false
    }

    private static func matchWindowsDrivePrefix<S: StringProtocol>(
        in text: S,
        at idx: S.Index
    ) -> S.Index? {
        guard idx < text.endIndex, isASCIIAlphaChar(text[idx]) else { return nil }
        let colonIdx = text.index(after: idx)
        guard colonIdx < text.endIndex, text[colonIdx] == ":" else { return nil }
        let sepIdx = text.index(after: colonIdx)
        guard sepIdx < text.endIndex, text[sepIdx] == "\\" || text[sepIdx] == "/" else { return nil }
        return text.index(after: sepIdx)
    }

    private static func matchUNCRootPrefix<S: StringProtocol>(
        in text: S,
        at idx: S.Index
    ) -> S.Index? {
        guard idx < text.endIndex, text[idx] == "\\" else { return nil }
        let secondIdx = text.index(after: idx)
        guard secondIdx < text.endIndex, text[secondIdx] == "\\" else { return nil }
        var cursor = text.index(after: secondIdx)
        guard cursor < text.endIndex, !isPathDelimiter(text[cursor]), text[cursor] != "\\", text[cursor] != "/" else {
            return nil
        }
        while cursor < text.endIndex && !isPathDelimiter(text[cursor]) && text[cursor] != "\\" && text[cursor] != "/" {
            cursor = text.index(after: cursor)
        }
        guard cursor < text.endIndex, text[cursor] == "\\" else { return nil }
        let afterShareSep = text.index(after: cursor)
        guard afterShareSep < text.endIndex, !isPathDelimiter(text[afterShareSep]), text[afterShareSep] != "\\" else {
            return nil
        }
        return afterShareSep
    }

    private static func redactQuotedPaths(in text: String) -> String {
        guard text.contains("\"") || text.contains("'") else {
            return text
        }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex

        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\"" || ch == "'" {
                let validStart: Bool
                if idx == text.startIndex {
                    validStart = true
                } else {
                    let prev = text[text.index(before: idx)]
                    validStart = isPathStartDelimiter(prev) || prev == "="
                }

                if validStart {
                    let afterOpen = text.index(after: idx)
                    var scan = afterOpen
                    var closeIdx: String.Index?
                    var lineEnd = text.endIndex
                    while scan < text.endIndex {
                        let cur = text[scan]
                        if cur == "\n" || cur == "\r" {
                            lineEnd = scan
                            break
                        }
                        if cur == "\\" {
                            let escaped = text.index(after: scan)
                            if escaped < text.endIndex && text[escaped] != "\n" && text[escaped] != "\r" {
                                scan = text.index(after: escaped)
                                continue
                            }
                            scan = text.index(after: scan)
                            continue
                        }
                        if cur == ch {
                            if ch == "'", scan > afterOpen {
                                let prevChar = text[text.index(before: scan)]
                                let nextIdx = text.index(after: scan)
                                if nextIdx < text.endIndex,
                                   isASCIIAlphaChar(prevChar),
                                   isASCIIAlphaChar(text[nextIdx]) {
                                    scan = nextIdx
                                    continue
                                }
                            }
                            let nextIdx = text.index(after: scan)
                            let prevChar: Character? = scan > afterOpen ? text[text.index(before: scan)] : nil
                            if prevChar?.isWhitespace == true,
                               hasBareRelativePathTailImmediately(in: text, from: nextIdx, limit: lineEnd) {
                                scan = nextIdx
                                continue
                            }
                            closeIdx = scan
                            break
                        }
                        scan = text.index(after: scan)
                    }
                    if let closeIdx {
                        let inner = text[afterOpen..<closeIdx]
                        if !inner.isEmpty && matchesPathRootPrefix(inner) {
                            output.append(ch)
                            output.append(pathRedactedPlaceholder)
                            output.append(ch)
                            idx = text.index(after: closeIdx)
                            continue
                        }
                    } else {
                        let lineSlice = text[afterOpen..<lineEnd]
                        if !lineSlice.isEmpty && matchesPathRootPrefix(lineSlice) {
                            let conservativeEnd = conservativeQuotedPathEnd(
                                in: text,
                                from: afterOpen,
                                limit: lineEnd
                            )
                            if conservativeEnd > afterOpen {
                                output.append(ch)
                                output.append(pathRedactedPlaceholder)
                                idx = conservativeEnd
                                continue
                            }
                        }
                    }
                }
            }
            output.append(ch)
            idx = text.index(after: idx)
        }
        return output
    }

    private static func hasBareRelativePathTailImmediately(
        in text: String,
        from start: String.Index,
        limit: String.Index
    ) -> Bool {
        var cursor = start
        while cursor < limit && text[cursor].isWhitespace {
            cursor = text.index(after: cursor)
        }
        guard cursor < limit else { return false }
        let first = text[cursor]
        if "\"'`,;:)]}）”；：）】」<>|=".contains(first) {
            return false
        }
        var end = cursor
        while end < limit && !text[end].isWhitespace {
            end = text.index(after: end)
        }
        let token = text[cursor..<end]
        return containsPathSeparator(token)
    }

    private static func conservativeQuotedPathEnd(
        in text: String,
        from start: String.Index,
        limit: String.Index
    ) -> String.Index {
        let firstToken = scanUnclosedPathToken(in: text, from: start, limit: limit)
        var lastPathEnd = firstToken.trimmedEnd
        if firstToken.endedWithClausePunctuation || firstToken.rawEnd >= limit {
            return lastPathEnd
        }

        var cursor = firstToken.rawEnd
        while cursor < limit {
            let cur = text[cursor]
            if isClauseBreakPunctuation(cur) {
                break
            }
            if !cur.isWhitespace {
                cursor = text.index(after: cursor)
                continue
            }
            var tokStart = cursor
            while tokStart < limit && text[tokStart].isWhitespace {
                tokStart = text.index(after: tokStart)
            }
            guard tokStart < limit else { break }

            let nextToken = scanUnclosedPathToken(in: text, from: tokStart, limit: limit)
            let tokenSlice = text[tokStart..<nextToken.trimmedEnd]
            if containsPathSeparator(tokenSlice) {
                lastPathEnd = nextToken.trimmedEnd
                if nextToken.endedWithClausePunctuation {
                    break
                }
                cursor = nextToken.rawEnd
                continue
            }

            let word = String(tokenSlice)
            if isErrorDescriptionWord(word) {
                break
            }

            lastPathEnd = nextToken.trimmedEnd
            if nextToken.endedWithClausePunctuation {
                break
            }
            cursor = nextToken.rawEnd
        }

        return lastPathEnd
    }

    private struct ScannedUnclosedToken {
        let rawEnd: String.Index
        let trimmedEnd: String.Index
        let endedWithClausePunctuation: Bool
    }

    private static func scanUnclosedPathToken(
        in text: String,
        from start: String.Index,
        limit: String.Index
    ) -> ScannedUnclosedToken {
        var cursor = start
        var parenDepth = 0
        while cursor < limit {
            let ch = text[cursor]
            if ch == "\\" {
                let escaped = text.index(after: cursor)
                if escaped < limit {
                    cursor = text.index(after: escaped)
                    continue
                }
                cursor = limit
                break
            }
            if ch.isWhitespace {
                break
            }
            if ch == "(" {
                parenDepth += 1
                cursor = text.index(after: cursor)
                continue
            }
            if ch == ")" && parenDepth > 0 {
                parenDepth -= 1
                cursor = text.index(after: cursor)
                continue
            }
            if isClauseBreakPunctuation(ch) {
                let nextIdx = text.index(after: cursor)
                if nextIdx >= limit || text[nextIdx].isWhitespace {
                    return ScannedUnclosedToken(
                        rawEnd: nextIdx,
                        trimmedEnd: cursor,
                        endedWithClausePunctuation: true
                    )
                }
            }
            cursor = text.index(after: cursor)
        }
        return ScannedUnclosedToken(
            rawEnd: cursor,
            trimmedEnd: cursor,
            endedWithClausePunctuation: false
        )
    }

    private static func isClauseBreakPunctuation(_ ch: Character) -> Bool {
        ch == ":" || ch == ";" || ch == "," || ch == "：" || ch == "；" || ch == "，"
    }

    private static func containsPathSeparator(_ slice: Substring) -> Bool {
        let lower = slice.lowercased()
        if lower == "i/o" || lower == "r/w" {
            return false
        }
        return slice.contains("/") || slice.contains("\\")
    }

    private static func containsPathSeparatorOrEscape(_ slice: Substring) -> Bool {
        containsPathSeparator(slice) || slice.contains("\"") || slice.contains("'")
    }

    private static func isErrorDescriptionWord(_ raw: String) -> Bool {
        let stripped = raw
            .trimmingCharacters(in: CharacterSet(charactersIn: "([{\"'`)]}\"'`:;,.?!，：；。？！"))
            .lowercased()
        guard !stripped.isEmpty else { return false }
        if errorDescriptionLexicon.contains(stripped) {
            return true
        }
        return chineseErrorDescriptionTerms.contains(where: { stripped.contains($0) })
    }

    private static let errorDescriptionLexicon: Set<String> = [
        "error", "errors", "err", "fail", "fails", "failed", "failing", "failure", "failures",
        "deny", "denied", "denies", "denying", "permission", "permissions", "forbidden",
        "unauthorized", "unauthenticated", "unavailable", "unreachable", "unexpected",
        "unknown", "invalid", "illegal", "corrupt", "corrupted", "truncated", "missing",
        "absent", "expired", "stale", "timed", "timeout", "exited", "exit", "exiting",
        "refuse", "refused", "reject", "rejected", "abort", "aborted", "cancel", "canceled",
        "cancelled", "block", "blocked", "close", "closed", "reset", "broken", "drop",
        "dropped", "skip", "skipped", "crash", "crashed", "panic", "panicked", "kill",
        "killed", "terminate", "terminated", "unable", "impossible", "unreadable",
        "unwritable", "unexecutable", "unsupported", "exceeded", "overflow", "underflow",
        "exhausted", "throttled", "busy", "locked", "returned", "returns", "return",
        "reported", "reports", "threw", "throws", "caught", "occurred", "encountered",
        "exception", "fault", "mismatch", "conflict", "violation", "bad", "wrong",
        "malformed", "not", "no", "none", "nothing", "neither", "nor", "cannot", "cant",
        "can't", "couldnt", "couldn't", "wouldnt", "wouldn't", "shouldnt", "shouldn't",
        "doesnt", "doesn't", "didnt", "didn't", "isnt", "isn't", "wasnt", "wasn't",
        "werent", "weren't", "hasnt", "hasn't", "havent", "haven't", "wont", "won't",
        "is", "are", "was", "were", "has", "have", "had", "be", "been", "does", "did",
        "errno", "eperm", "enoent", "esrch", "eintr", "eio", "enxio", "ebadf", "echild",
        "eagain", "ewouldblock", "enomem", "eacces", "efault", "ebusy", "eexist", "exdev",
        "enodev", "enotdir", "eisdir", "einval", "enfile", "emfile", "efbig", "enospc",
        "erofs", "epipe", "erange", "enametoolong", "enotempty", "eloop", "etimedout",
        "econnrefused", "econnreset", "ehostunreach", "enetunreach", "operation",
        "permitted", "status", "code", "signal", "sigsegv", "sigabrt", "sigkill",
        "sigterm", "nserror", "access", "resource", "connection", "socket", "network",
        "because", "since", "due", "reason", "detail", "details", "message", "msg",
        "cause", "caused", "warning", "warn", "fatal", "critical", "while", "during", "when",
    ]

    private static let chineseErrorDescriptionTerms: [String] = [
        "失败", "错误", "报错", "异常", "超时", "拒绝", "权限", "不存在", "找不到",
        "未找到", "无法", "不能", "不可用", "不可读", "不可写", "被取消", "已退出",
        "退出码", "状态码", "说明", "原因", "警告", "无权",
    ]

    private static func redactFileURLs(in text: String) -> String {
        guard text.range(of: "file://", options: [.caseInsensitive]) != nil else {
            return text
        }
        var output = ""
        output.reserveCapacity(text.count)
        var searchStart = text.startIndex

        while searchStart < text.endIndex,
              let range = text.range(of: "file://", options: [.caseInsensitive], range: searchStart..<text.endIndex) {
            let hasValidBoundary: Bool
            if range.lowerBound == text.startIndex {
                hasValidBoundary = true
            } else {
                let prev = text[text.index(before: range.lowerBound)]
                hasValidBoundary = !isASCIIAlnumChar(prev)
            }

            guard hasValidBoundary else {
                output.append(contentsOf: text[searchStart..<range.upperBound])
                searchStart = range.upperBound
                continue
            }

            output.append(contentsOf: text[searchStart..<range.lowerBound])
            let end = advancePosixPathEnd(in: text, from: range.upperBound)
            output.append(pathRedactedPlaceholder)
            searchStart = end
        }

        if searchStart < text.endIndex {
            output.append(contentsOf: text[searchStart..<text.endIndex])
        }
        return output
    }

    private static func redactWindowsAndUNCPaths(in text: String) -> String {
        guard text.contains(":\\") || text.contains(":/") || text.contains("\\\\") else {
            return text
        }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex

        while idx < text.endIndex {
            let prevChar: Character? = idx > text.startIndex ? text[text.index(before: idx)] : nil
            let validStart = (prevChar == nil) || prevChar.map(isPathStartDelimiter) == true

            if validStart {
                if let afterUNC = matchUNCRootPrefix(in: text, at: idx) {
                    let end = advanceWindowsPathEnd(in: text, from: afterUNC)
                    output.append(pathRedactedPlaceholder)
                    idx = end
                    continue
                }
                if let afterDrive = matchWindowsDrivePrefix(in: text, at: idx) {
                    let end = advanceWindowsPathEnd(in: text, from: afterDrive)
                    output.append(pathRedactedPlaceholder)
                    idx = end
                    continue
                }
            }
            output.append(text[idx])
            idx = text.index(after: idx)
        }
        return output
    }

    private static func redactHomePaths(in text: String) -> String {
        guard text.contains("~") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex

        while idx < text.endIndex {
            if text[idx] == "~" {
                let validStart: Bool
                if idx == text.startIndex {
                    validStart = true
                } else {
                    let prev = text[text.index(before: idx)]
                    validStart = isPathStartDelimiter(prev) || prev == "/"
                }

                if validStart {
                    let afterTilde = text.index(after: idx)
                    if afterTilde < text.endIndex {
                        if text[afterTilde] == "/" {
                            let end = advancePosixPathEnd(in: text, from: text.index(after: afterTilde))
                            output.append(pathRedactedPlaceholder)
                            idx = end
                            continue
                        } else if isHomeUsernameChar(text[afterTilde]) {
                            var userEnd = text.index(after: afterTilde)
                            while userEnd < text.endIndex && isHomeUsernameChar(text[userEnd]) {
                                userEnd = text.index(after: userEnd)
                            }
                            if userEnd < text.endIndex && text[userEnd] == "/" {
                                let end = advancePosixPathEnd(in: text, from: text.index(after: userEnd))
                                output.append(pathRedactedPlaceholder)
                                idx = end
                                continue
                            }
                        }
                    }
                }
            }
            output.append(text[idx])
            idx = text.index(after: idx)
        }
        return output
    }

    private static func redactAbsolutePaths(in text: String) -> String {
        guard text.contains("/") else { return text }
        var output = ""
        output.reserveCapacity(text.count)
        var idx = text.startIndex

        while idx < text.endIndex {
            if text[idx] == "/" {
                let nextIdx = text.index(after: idx)
                let prevChar: Character? = idx > text.startIndex ? text[text.index(before: idx)] : nil

                if prevChar == ":", nextIdx < text.endIndex, text[nextIdx] == "/" {
                    output.append("//")
                    idx = text.index(after: nextIdx)
                    continue
                }

                let validStart = (prevChar == nil) || prevChar.map(isPathStartDelimiter) == true
                if validStart, nextIdx < text.endIndex {
                    var scanStart = nextIdx
                    while scanStart < text.endIndex && text[scanStart] == "/" {
                        scanStart = text.index(after: scanStart)
                    }
                    if scanStart < text.endIndex && !isPathDelimiter(text[scanStart]) {
                        let end = advancePosixPathEnd(in: text, from: scanStart)
                        output.append(pathRedactedPlaceholder)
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

    private static func advancePosixPathEnd(in text: String, from start: String.Index) -> String.Index {
        var end = start
        var parenDepth = 0
        while end < text.endIndex {
            let ch = text[end]
            if ch == "\\" {
                let escaped = text.index(after: end)
                if escaped < text.endIndex && text[escaped] != "\n" && text[escaped] != "\r" {
                    end = text.index(after: escaped)
                    continue
                }
                break
            }
            if ch == "(" {
                parenDepth += 1
                end = text.index(after: end)
                continue
            }
            if ch == ")" && parenDepth > 0 {
                parenDepth -= 1
                end = text.index(after: end)
                continue
            }
            if isPathDelimiter(ch) {
                break
            }
            end = text.index(after: end)
        }
        return end
    }

    private static func advanceWindowsPathEnd(in text: String, from start: String.Index) -> String.Index {
        var end = start
        while end < text.endIndex && !isPathDelimiter(text[end]) {
            end = text.index(after: end)
        }
        return end
    }

    private static func isASCIIAlphaChar(_ ch: Character) -> Bool {
        ch.unicodeScalars.count == 1 && ch.unicodeScalars.first.map { scalar in
            (scalar.value >= 0x41 && scalar.value <= 0x5A) || (scalar.value >= 0x61 && scalar.value <= 0x7A)
        } == true
    }

    private static func isASCIIAlnumChar(_ ch: Character) -> Bool {
        ch.unicodeScalars.count == 1 && ch.unicodeScalars.first.map(isASCIIAlnum) == true
    }

    private static func isHomeUsernameChar(_ ch: Character) -> Bool {
        isASCIIAlnumChar(ch) || ch == "_" || ch == "-" || ch == "."
    }

    private static func isPathStartDelimiter(_ ch: Character) -> Bool {
        ch.isWhitespace || "=:( [{'\"`,，：；（）「」【】<>|\n\t".contains(ch)
    }

    private static func isPathDelimiter(_ ch: Character) -> Bool {
        ch.isWhitespace || "\"'`,;:)]}）”；：）】」<>|".contains(ch)
    }

    private static func redactEmails(in text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        guard scalars.contains(UnicodeScalar("@")) else { return text }

        var output = ""
        output.reserveCapacity(text.count)
        var i = 0
        var lastCopied = 0

        while i < scalars.count {
            if scalars[i] == UnicodeScalar("@") {
                var localStart = i
                while localStart > lastCopied && isEmailLocalScalar(scalars[localStart - 1]) {
                    localStart -= 1
                }
                var domainEnd = i + 1
                while domainEnd < scalars.count && isEmailDomainScalar(scalars[domainEnd]) {
                    domainEnd += 1
                }
                while domainEnd > i + 1 && (scalars[domainEnd - 1] == UnicodeScalar(".") || scalars[domainEnd - 1] == UnicodeScalar("-")) {
                    domainEnd -= 1
                }

                let localCount = i - localStart
                let domainCount = domainEnd - (i + 1)
                if localCount > 0 && domainCount > 0,
                   let firstDomain = scalars[i + 1] as UnicodeScalar?,
                   isASCIIAlnum(firstDomain) {
                    let localSlice = String(String.UnicodeScalarView(scalars[localStart..<i]))
                    if localSlice.unicodeScalars.contains(where: isASCIIAlnum) {
                        output.append(String(String.UnicodeScalarView(scalars[lastCopied..<localStart])))
                        output.append(maskEmailLocal(localSlice))
                        lastCopied = domainEnd
                        i = domainEnd
                        continue
                    }
                }
            }
            i += 1
        }

        if lastCopied < scalars.count {
            output.append(String(String.UnicodeScalarView(scalars[lastCopied..<scalars.count])))
        }
        return output
    }

    private static func maskEmailLocal(_ local: String) -> String {
        let lower = local.lowercased()
        if lower.hasPrefix("sk-") || local.contains("****") {
            return redactedPlaceholder
        }
        if local.contains("***") {
            return local
        }
        let chars = Array(local)
        if chars.count <= 2 {
            return "\(chars[0])***"
        }
        return "\(chars[0])***\(chars[chars.count - 1])"
    }

    private static func redactSkTokens(in text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = ""
        output.reserveCapacity(text.count)
        var i = 0
        var lastCopied = 0

        while i + 2 < scalars.count {
            let isSk = (scalars[i] == UnicodeScalar("s") || scalars[i] == UnicodeScalar("S"))
                && (scalars[i + 1] == UnicodeScalar("k") || scalars[i + 1] == UnicodeScalar("K"))
                && scalars[i + 2] == UnicodeScalar("-")
            let hasBoundaryBefore = (i == 0) || !isASCIIAlnum(scalars[i - 1])

            if isSk && hasBoundaryBefore {
                var end = i + 3
                while end < scalars.count {
                    let s = scalars[end]
                    if isTokenBodyScalar(s) {
                        end += 1
                    } else if s == UnicodeScalar("."), end + 1 < scalars.count, isTokenBodyScalar(scalars[end + 1]) {
                        end += 1
                    } else {
                        break
                    }
                }
                output.append(String(String.UnicodeScalarView(scalars[lastCopied..<i])))
                output.append(redactedPlaceholder)
                lastCopied = end
                i = end
                continue
            }
            i += 1
        }

        if lastCopied < scalars.count {
            output.append(String(String.UnicodeScalarView(scalars[lastCopied..<scalars.count])))
        }
        return output
    }

    private static func redactFourStarTokens(in text: String) -> String {
        guard text.contains("****") else { return text }
        let scalars = Array(text.unicodeScalars)
        var output = ""
        output.reserveCapacity(text.count)
        var i = 0
        var lastCopied = 0

        while i + 3 < scalars.count {
            if scalars[i] == UnicodeScalar("*"),
               scalars[i + 1] == UnicodeScalar("*"),
               scalars[i + 2] == UnicodeScalar("*"),
               scalars[i + 3] == UnicodeScalar("*") {
                var start = i
                while start > lastCopied {
                    let prev = scalars[start - 1]
                    if isTokenBodyScalar(prev) {
                        start -= 1
                    } else if prev == UnicodeScalar("."), start - 2 >= lastCopied, isTokenBodyScalar(scalars[start - 2]) {
                        start -= 1
                    } else {
                        break
                    }
                }

                var end = i + 4
                while end < scalars.count {
                    let next = scalars[end]
                    if isTokenBodyScalar(next) {
                        end += 1
                    } else if next == UnicodeScalar("."), end + 1 < scalars.count, isTokenBodyScalar(scalars[end + 1]) {
                        end += 1
                    } else {
                        break
                    }
                }

                output.append(String(String.UnicodeScalarView(scalars[lastCopied..<start])))
                output.append(redactedPlaceholder)
                lastCopied = end
                i = end
                continue
            }
            i += 1
        }

        if lastCopied < scalars.count {
            output.append(String(String.UnicodeScalarView(scalars[lastCopied..<scalars.count])))
        }
        return output
    }

    private static func redactLongAlphanumericRuns(in text: String, minLength: Int) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = ""
        output.reserveCapacity(text.count)
        var i = 0
        var lastCopied = 0

        while i < scalars.count {
            if isASCIIAlnum(scalars[i]) {
                var end = i + 1
                while end < scalars.count && isASCIIAlnum(scalars[end]) {
                    end += 1
                }
                if end - i >= minLength {
                    output.append(String(String.UnicodeScalarView(scalars[lastCopied..<i])))
                    output.append(redactedPlaceholder)
                    lastCopied = end
                }
                i = end
            } else {
                i += 1
            }
        }

        if lastCopied < scalars.count {
            output.append(String(String.UnicodeScalarView(scalars[lastCopied..<scalars.count])))
        }
        return output
    }

    private static func isASCIIAlnum(_ s: UnicodeScalar) -> Bool {
        (s >= UnicodeScalar("a") && s <= UnicodeScalar("z"))
            || (s >= UnicodeScalar("A") && s <= UnicodeScalar("Z"))
            || (s >= UnicodeScalar("0") && s <= UnicodeScalar("9"))
    }

    private static func isEmailLocalScalar(_ s: UnicodeScalar) -> Bool {
        isASCIIAlnum(s) || "!#$%&'*+/=?^_`{|}~.-".unicodeScalars.contains(s)
    }

    private static func isEmailDomainScalar(_ s: UnicodeScalar) -> Bool {
        isASCIIAlnum(s) || s == UnicodeScalar(".") || s == UnicodeScalar("-")
    }

    private static func isTokenBodyScalar(_ s: UnicodeScalar) -> Bool {
        isASCIIAlnum(s)
            || s == UnicodeScalar("_")
            || s == UnicodeScalar("*")
            || s == UnicodeScalar("+")
            || s == UnicodeScalar("-")
    }

    private static func isHexOrUUIDIdentifier(_ value: String) -> Bool {
        let count = value.count
        guard count == 32 || count == 36 || count == 64 else { return false }
        return value.unicodeScalars.allSatisfy { s in
            (s >= UnicodeScalar("0") && s <= UnicodeScalar("9"))
                || (s >= UnicodeScalar("a") && s <= UnicodeScalar("f"))
                || (s >= UnicodeScalar("A") && s <= UnicodeScalar("F"))
                || (count == 36 && s == UnicodeScalar("-"))
        }
    }

    private static func sha256HexPrefix(_ input: String, length: Int) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(length))
    }
}

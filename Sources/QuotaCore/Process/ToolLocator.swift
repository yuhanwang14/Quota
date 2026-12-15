import Darwin
import Foundation
import MachO
import QuotaShared

public enum ManagedTool: String, CaseIterable, Codable, Sendable {
    case ocx
    case agy
    case zstd

    public var sentinelPrefix: String {
        switch self {
        case .ocx: return "__QUOTA_LOCATE_OCX__="
        case .agy: return "__QUOTA_LOCATE_AGY__="
        case .zstd: return "__QUOTA_LOCATE_ZSTD__="
        }
    }

    public var allowedExecutableNames: Set<String> {
        switch self {
        case .ocx: return ["ocx", "opencodex"]
        case .agy: return ["agy"]
        case .zstd: return ["zstd"]
        }
    }

    public var localizedMismatchMessage: LocalizedStringResource {
        switch self {
        case .ocx: return CoreL10n.resource("tool.mismatch.ocx", defaultValue: "Not ocx")
        case .agy: return CoreL10n.resource("tool.mismatch.agy", defaultValue: "Not agy")
        case .zstd: return CoreL10n.resource("tool.mismatch.zstd", defaultValue: "Not zstd")
        }
    }

    public var allowsShellFallback: Bool {
        switch self {
        case .ocx, .agy: return true
        case .zstd: return false
        }
    }

    public var allowsManualOverride: Bool {
        switch self {
        case .ocx, .agy: return true
        case .zstd: return false
        }
    }
}

public enum ManualToolPathValidation: Equatable, Sendable {
    case empty
    case valid(normalizedPath: String)
    case invalid(error: LocalizedStringResource)
}

public enum ToolDiscoveryMethod: String, Codable, Sendable {
    case manualOverride
    case nvmDefaultAlias
    case nvmVersions
    case staticPath
    case zshFallback
    case notFound
    case indeterminate

    public var localizedTitle: LocalizedStringResource {
        switch self {
        case .manualOverride:
            return CoreL10n.resource("tool.discovery.manual_override", defaultValue: "Manual")
        case .nvmDefaultAlias:
            return CoreL10n.resource("tool.discovery.nvm_default", defaultValue: "Static scan (nvm default)")
        case .nvmVersions:
            return CoreL10n.resource("tool.discovery.nvm_versions", defaultValue: "Static scan (nvm versions)")
        case .staticPath:
            return CoreL10n.resource("tool.discovery.static_path", defaultValue: "Static scan (standard paths)")
        case .zshFallback:
            return CoreL10n.resource("tool.discovery.zsh_fallback", defaultValue: "Interactive shell fallback (zsh -lic)")
        case .notFound:
            return CoreL10n.resource("tool.discovery.not_found", defaultValue: "Not found")
        case .indeterminate:
            return CoreL10n.resource("tool.discovery.indeterminate", defaultValue: "Indeterminate")
        }
    }

    public func displayTitle(locale: Locale = .current) -> String {
        AppLocalization.string(localizedTitle, locale: locale)
    }
}

public struct ToolDiscoveryInfo: Equatable, Codable, Sendable {
    public let tool: ManagedTool
    public let resolvedPath: String?
    public let method: ToolDiscoveryMethod
    public let checkedAt: Date

    public init(
        tool: ManagedTool,
        resolvedPath: String?,
        method: ToolDiscoveryMethod,
        checkedAt: Date = Date()
    ) {
        self.tool = tool
        self.resolvedPath = resolvedPath
        self.method = method
        self.checkedAt = checkedAt
    }
}

public actor ToolLocator {
    public typealias ShellFallbackRunner = @Sendable (ManagedTool) async -> String?

    private let homeDirectory: String
    private let extraBinDirectories: [String]
    private let zstdBinDirectories: [String]
    private let shellFallbackRunner: ShellFallbackRunner?
    private final class ProbeToken: @unchecked Sendable {
        private let lock = NSLock()
        private var activeWaiterIDs: Set<UUID>
        private var cancelled = false

        init(initialWaiterID: UUID) {
            self.activeWaiterIDs = [initialWaiterID]
        }

        func addWaiterIfActive(_ id: UUID) -> Bool {
            lock.withLock {
                guard !cancelled, !activeWaiterIDs.isEmpty else {
                    return false
                }
                _ = activeWaiterIDs.insert(id)
                return true
            }
        }

        func removeAndShouldCancelTask(_ id: UUID, cancelIfEmpty: Bool) -> Bool {
            lock.withLock {
                activeWaiterIDs.remove(id)
                if cancelIfEmpty && activeWaiterIDs.isEmpty && !cancelled {
                    cancelled = true
                    return true
                }
                return false
            }
        }

        var hasActiveWaiters: Bool {
            lock.withLock { !cancelled && !activeWaiterIDs.isEmpty }
        }
    }

    private struct InFlightShellProbe: Sendable {
        let effectiveCustom: String?
        let generation: UInt64
        let task: Task<String?, Never>
        let token: ProbeToken
    }

    private var cachedInfos: [ManagedTool: ToolDiscoveryInfo] = [:]
    private var lastManualInputs: [ManagedTool: String?] = [:]
    private var probeGenerations: [ManagedTool: UInt64] = [:]
    private var inFlightProbes: [ManagedTool: InFlightShellProbe] = [:]

    private func generation(for tool: ManagedTool) -> UInt64 {
        probeGenerations[tool, default: 0]
    }

    private func advanceGeneration(for tool: ManagedTool) {
        probeGenerations[tool, default: 0] &+= 1
    }

    public init(
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        extraBinDirectories: [String] = ["/opt/homebrew/bin", "/usr/local/bin"],
        zstdDirectories: [String]? = nil,
        shellFallbackRunner: ShellFallbackRunner? = nil
    ) {
        self.homeDirectory = (homeDirectory as NSString).standardizingPath
        self.extraBinDirectories = extraBinDirectories
        self.zstdBinDirectories = zstdDirectories ?? ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        self.shellFallbackRunner = shellFallbackRunner
    }

    public func resolve(_ tool: ManagedTool, customPath: String? = nil) async -> String? {
        await resolveWithInfo(tool, customPath: customPath).resolvedPath
    }

    public func resolveWithInfo(_ tool: ManagedTool, customPath: String? = nil) async -> ToolDiscoveryInfo {
        for attempt in 0..<16 {
            let candidateCustom: String? = (attempt == 0) ? customPath : (lastManualInputs[tool] ?? nil)
            let effectiveCustom = tool.allowsManualOverride ? candidateCustom : nil
            if attempt == 0 {
                if let prevCustom = lastManualInputs[tool], prevCustom != effectiveCustom {
                    cachedInfos[tool] = nil
                    inFlightProbes[tool] = nil
                    advanceGeneration(for: tool)
                }
                lastManualInputs[tool] = effectiveCustom
            }

            if tool.allowsManualOverride, let manual = validateExecutable(effectiveCustom, for: tool) {
                let info = ToolDiscoveryInfo(tool: tool, resolvedPath: manual, method: .manualOverride)
                cachedInfos[tool] = info
                inFlightProbes[tool] = nil
                advanceGeneration(for: tool)
                return info
            }

            if let cached = cachedInfos[tool] {
                if let path = cached.resolvedPath {
                    if let verified = validateExecutable(path, for: tool) {
                        let refreshed = ToolDiscoveryInfo(tool: tool, resolvedPath: verified, method: cached.method, checkedAt: cached.checkedAt)
                        cachedInfos[tool] = refreshed
                        return refreshed
                    }
                    cachedInfos[tool] = nil
                    inFlightProbes[tool] = nil
                    advanceGeneration(for: tool)
                } else {
                    if attempt > 0 {
                        return cached
                    }
                    cachedInfos[tool] = nil
                    inFlightProbes[tool] = nil
                    advanceGeneration(for: tool)
                }
            }

            if let staticFound = staticScanWithMethod(tool) {
                let info = ToolDiscoveryInfo(tool: tool, resolvedPath: staticFound.path, method: staticFound.method)
                cachedInfos[tool] = info
                inFlightProbes[tool] = nil
                advanceGeneration(for: tool)
                return info
            }

            guard tool.allowsShellFallback else {
                let missing = ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .notFound)
                cachedInfos[tool] = missing
                inFlightProbes[tool] = nil
                advanceGeneration(for: tool)
                return missing
            }

            if Task.isCancelled {
                return cachedInfos[tool] ?? ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .indeterminate)
            }

            let waiterID = UUID()
            let probe: InFlightShellProbe
            if let existing = inFlightProbes[tool],
               existing.effectiveCustom == effectiveCustom,
               existing.generation == generation(for: tool),
               existing.token.addWaiterIfActive(waiterID) {
                probe = existing
            } else {
                advanceGeneration(for: tool)
                let probeGeneration = generation(for: tool)
                let runner = shellFallbackRunner
                let home = homeDirectory
                let task = Task<String?, Never> {
                    if let runner {
                        return await runner(tool)
                    }
                    return await Self.runZshSentinelFallback(tool: tool, homeDirectory: home)
                }
                let token = ProbeToken(initialWaiterID: waiterID)
                let created = InFlightShellProbe(
                    effectiveCustom: effectiveCustom,
                    generation: probeGeneration,
                    task: task,
                    token: token
                )
                inFlightProbes[tool] = created
                probe = created
            }

            let fallbackOutput = await withTaskCancellationHandler {
                await probe.task.value
            } onCancel: {
                if probe.token.removeAndShouldCancelTask(waiterID, cancelIfEmpty: true) {
                    probe.task.cancel()
                }
            }
            _ = probe.token.removeAndShouldCancelTask(waiterID, cancelIfEmpty: false)
            if let active = inFlightProbes[tool],
               active.generation == probe.generation,
               !active.token.hasActiveWaiters {
                inFlightProbes[tool] = nil
            }

            guard !Task.isCancelled else {
                return cachedInfos[tool] ?? ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .indeterminate)
            }
            guard generation(for: tool) == probe.generation else {
                continue
            }

            if let parsed = fallbackOutput.flatMap({ Self.parseSentinelLineOutput($0, tool: tool) }),
               let verified = validateExecutable(parsed, for: tool) {
                let info = ToolDiscoveryInfo(tool: tool, resolvedPath: verified, method: .zshFallback)
                cachedInfos[tool] = info
                return info
            }

            let missing = ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .notFound)
            cachedInfos[tool] = missing
            return missing
        }

        return cachedInfos[tool] ?? ToolDiscoveryInfo(tool: tool, resolvedPath: nil, method: .indeterminate)
    }

    public func currentInfo(_ tool: ManagedTool) -> ToolDiscoveryInfo? {
        cachedInfos[tool]
    }

    public func resolveStaticOnly(_ tool: ManagedTool, customPath: String? = nil) -> ToolDiscoveryInfo? {
        let effectiveCustom = tool.allowsManualOverride ? customPath : nil
        if let prevCustom = lastManualInputs[tool], prevCustom != effectiveCustom {
            cachedInfos[tool] = nil
            inFlightProbes[tool] = nil
            advanceGeneration(for: tool)
        }
        lastManualInputs[tool] = effectiveCustom

        if tool.allowsManualOverride, let manual = validateExecutable(effectiveCustom, for: tool) {
            let info = ToolDiscoveryInfo(tool: tool, resolvedPath: manual, method: .manualOverride)
            cachedInfos[tool] = info
            inFlightProbes[tool] = nil
            advanceGeneration(for: tool)
            return info
        }

        if let cached = cachedInfos[tool], let path = cached.resolvedPath, let verified = validateExecutable(path, for: tool) {
            let refreshed = ToolDiscoveryInfo(tool: tool, resolvedPath: verified, method: cached.method, checkedAt: cached.checkedAt)
            cachedInfos[tool] = refreshed
            return refreshed
        }

        if let staticFound = staticScanWithMethod(tool) {
            let info = ToolDiscoveryInfo(tool: tool, resolvedPath: staticFound.path, method: staticFound.method)
            cachedInfos[tool] = info
            inFlightProbes[tool] = nil
            advanceGeneration(for: tool)
            return info
        }

        return nil
    }

    public func redetect(_ tool: ManagedTool, customPath: String? = nil) async -> ToolDiscoveryInfo {
        cachedInfos[tool] = nil
        inFlightProbes[tool] = nil
        advanceGeneration(for: tool)
        return await resolveWithInfo(tool, customPath: customPath)
    }

    public func invalidate(_ tool: ManagedTool) {
        cachedInfos[tool] = nil
        inFlightProbes[tool] = nil
        advanceGeneration(for: tool)
    }

    public func invalidateAll() {
        cachedInfos.removeAll()
        inFlightProbes.removeAll()
        for tool in ManagedTool.allCases {
            advanceGeneration(for: tool)
        }
    }

    func staticScan(_ tool: ManagedTool) -> String? {
        staticScanWithMethod(tool)?.path
    }

    private func staticScanWithMethod(_ tool: ManagedTool) -> (path: String, method: ToolDiscoveryMethod)? {
        switch tool {
        case .ocx:
            return scanOcxStatic()
        case .agy:
            return scanAgyStatic()
        case .zstd:
            return scanZstdStatic()
        }
    }

    private func scanOcxStatic() -> (path: String, method: ToolDiscoveryMethod)? {
        let nvmVersionsDir = joinPath(homeDirectory, ".nvm/versions/node")
        let nvmVersionNames = listSubdirectories(at: nvmVersionsDir)

        if let spec = resolveNvmAliasSpec(homeDirectory: homeDirectory) {
            let matching = nvmVersionNames
                .filter { Self.matchesSemverSpec(versionName: $0, spec: spec) }
                .sorted { Self.compareSemverDescending($0, $1) }
            for dirName in matching {
                let candidate = joinPath(nvmVersionsDir, dirName, "bin/ocx")
                if let valid = validateExecutable(candidate, for: .ocx) {
                    return (valid, .nvmDefaultAlias)
                }
            }
        }

        for dirName in nvmVersionNames.sorted(by: Self.compareSemverDescending) {
            let candidate = joinPath(nvmVersionsDir, dirName, "bin/ocx")
            if let valid = validateExecutable(candidate, for: .ocx) {
                return (valid, .nvmVersions)
            }
        }

        var candidates: [String] = [
            joinPath(homeDirectory, ".volta/bin/ocx"),
            joinPath(homeDirectory, ".fnm/aliases/default/bin/ocx"),
            joinPath(homeDirectory, ".local/share/pnpm/ocx"),
            joinPath(homeDirectory, "Library/pnpm/ocx")
        ]
        for dir in extraBinDirectories {
            candidates.append(joinPath(dir, "ocx"))
        }
        candidates.append(joinPath(homeDirectory, ".local/bin/ocx"))

        for path in candidates {
            if let valid = validateExecutable(path, for: .ocx) {
                return (valid, .staticPath)
            }
        }
        return nil
    }

    private func scanAgyStatic() -> (path: String, method: ToolDiscoveryMethod)? {
        var candidates: [String] = [
            joinPath(homeDirectory, ".local/bin/agy")
        ]
        for dir in extraBinDirectories {
            candidates.append(joinPath(dir, "agy"))
        }
        for path in candidates {
            if let valid = validateExecutable(path, for: .agy) {
                return (valid, .staticPath)
            }
        }
        return nil
    }

    private func scanZstdStatic() -> (path: String, method: ToolDiscoveryMethod)? {
        for dir in zstdBinDirectories {
            let candidate = joinPath(dir, "zstd")
            if let valid = validateExecutable(candidate, for: .zstd) {
                return (valid, .staticPath)
            }
        }
        return nil
    }

    func resolveNvmAliasSpec(homeDirectory: String) -> String? {
        let rawAliasRoot = joinPath(homeDirectory, ".nvm/alias")
        guard let canonicalRoot = Self.canonicalDirectoryPath(atPath: rawAliasRoot) else {
            return nil
        }

        var currentAliasName = "default"
        var visited: Set<String> = []

        for hop in 0...3 {
            if visited.contains(currentAliasName) {
                return nil
            }
            visited.insert(currentAliasName)

            guard let resolvedFile = Self.validatedAliasFilePath(aliasToken: currentAliasName, canonicalAliasRoot: canonicalRoot),
                  let rawContent = try? String(contentsOfFile: resolvedFile, encoding: .utf8)
            else {
                return nil
            }

            let token = rawContent
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""

            guard Self.isValidNvmAliasToken(token) else { return nil }
            let lower = token.lowercased()
            if lower == "node" || lower == "stable" || lower == "lts/*" {
                return nil
            }
            if Self.parseSemverComponents(token) != nil {
                return token
            }

            guard Self.validatedAliasFilePath(aliasToken: token, canonicalAliasRoot: canonicalRoot) != nil else {
                return nil
            }
            if hop == 3 {
                return nil
            }
            currentAliasName = token
        }
        return nil
    }

    static func isValidNvmAliasToken(_ token: String) -> Bool {
        guard !token.isEmpty,
              !token.hasPrefix("/"),
              !token.hasSuffix("/"),
              !token.contains(".."),
              !token.contains("//")
        else {
            return false
        }
        let allowed = token.unicodeScalars.allSatisfy { scalar in
            (scalar >= UnicodeScalar("A") && scalar <= UnicodeScalar("Z"))
                || (scalar >= UnicodeScalar("a") && scalar <= UnicodeScalar("z"))
                || (scalar >= UnicodeScalar("0") && scalar <= UnicodeScalar("9"))
                || scalar == UnicodeScalar(".")
                || scalar == UnicodeScalar("_")
                || scalar == UnicodeScalar("*")
                || scalar == UnicodeScalar("/")
                || scalar == UnicodeScalar("-")
        }
        guard allowed else { return false }
        let components = token.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    private static func canonicalDirectoryPath(atPath path: String) -> String? {
        guard let resolvedPtr = Darwin.realpath(path, nil) else { return nil }
        defer { free(resolvedPtr) }
        let resolved = String(cString: resolvedPtr)
        var st = stat()
        guard stat(resolved, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            return nil
        }
        return resolved
    }

    private static func validatedAliasFilePath(aliasToken: String, canonicalAliasRoot: String) -> String? {
        guard isValidNvmAliasToken(aliasToken) else { return nil }
        var candidateURL = URL(fileURLWithPath: canonicalAliasRoot, isDirectory: true)
        for part in aliasToken.split(separator: "/") {
            candidateURL.appendPathComponent(String(part), isDirectory: false)
        }
        guard let resolvedPtr = Darwin.realpath(candidateURL.path, nil) else { return nil }
        defer { free(resolvedPtr) }
        let resolved = String(cString: resolvedPtr)

        let rootPrefix = canonicalAliasRoot.hasSuffix("/") ? canonicalAliasRoot : canonicalAliasRoot + "/"
        guard resolved.hasPrefix(rootPrefix) else {
            return nil
        }

        var st = stat()
        guard stat(resolved, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }
        return resolved
    }

    public static func matchesSemverSpec(versionName: String, spec: String) -> Bool {
        guard let specParts = parseSemverComponents(spec),
              let dirParts = parseSemverComponents(versionName),
              dirParts.count >= specParts.count
        else {
            return false
        }
        return zip(specParts, dirParts).allSatisfy { $0 == $1 }
    }

    static func parseSemverComponents(_ raw: String) -> [Int]? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var nums: [Int] = []
        for part in parts {
            guard !part.isEmpty, let num = Int(part), num >= 0 else { return nil }
            nums.append(num)
        }
        return nums
    }

    static func compareSemverDescending(_ lhs: String, _ rhs: String) -> Bool {
        let l = parseSemverComponents(lhs) ?? []
        let r = parseSemverComponents(rhs) ?? []
        for idx in 0..<3 {
            let lv = idx < l.count ? l[idx] : 0
            let rv = idx < r.count ? r[idx] : 0
            if lv != rv { return lv > rv }
        }
        return lhs > rhs
    }

    public static func parseSentinelLineOutput(_ output: String, tool: ManagedTool) -> String? {
        let prefix = tool.sentinelPrefix
        let cleaned = stripANSISequences(output)
        let lines = cleaned.components(separatedBy: .newlines)

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let range = line.range(of: prefix) else { continue }
            let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("/") && !value.contains("\0") {
                return value
            }
        }
        return nil
    }

    private static func runZshSentinelFallback(tool: ManagedTool, homeDirectory: String) async -> String? {
        let script = "ocx_p=$(command -v ocx 2>/dev/null || true); agy_p=$(command -v agy 2>/dev/null || true); printf '\\n__QUOTA_LOCATE_OCX__=%s\\n__QUOTA_LOCATE_AGY__=%s\\n' \"$ocx_p\" \"$agy_p\""
        let env: [String: String] = [
            "HOME": homeDirectory,
            "TERM": "dumb",
            "NO_COLOR": "1",
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        do {
            let result = try await ProcessExecutor.run(
                executablePath: "/bin/zsh",
                arguments: ["-lic", script],
                environment: env,
                timeoutSeconds: 3
            )
            return String(data: result.stdout, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func stripANSISequences(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{001B}\\[[0-9;?]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
    }

    public static func validateManualPath(_ rawPath: String?, for tool: ManagedTool) -> ManualToolPathValidation {
        guard let rawPath else { return .empty }
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard !trimmed.contains("\0") else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), !expanded.hasSuffix("/") else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        let originalName = (expanded as NSString).lastPathComponent
        guard !originalName.isEmpty, originalName != ".", originalName != ".." else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        var linkStat = stat()
        guard lstat(expanded, &linkStat) == 0 else {
            return .invalid(error: tool.localizedMismatchMessage)
        }
        let linkType = linkStat.st_mode & S_IFMT
        guard linkType == S_IFREG || linkType == S_IFLNK else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        guard let resolvedPtr = Darwin.realpath(expanded, nil) else {
            return .invalid(error: tool.localizedMismatchMessage)
        }
        defer { free(resolvedPtr) }
        let resolvedPath = String(cString: resolvedPtr)

        var targetStat = stat()
        guard stat(resolvedPath, &targetStat) == 0,
              (targetStat.st_mode & S_IFMT) == S_IFREG else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        guard Darwin.access(resolvedPath, X_OK) == 0,
              FileManager.default.isExecutableFile(atPath: expanded) else {
            return .invalid(error: tool.localizedMismatchMessage)
        }

        let resolvedName = (resolvedPath as NSString).lastPathComponent
        switch tool {
        case .ocx:
            guard tool.allowedExecutableNames.contains(originalName) else {
                return .invalid(error: tool.localizedMismatchMessage)
            }
            let isSelfTarget = (linkType == S_IFREG)
                && (linkStat.st_dev == targetStat.st_dev)
                && (linkStat.st_ino == targetStat.st_ino)
            let parentDir = (resolvedPath as NSString).deletingLastPathComponent
            let isOpencodexBinTarget = (parentDir == "/opencodex/bin" || parentDir.hasSuffix("/opencodex/bin"))
                && resolvedName.hasPrefix("ocx")
            guard isSelfTarget || isOpencodexBinTarget else {
                return .invalid(error: tool.localizedMismatchMessage)
            }
        case .agy:
            guard originalName == "agy",
                  resolvedName == "agy",
                  hasMachOHeader(atPath: resolvedPath) else {
                return .invalid(error: tool.localizedMismatchMessage)
            }
        case .zstd:
            guard originalName == "zstd",
                  resolvedName == "zstd" || resolvedName.hasPrefix("zstd") else {
                return .invalid(error: tool.localizedMismatchMessage)
            }
        }

        return .valid(normalizedPath: expanded)
    }

    private static let machOMagicValues: Set<UInt32> = [
        MH_MAGIC,
        MH_CIGAM,
        MH_MAGIC_64,
        MH_CIGAM_64,
        FAT_MAGIC,
        FAT_CIGAM,
        FAT_MAGIC_64,
        FAT_CIGAM_64
    ]

    private static func hasMachOHeader(atPath path: String) -> Bool {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return false
        }

        var bytes = [UInt8](repeating: 0, count: 4)
        let bytesRead = bytes.withUnsafeMutableBytes { buf -> ssize_t in
            guard let base = buf.baseAddress else { return -1 }
            return Darwin.read(fd, base, 4)
        }
        guard bytesRead == 4 else { return false }

        let magic = (UInt32(bytes[0]) << 24)
            | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8)
            | UInt32(bytes[3])
        return machOMagicValues.contains(magic)
    }

    public static func validateExecutablePath(_ rawPath: String?, for tool: ManagedTool) -> String? {
        if case .valid(let normalizedPath) = validateManualPath(rawPath, for: tool) {
            return normalizedPath
        }
        return nil
    }

    func validateExecutable(_ rawPath: String?, for tool: ManagedTool) -> String? {
        Self.validateExecutablePath(rawPath, for: tool)
    }

    private func listSubdirectories(at path: String) -> [String] {
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            return []
        }
        return items.filter { item in
            var isDir: ObjCBool = false
            let full = joinPath(path, item)
            return FileManager.default.fileExists(atPath: full, isDirectory: &isDir) && isDir.boolValue
        }
    }

    private func joinPath(_ components: String...) -> String {
        var url = URL(fileURLWithPath: components.first ?? "/")
        for component in components.dropFirst() {
            url.appendPathComponent(component)
        }
        return url.path
    }
}

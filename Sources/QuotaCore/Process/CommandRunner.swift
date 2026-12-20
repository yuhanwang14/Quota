import Darwin
import Foundation

public struct ProcessOutput: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data
    public let durationMs: Int
}

public enum WhitelistedInvocation: Sendable {
    case ocxAccountList(refresh: Bool)
    case ocxUsage(range: UsageRange, surface: UsageSurface)
    case agyUsage
    case agyAccountUsage(AgyExtraAccount)
    case hdiutilAttach(mountPoint: String, dmgPath: String)
    case hdiutilDetach(mountPoint: String, force: Bool)

    public var tool: ManagedTool? {
        switch self {
        case .ocxAccountList, .ocxUsage:
            return .ocx
        case .agyUsage, .agyAccountUsage:
            return .agy
        case .hdiutilAttach, .hdiutilDetach:
            return nil
        }
    }

    public var fixedExecutablePath: String? {
        switch self {
        case .hdiutilAttach, .hdiutilDetach:
            return "/usr/bin/hdiutil"
        case .ocxAccountList, .ocxUsage, .agyUsage, .agyAccountUsage:
            return nil
        }
    }

    public var arguments: [String] {
        switch self {
        case .ocxAccountList(let refresh):
            var args = ["account", "list", "--quota", "--json"]
            if refresh {
                args.append("--refresh")
            }
            return args
        case .ocxUsage(let range, let surface):
            return ["usage", "--range", range.rawValue, "--surface", surface.rawValue, "--json"]
        case .agyUsage, .agyAccountUsage:
            return ["usage", "--json"]
        case .hdiutilAttach(let mountPoint, let dmgPath):
            return ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint, dmgPath]
        case .hdiutilDetach(let mountPoint, let force):
            var args = ["detach", mountPoint]
            if force {
                args.append("-force")
            }
            return args
        }
    }

    public var environmentOverrides: [String: String] {
        switch self {
        case .ocxAccountList, .ocxUsage, .agyUsage, .hdiutilAttach, .hdiutilDetach:
            return [:]
        case .agyAccountUsage(let account):
            return ["HOME": account.homeDirectory, "AGY_CLI_FORCE_FILE_TOKEN_STORAGE": "1"]
        }
    }

    public var timeoutSeconds: Int {
        switch self {
        case .ocxAccountList(let refresh):
            return refresh ? 30 : 8
        case .ocxUsage:
            return 8
        case .agyUsage, .agyAccountUsage:
            return 30
        case .hdiutilAttach:
            return 30
        case .hdiutilDetach:
            return 15
        }
    }
}

extension LocalModelService.Invocation {
    var arguments: [String] {
        switch action {
        case .status: ["status", "--json"]
        case .start: ["start", "--no-wait", "--json"]
        case .stop: ["stop", "--json"]
        }
    }

    var timeoutSeconds: Int {
        switch action {
        case .status: 10
        case .start, .stop: 75
        }
    }
}

enum ProcessExecutorError: Error, Equatable {
    case launchFailed(errno: Int32, description: String)
    case timedOut(seconds: Int)
    case cancelled
}

private final class ActiveIOTracker: @unchecked Sendable {
    static let shared = ActiveIOTracker()
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.withLock { count += 1 }
    }

    func decrement() {
        lock.withLock { count = max(0, count - 1) }
    }

    var activeCount: Int {
        lock.withLock { count }
    }
}

private final class PipeStreamCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let fd: Int32
    private let queue: DispatchQueue
    private let ioGroup: DispatchGroup
    private let outputLimit: Int
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var stopped = false

    init(fd: Int32, label: String, ioGroup: DispatchGroup, outputLimit: Int) {
        self.fd = fd
        self.queue = DispatchQueue(label: label)
        self.ioGroup = ioGroup
        self.outputLimit = max(0, outputLimit)
    }

    func start() {
        ActiveIOTracker.shared.increment()
        ioGroup.enter()

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        let readSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        readSource.setEventHandler { [weak self] in
            self?.drainAvailable()
        }
        readSource.setCancelHandler { [weak self] in
            guard let self else { return }
            Darwin.close(self.fd)
            self.lock.withLock {
                self.source = nil
            }
            ActiveIOTracker.shared.decrement()
            self.ioGroup.leave()
        }

        lock.withLock {
            if stopped {
                readSource.cancel()
            } else {
                self.source = readSource
                readSource.resume()
            }
        }
    }

    func stop() {
        let toCancel: DispatchSourceRead? = lock.withLock {
            guard !stopped else { return nil }
            stopped = true
            let s = source
            return s
        }
        toCancel?.cancel()
    }

    func readData() -> Data {
        lock.withLock { buffer }
    }

    private func drainAvailable() {
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let bytesRead = chunk.withUnsafeMutableBytes { rawBuf -> Int in
                guard let ptr = rawBuf.baseAddress else { return -1 }
                return Darwin.read(fd, ptr, rawBuf.count)
            }
            if bytesRead > 0 {
                lock.withLock {
                    let count = min(bytesRead, outputLimit - buffer.count)
                    if count > 0 { buffer.append(chunk, count: count) }
                }
            } else if bytesRead == 0 {
                stop()
                break
            } else {
                let err = errno
                if err == EINTR {
                    continue
                }
                if err == EAGAIN || err == EWOULDBLOCK {
                    break
                }
                stop()
                break
            }
        }
    }
}

private final class ProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ProcessOutput, Error>?
    private var pendingResult: Result<ProcessOutput, Error>?
    private var completed = false
    private var timeoutTask: Task<Void, Never>?
    private var escalationTask: Task<Void, Never>?
    private var terminationInitiated = false
    private var processGroupGone = false

    func setContinuation(_ cont: CheckedContinuation<ProcessOutput, Error>) {
        let immediate: Result<ProcessOutput, Error>? = lock.withLock {
            if let pending = pendingResult {
                pendingResult = nil
                completed = true
                return pending
            }
            continuation = cont
            return nil
        }
        if let immediate {
            cont.resume(with: immediate)
        }
    }

    func setTimeoutTask(_ task: Task<Void, Never>) {
        let shouldCancel = lock.withLock {
            if completed || pendingResult != nil {
                return true
            }
            timeoutTask = task
            return false
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func finish(with result: Result<ProcessOutput, Error>) -> (continuation: CheckedContinuation<ProcessOutput, Error>?, claimed: Bool) {
        lock.withLock {
            guard !completed, pendingResult == nil else {
                return (nil, false)
            }
            timeoutTask?.cancel()
            timeoutTask = nil
            if let cont = continuation {
                continuation = nil
                completed = true
                return (cont, true)
            } else {
                pendingResult = result
                return (nil, true)
            }
        }
    }

    func beginTerminationIfNeeded() -> Bool {
        lock.withLock {
            guard !processGroupGone, !terminationInitiated else {
                return false
            }
            terminationInitiated = true
            return true
        }
    }

    func setEscalationTask(_ task: Task<Void, Never>) {
        let shouldCancel = lock.withLock {
            if processGroupGone {
                return true
            }
            escalationTask = task
            return false
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func markProcessGroupGone() {
        let taskToCancel: Task<Void, Never>? = lock.withLock {
            processGroupGone = true
            let t = escalationTask
            escalationTask = nil
            return t
        }
        taskToCancel?.cancel()
    }

    func isProcessGroupGone() -> Bool {
        lock.withLock { processGroupGone }
    }
}

enum ProcessExecutor {
    static var activePipeReaderCount: Int {
        ActiveIOTracker.shared.activeCount
    }

    private static func ensureDescriptorAboveStderr(_ fd: inout Int32) -> Int32? {
        guard fd >= 0 else { return EBADF }
        if fd > STDERR_FILENO {
            let flags = Darwin.fcntl(fd, F_GETFD, 0)
            guard flags >= 0, Darwin.fcntl(fd, F_SETFD, flags | FD_CLOEXEC) == 0 else {
                return errno != 0 ? errno : EBADF
            }
            return nil
        }
        let lifted = Darwin.fcntl(fd, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
        let err = errno
        Darwin.close(fd)
        fd = lifted
        if lifted <= STDERR_FILENO {
            return err != 0 ? err : EBADF
        }
        return nil
    }

    static func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        timeoutSeconds: Int,
        outputLimit: Int = .max,
        timeoutGraceNanoseconds: UInt64? = nil,
        postExitReadMaxWaitSeconds: TimeInterval = 1.5
    ) async throws -> ProcessOutput {
        if Task.isCancelled {
            throw ProcessExecutorError.cancelled
        }

        let startNanos = DispatchTime.now().uptimeNanoseconds

        var stdoutFDs: [Int32] = [-1, -1]
        var stderrFDs: [Int32] = [-1, -1]
        defer {
            for fd in stdoutFDs where fd >= 0 { Darwin.close(fd) }
            for fd in stderrFDs where fd >= 0 { Darwin.close(fd) }
        }

        guard Darwin.pipe(&stdoutFDs) == 0 else {
            let err = errno
            throw ProcessExecutorError.launchFailed(errno: err, description: String(cString: strerror(err)))
        }
        guard Darwin.pipe(&stderrFDs) == 0 else {
            let err = errno
            throw ProcessExecutorError.launchFailed(errno: err, description: String(cString: strerror(err)))
        }

        if let err = ensureDescriptorAboveStderr(&stdoutFDs[0]) ??
            ensureDescriptorAboveStderr(&stdoutFDs[1]) ??
            ensureDescriptorAboveStderr(&stderrFDs[0]) ??
            ensureDescriptorAboveStderr(&stderrFDs[1]) {
            throw ProcessExecutorError.launchFailed(errno: err, description: String(cString: strerror(err)))
        }

        var fileActions: posix_spawn_file_actions_t?
        let initActionsRC = posix_spawn_file_actions_init(&fileActions)
        guard initActionsRC == 0 else {
            throw ProcessExecutorError.launchFailed(errno: initActionsRC, description: String(cString: strerror(initActionsRC)))
        }
        defer { _ = posix_spawn_file_actions_destroy(&fileActions) }

        let fileActionChecks: [Int32] = [
            posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0),
            posix_spawn_file_actions_adddup2(&fileActions, stdoutFDs[1], STDOUT_FILENO),
            posix_spawn_file_actions_adddup2(&fileActions, stderrFDs[1], STDERR_FILENO),
            posix_spawn_file_actions_addclose(&fileActions, stdoutFDs[0]),
            posix_spawn_file_actions_addclose(&fileActions, stdoutFDs[1]),
            posix_spawn_file_actions_addclose(&fileActions, stderrFDs[0]),
            posix_spawn_file_actions_addclose(&fileActions, stderrFDs[1]),
        ]
        if let failingRC = fileActionChecks.first(where: { $0 != 0 }) {
            throw ProcessExecutorError.launchFailed(errno: failingRC, description: String(cString: strerror(failingRC)))
        }

        var attr: posix_spawnattr_t?
        let initAttrRC = posix_spawnattr_init(&attr)
        guard initAttrRC == 0 else {
            throw ProcessExecutorError.launchFailed(errno: initAttrRC, description: String(cString: strerror(initAttrRC)))
        }
        defer { _ = posix_spawnattr_destroy(&attr) }

        let spawnFlags = Int16(POSIX_SPAWN_SETPGROUP) | Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)
        let attrChecks: [Int32] = [
            posix_spawnattr_setflags(&attr, spawnFlags),
            posix_spawnattr_setpgroup(&attr, 0),
        ]
        if let failingRC = attrChecks.first(where: { $0 != 0 }) {
            throw ProcessExecutorError.launchFailed(errno: failingRC, description: String(cString: strerror(failingRC)))
        }

        let argvStrings = [executablePath] + arguments
        var cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgv { free(ptr) }
        }
        guard !cArgv.dropLast().contains(where: { $0 == nil }) else {
            throw ProcessExecutorError.launchFailed(errno: ENOMEM, description: String(cString: strerror(ENOMEM)))
        }

        let envStrings = environment.map { "\($0.key)=\($0.value)" }
        var cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cEnv { free(ptr) }
        }
        guard !cEnv.dropLast().contains(where: { $0 == nil }) else {
            throw ProcessExecutorError.launchFailed(errno: ENOMEM, description: String(cString: strerror(ENOMEM)))
        }

        var spawnedPid: pid_t = 0
        let spawnRC = posix_spawn(&spawnedPid, executablePath, &fileActions, &attr, &cArgv, &cEnv)

        Darwin.close(stdoutFDs[1])
        stdoutFDs[1] = -1
        Darwin.close(stderrFDs[1])
        stderrFDs[1] = -1

        guard spawnRC == 0, spawnedPid > 0 else {
            let errNo = spawnRC != 0 ? spawnRC : ECHILD
            throw ProcessExecutorError.launchFailed(errno: errNo, description: String(cString: strerror(errNo)))
        }
        let pid = spawnedPid

        let stdoutReadFD = stdoutFDs[0]
        stdoutFDs[0] = -1
        let stderrReadFD = stderrFDs[0]
        stderrFDs[0] = -1

        let ioGroup = DispatchGroup()
        let stdoutCollector = PipeStreamCollector(
            fd: stdoutReadFD,
            label: "com.yuhanwang.quota.stdout-\(pid)",
            ioGroup: ioGroup,
            outputLimit: outputLimit
        )
        let stderrCollector = PipeStreamCollector(
            fd: stderrReadFD,
            label: "com.yuhanwang.quota.stderr-\(pid)",
            ioGroup: ioGroup,
            outputLimit: outputLimit
        )
        stdoutCollector.start()
        stderrCollector.start()

        let state = ProcessRunState()

        let waitQueue = DispatchQueue(label: "com.yuhanwang.quota.process-wait-\(pid)")
        waitQueue.async {
            var status: Int32 = 0
            while true {
                let waited = Darwin.waitpid(pid, &status, 0)
                if waited == pid {
                    break
                }
                if waited < 0 && errno == EINTR {
                    continue
                }
                break
            }

            if kill(-pid, 0) == -1 && errno == ESRCH {
                state.markProcessGroupGone()
            }

            _ = ioGroup.wait(timeout: .now() + postExitReadMaxWaitSeconds)
            stdoutCollector.stop()
            stderrCollector.stop()

            let exitCode = decodeExitStatus(status)
            let endNanos = DispatchTime.now().uptimeNanoseconds
            let durationMs = Int((endNanos - startNanos) / 1_000_000)
            let output = ProcessOutput(
                exitCode: exitCode,
                stdout: stdoutCollector.readData(),
                stderr: stderrCollector.readData(),
                durationMs: durationMs
            )

            let outcome = state.finish(with: .success(output))
            outcome.continuation?.resume(returning: output)
        }

        let timeoutDurationNs = timeoutGraceNanoseconds ?? UInt64(max(0, timeoutSeconds)) * 1_000_000_000

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.setContinuation(continuation)

                let timeoutTask = Task {
                    do {
                        try await Task.sleep(nanoseconds: timeoutDurationNs)
                    } catch {
                        return
                    }
                    let outcome = state.finish(with: .failure(ProcessExecutorError.timedOut(seconds: timeoutSeconds)))
                    if outcome.claimed {
                        terminateProcessGroup(
                            pid: pid,
                            state: state,
                            stdoutCollector: stdoutCollector,
                            stderrCollector: stderrCollector
                        )
                    }
                    outcome.continuation?.resume(throwing: ProcessExecutorError.timedOut(seconds: timeoutSeconds))
                }
                state.setTimeoutTask(timeoutTask)
            }
        } onCancel: {
            let outcome = state.finish(with: .failure(ProcessExecutorError.cancelled))
            if outcome.claimed {
                terminateProcessGroup(
                    pid: pid,
                    state: state,
                    stdoutCollector: stdoutCollector,
                    stderrCollector: stderrCollector
                )
            }
            outcome.continuation?.resume(throwing: ProcessExecutorError.cancelled)
        }
    }

    private static func terminateProcessGroup(
        pid: pid_t,
        state: ProcessRunState,
        stdoutCollector: PipeStreamCollector,
        stderrCollector: PipeStreamCollector
    ) {
        guard pid > 0, state.beginTerminationIfNeeded() else { return }

        _ = kill(-pid, SIGTERM)

        let escalation = Task.detached {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                stdoutCollector.stop()
                stderrCollector.stop()
                return
            }
            if !state.isProcessGroupGone() && kill(-pid, 0) == 0 {
                _ = kill(-pid, SIGKILL)
            }
            try? await Task.sleep(for: .milliseconds(250))
            stdoutCollector.stop()
            stderrCollector.stop()
        }
        state.setEscalationTask(escalation)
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
}

public actor CommandRunner {
    let locator: ToolLocator
    private var customOcxPath: String?
    private var customAgyPath: String?

    public init(
        locator: ToolLocator = ToolLocator(),
        customOcxPath: String? = nil,
        customAgyPath: String? = nil
    ) {
        self.locator = locator
        self.customOcxPath = ToolLocator.validateExecutablePath(customOcxPath, for: .ocx)
        self.customAgyPath = ToolLocator.validateExecutablePath(customAgyPath, for: .agy)
    }

    public func updateCustomPaths(ocxPath: String?, agyPath: String?) async {
        let validOcx = ToolLocator.validateExecutablePath(ocxPath, for: .ocx)
        let validAgy = ToolLocator.validateExecutablePath(agyPath, for: .agy)
        if validOcx != customOcxPath {
            customOcxPath = validOcx
            await locator.invalidate(.ocx)
        }
        if validAgy != customAgyPath {
            customAgyPath = validAgy
            await locator.invalidate(.agy)
        }
    }

    public func discoveryInfo(for tool: ManagedTool) async -> ToolDiscoveryInfo {
        let custom = customPath(for: tool)
        if let existing = await locator.currentInfo(tool) {
            if existing.resolvedPath != nil {
                return await locator.resolveWithInfo(tool, customPath: custom)
            }
            if let staticFound = await locator.resolveStaticOnly(tool, customPath: custom) {
                return staticFound
            }
            return existing
        }
        return await locator.resolveWithInfo(tool, customPath: custom)
    }

    public func isToolAvailable(_ tool: ManagedTool) async -> Bool {
        await discoveryInfo(for: tool).resolvedPath != nil
    }

    public func redetectTool(_ tool: ManagedTool) async -> ToolDiscoveryInfo {
        await locator.redetect(tool, customPath: customPath(for: tool))
    }

    static func runLocalModel(_ invocation: LocalModelService.Invocation) async throws -> ProcessOutput? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard LocalModelInstallation(home: home).isValid() else { return nil }
        if invocation.action != .status {
            guard await invocation.authorize() else { throw LocalModelActionError.expired }
        }
        return try await ProcessExecutor.run(
            executablePath: "\(home)/.local/bin/qwen4-service",
            arguments: invocation.arguments,
            environment: ["HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"],
            timeoutSeconds: invocation.timeoutSeconds,
            outputLimit: LocalModelService.maximumOutputBytes + 1
        )
    }

    public func run(_ invocation: WhitelistedInvocation) async throws -> ProcessOutput {
        if Task.isCancelled {
            throw SourceError.nonZeroExit(code: -1, summary: "cancelled")
        }

        if let fixedPath = invocation.fixedExecutablePath {
            guard isSafeFixedInvocationArguments(invocation) else {
                throw SourceError.nonZeroExit(code: -1, summary: "invalid hdiutil arguments")
            }
            return try await executeWithMappedErrors(path: fixedPath, invocation: invocation)
        }

        guard let tool = invocation.tool else {
            throw SourceError.binaryNotFound(tool: "unknown")
        }
        let custom = customPath(for: tool)

        let firstPath = try await resolveExecutablePath(for: tool, customPath: custom)

        do {
            return try await executeOnce(path: firstPath, invocation: invocation)
        } catch let err as ProcessExecutorError {
            if case .launchFailed(let errNo, _) = err, errNo == ENOENT {
                await locator.invalidate(tool)
                let retryPath = try await resolveExecutablePath(for: tool, customPath: custom)
                return try await executeWithMappedErrors(path: retryPath, invocation: invocation)
            }
            throw mapExecutorError(err, toolName: tool.rawValue)
        } catch is RetryableMissingBinaryError {
            await locator.invalidate(tool)
            let retryPath = try await resolveExecutablePath(for: tool, customPath: custom)
            return try await executeWithMappedErrors(path: retryPath, invocation: invocation)
        }
    }

    private func resolveExecutablePath(for tool: ManagedTool, customPath: String?) async throws -> String {
        let info = await locator.resolveWithInfo(tool, customPath: customPath)
        if let resolved = info.resolvedPath {
            return resolved
        }
        if info.method == .notFound {
            throw SourceError.binaryNotFound(tool: tool.rawValue)
        }
        throw SourceError.nonZeroExit(code: -1, summary: "tool probe interrupted")
    }

    private struct RetryableMissingBinaryError: Error {}

    private func isSafeFixedInvocationArguments(_ invocation: WhitelistedInvocation) -> Bool {
        switch invocation {
        case .hdiutilAttach(let mountPoint, let dmgPath):
            return Self.isSafeAbsoluteArgumentPath(mountPoint) && Self.isSafeAbsoluteArgumentPath(dmgPath)
        case .hdiutilDetach(let mountPoint, _):
            return Self.isSafeAbsoluteArgumentPath(mountPoint)
        case .ocxAccountList, .ocxUsage, .agyUsage, .agyAccountUsage:
            return true
        }
    }

    private static func isSafeAbsoluteArgumentPath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.contains("\0")
    }

    private func executeOnce(path: String, invocation: WhitelistedInvocation) async throws -> ProcessOutput {
        let validatedPath: String
        if let fixedPath = invocation.fixedExecutablePath {
            guard path == fixedPath, fixedPath == "/usr/bin/hdiutil", Darwin.access(fixedPath, X_OK) == 0 else {
                throw SourceError.binaryNotFound(tool: "hdiutil")
            }
            validatedPath = fixedPath
        } else if let tool = invocation.tool {
            guard let resolved = ToolLocator.validateExecutablePath(path, for: tool) else {
                throw SourceError.binaryNotFound(tool: tool.rawValue)
            }
            validatedPath = resolved
        } else {
            throw SourceError.binaryNotFound(tool: "unknown")
        }
        let env = Self.buildEnvironment(forExecutablePath: validatedPath, invocation: invocation)
        let output = try await ProcessExecutor.run(
            executablePath: validatedPath,
            arguments: invocation.arguments,
            environment: env,
            timeoutSeconds: invocation.timeoutSeconds
        )
        if output.exitCode == 127 {
            throw RetryableMissingBinaryError()
        }
        return output
    }

    private func executeWithMappedErrors(path: String, invocation: WhitelistedInvocation) async throws -> ProcessOutput {
        let toolName = invocation.tool?.rawValue ?? "hdiutil"
        do {
            return try await executeOnce(path: path, invocation: invocation)
        } catch let err as ProcessExecutorError {
            throw mapExecutorError(err, toolName: toolName)
        } catch is RetryableMissingBinaryError {
            throw SourceError.binaryNotFound(tool: toolName)
        }
    }

    private func mapExecutorError(_ error: ProcessExecutorError, toolName: String) -> SourceError {
        switch error {
        case .launchFailed(let errNo, let desc):
            if errNo == ENOENT {
                return .binaryNotFound(tool: toolName)
            }
            return .nonZeroExit(code: errNo, summary: TextSanitizer.sanitizeErrorSummary(desc))
        case .timedOut(let seconds):
            return .timeout(seconds: seconds)
        case .cancelled:
            return .nonZeroExit(code: -1, summary: "cancelled")
        }
    }

    private func customPath(for tool: ManagedTool) -> String? {
        switch tool {
        case .ocx: return customOcxPath
        case .agy: return customAgyPath
        default: return nil
        }
    }

    public static func buildEnvironment(forExecutablePath executablePath: String, invocation: WhitelistedInvocation) -> [String: String] {
        buildEnvironment(forExecutablePath: executablePath)
            .merging(invocation.environmentOverrides) { _, override in override }
    }

    public static func buildEnvironment(forExecutablePath executablePath: String) -> [String: String] {
        let fileURL = URL(fileURLWithPath: executablePath)
        let directParent = fileURL.deletingLastPathComponent().path
        let realParent = fileURL.resolvingSymlinksInPath().deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        var pathComponents: [String] = []
        for dir in [directParent, realParent, "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] {
            if !dir.isEmpty && !pathComponents.contains(dir) {
                pathComponents.append(dir)
            }
        }

        var env: [String: String] = [
            "HOME": home,
            "PATH": pathComponents.joined(separator: ":"),
            "TERM": "dumb",
            "NO_COLOR": "1"
        ]
        if let lang = ProcessInfo.processInfo.environment["LANG"] {
            env["LANG"] = lang
        }
        return env
    }
}

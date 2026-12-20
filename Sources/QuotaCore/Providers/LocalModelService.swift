import CryptoKit
import Darwin
import Foundation
import QuotaShared

public enum LocalModelActionError: Error, Sendable, Equatable {
    case busy, unavailable, expired
}

public actor LocalModelService {
    public typealias Authorization = @MainActor @Sendable () -> Bool

    struct Invocation: Sendable {
        enum Action: Sendable {
            case status, start, stop
        }

        let action: Action

        let authorize: Authorization

        fileprivate init(_ action: Action, authorize: @escaping Authorization) {
            self.action = action
            self.authorize = authorize
        }
    }

    static let maximumOutputBytes = 16 * 1024
    private let runInvocation: @Sendable (Invocation) async throws -> ProcessOutput?
    private var changingState = false

    public init() {
        runInvocation = CommandRunner.runLocalModel
    }

    init(runInvocation: @escaping @Sendable (Invocation) async throws -> ProcessOutput?) {
        self.runInvocation = runInvocation
    }

    public func probe() async -> LocalModelState? {
        do {
            return try await invoke(.status)?.state
        } catch {
            return .unavailable
        }
    }

    public func setEnabled(_ enabled: Bool, authorize: @escaping Authorization = { true }) async throws -> LocalModelState {
        guard !changingState else { throw LocalModelActionError.busy }
        changingState = true
        defer { changingState = false }

        guard let current = try await invoke(.status) else { throw LocalModelActionError.unavailable }
        guard await authorize() else { throw LocalModelActionError.expired }
        if current.state.isEnabled == enabled { return current.state }

        let action: Invocation.Action
        switch (enabled, current.state) {
        case (true, .off):
            action = .start
        case (false, .ready), (false, .idle):
            action = .stop
        default:
            throw LocalModelActionError.unavailable
        }

        guard let result = try await invoke(action, authorize: authorize),
              result.state.isEnabled == enabled, result.enabled == enabled else {
            throw LocalModelActionError.unavailable
        }
        return result.state
    }

    private func invoke(_ action: Invocation.Action, authorize: @escaping Authorization = { true }) async throws -> Status? {
        let output: ProcessOutput
        do {
            try Task.checkCancellation()
            guard let result = try await runInvocation(Invocation(action, authorize: authorize)) else { return nil }
            output = result
        } catch let error as LocalModelActionError {
            throw error
        } catch {
            throw LocalModelActionError.unavailable
        }
        guard output.stdout.count <= Self.maximumOutputBytes else { throw LocalModelActionError.unavailable }
        let decoder = JSONDecoder()
        if output.exitCode != 0 {
            if action == .stop,
               let refusal = try? decoder.decode(Refusal.self, from: output.stdout),
               refusal.error.hasPrefix("Qwen is processing a request.") {
                throw LocalModelActionError.busy
            }
            throw LocalModelActionError.unavailable
        }
        guard let status = try? decoder.decode(Status.self, from: output.stdout), status.isValid else {
            throw LocalModelActionError.unavailable
        }
        return status
    }

    private struct Refusal: Decodable {
        let error: String
    }

    private struct Status: Decodable {
        let service: String
        let model: String
        let baseURL: String
        let state: LocalModelState
        let enabled: Bool
        let loaded: Bool
        let pid: Int32?
        let ready: Bool
        let weightsReleased: Bool?
        let error: String?

        private enum CodingKeys: String, CodingKey {
            case service, model, state, enabled, loaded, pid, ready, error
            case baseURL = "base_url"
            case weightsReleased = "weights_released"
        }

        var isValid: Bool {
            var endpoint = URLComponents()
            endpoint.scheme = "http"
            endpoint.host = "127.0.0.1"
            endpoint.port = LocalModelInstallation.port
            endpoint.path = "/v1"
            guard service == LocalModelInstallation.label, model == LocalModelInstallation.model,
                  baseURL == endpoint.string, error == nil, pid.map({ $0 > 0 }) ?? true else { return false }
            switch state {
            case .off: return !loaded && pid == nil && !ready && weightsReleased == nil
            case .starting: return loaded && !ready
            case .ready: return loaded && pid != nil && ready && weightsReleased != true
            case .idle: return loaded && pid != nil && ready && weightsReleased == true
            case .unavailable: return false
            }
        }
    }
}

struct LocalModelInstallation {
    static let label = "local.qwen4.api"
    static let model = "local/Qwen4-35B-A3B-Unbound"
    static let port = 18435
    private static let firstShard = "models/unbound/Qwen4-35B-A3B-Unbound-Q5_K_M-00001-of-00002.gguf"
    static let modelFiles: [String: Int64] = [
        firstShard: 27_789_172_864,
        "models/unbound/Qwen4-35B-A3B-Unbound-Q5_K_M-00002-of-00002.gguf": 15_360_344_256,
        "models/draft/LICENSE": 11_338,
        "models/draft/config.json": 2_072,
        "models/draft/model.safetensors": 790_326_328
    ]

    private let home: String
    private let serviceDigest: String
    private let requiredFiles: [String: Int64]

    init(
        home: String,
        serviceDigest: String = "681e9b02078c2643e6ee66fc54a2da210436c0b38faea8f4d84f63bcacb99de6",
        requiredFiles: [String: Int64] = Self.modelFiles
    ) {
        self.home = home
        self.serviceDigest = serviceDigest
        self.requiredFiles = requiredFiles
    }

    private var profile: [String: Any] {
        [
            "key": "unbound", "profile": "singlekv4", "port": Self.port, "context": 131072,
            "title": "Qwen4-35B-A3B-Unbound", "api_model": Self.model, "required_files": requiredFiles,
            "ready_path": "/ready", "quantization": "Q5_K_M", "expert_memory": "16G",
            "command": [
                "$Q4HOME/bin/splash", "serve", "--model", Self.model,
                "--model-dir", "$Q4HOME/\(Self.firstShard)", "--draft-model", "$Q4HOME/models/draft",
                "--language-only", "--offline", "--host", "127.0.0.1", "--port", String(Self.port),
                "--max-context", "131072", "--max-cache-disk", "0", "--idle-release", "10m",
                "--strict-thinking", "on", "--default-reasoning-effort", "high",
                "--max-concurrent-requests", "1", "--kv-format", "nvfp4", "--activations", "bf16",
                "--state-format", "fp32", "--sampling-default", "temperature=0.0", "--expert-memory", "16G"
            ]
        ]
    }

    private var launchAgent: [String: Any] {
        let root = "\(home)/Library/Application Support/Qwen4-Local"
        let log = "\(root)/logs/api-service.log"
        return [
            "Label": Self.label,
            "ProgramArguments": [
                "\(root)/splash-1.8.2/python/bin/python3", "-IsB", "-u", "\(root)/bin/chat.py", "--managed"
            ],
            "WorkingDirectory": root, "RunAtLoad": true, "KeepAlive": true,
            "ThrottleInterval": 20, "ExitTimeOut": 45, "Umask": 0o077,
            "EnvironmentVariables": [
                "HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "LANG": "en_US.UTF-8", "NO_PROXY": "localhost,127.0.0.1"
            ],
            "StandardOutPath": log, "StandardErrorPath": log
        ]
    }

    private static let wrapper = """
        #!/bin/sh
        set -eu
        root="$HOME/Library/Application Support/Qwen4-Local"
        exec "$root/splash-1.8.2/python/bin/python3" -IsB -u "$root/bin/service.py" "$@"
        """ + "\n\n"

    func isValid() -> Bool {
        do {
            let user = try TrustedDirectory(home: home)
            let library = try user.directory("Library")
            let root = try library.directory("Application Support").directory("Qwen4-Local")
            let bin = try root.directory("bin")
            let selection = try JSONSerialization.jsonObject(with: bin.read("selected.json"))
            let plist = try library.directory("LaunchAgents").read("local.qwen4.api.plist")
            let agent = try PropertyListSerialization.propertyList(from: plist, format: nil)
            guard try Self.matches(selection, profile), try Self.matches(agent, launchAgent) else { return false }

            let models = try root.directory("models")
            let unbound = try models.directory("unbound")
            let draft = try models.directory("draft")
            for (path, size) in requiredFiles {
                let directory = path.hasPrefix("models/unbound/") ? unbound : draft
                try directory.requireFile((path as NSString).lastPathComponent, size: size)
            }

            try bin.requireFile("chat.py")
            try bin.requireFile("splash", executable: true)
            let python = try root.directory("splash-1.8.2").directory("python").directory("bin")
            try python.requirePython()
            try root.requireSafeDestination("api-control.lock")
            try root.directory("logs").requireSafeDestination("api-service.log")

            let script = try bin.read("service.py")
            let digest = SHA256.hash(data: script).map { String(format: "%02x", $0) }.joined()
            guard digest == serviceDigest else { return false }
            let commands = try user.directory(".local").directory("bin")
            let wrapper = try commands.read("qwen4-service", executable: true)
            return wrapper.elementsEqual(Self.wrapper.utf8)
        } catch {
            return false
        }
    }

    private static func matches(_ value: Any, _ expected: [String: Any]) throws -> Bool {
        guard JSONSerialization.isValidJSONObject(value) else { return false }
        return try JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
            == JSONSerialization.data(withJSONObject: expected, options: .sortedKeys)
    }
}

private final class TrustedDirectory {
    private let fd: Int32
    private let path: String

    init(home: String) throws {
        guard home.hasPrefix("/"), getuid() == geteuid() else { throw LocalModelActionError.unavailable }
        let directory = try LocalFileGuard.openVerifiedDirectory(basePath: home, relativeComponents: []).get()
        var info = stat()
        guard fstat(directory.fd, &info) == 0, Self.isTrusted(info, type: S_IFDIR, executable: true) else {
            Darwin.close(directory.fd)
            throw LocalModelActionError.unavailable
        }
        fd = directory.fd
        path = directory.canonicalPath
    }

    private init(fd: Int32, path: String) {
        self.fd = fd
        self.path = path
    }

    deinit {
        Darwin.close(fd)
    }

    func directory(_ name: String) throws -> TrustedDirectory {
        let child = Darwin.openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard child >= 0 else { throw LocalModelActionError.unavailable }
        let expected = "\(path)/\(name)"
        var info = stat()
        guard fstat(child, &info) == 0, Self.isTrusted(info, type: S_IFDIR, executable: true),
              LocalFileGuard.pathFromFD(child) == expected else {
            Darwin.close(child)
            throw LocalModelActionError.unavailable
        }
        return TrustedDirectory(fd: child, path: expected)
    }

    func requireFile(_ name: String, executable: Bool = false, size: Int64? = nil) throws {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
              Self.isTrusted(info, type: S_IFREG, executable: executable),
              info.st_size > 0, size == nil || info.st_size == size else {
            throw LocalModelActionError.unavailable
        }
    }

    func requireSafeDestination(_ name: String) throws {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
            guard errno == ENOENT else { throw LocalModelActionError.unavailable }
            return
        }
        guard Self.isTrusted(info, type: S_IFREG, executable: false) else {
            throw LocalModelActionError.unavailable
        }
    }

    func read(_ name: String, executable: Bool = false) throws -> Data {
        try requireFile(name, executable: executable)
        return try LocalFileGuard.readVerifiedRegularFile(
            inDirectoryFD: fd, canonicalDirectory: path, fileName: name, maxBytes: 16 * 1024
        ).get()
    }

    func requirePython() throws {
        var info = stat()
        let target = "python3.13"
        var buffer = [CChar](repeating: 0, count: target.utf8.count + 1)
        guard fstatat(fd, "python3", &info, AT_SYMLINK_NOFOLLOW) == 0,
              info.st_mode & S_IFMT == S_IFLNK, info.st_uid == getuid(), info.st_nlink == 1,
              Darwin.readlinkat(fd, "python3", &buffer, buffer.count) == target.utf8.count,
              buffer.elementsEqual(target.utf8CString) else { throw LocalModelActionError.unavailable }
        try requireFile(target, executable: true)
    }

    private static func isTrusted(_ info: stat, type: mode_t, executable: Bool) -> Bool {
        info.st_mode & S_IFMT == type && info.st_uid == getuid()
            && (type == S_IFDIR || info.st_nlink == 1)
            && info.st_mode & 0o7022 == 0 && info.st_mode & 0o400 != 0
            && (!executable || info.st_mode & 0o100 != 0)
    }
}

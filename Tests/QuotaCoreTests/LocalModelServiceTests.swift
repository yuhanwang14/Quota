import CryptoKit
import Foundation
import Testing
@testable import QuotaCore

@Suite("Local Qwen service")
struct LocalModelServiceTests {
    private let statusCommand = ["status", "--json"]
    private let startCommand = ["start", "--no-wait", "--json"]
    private let stopCommand = ["stop", "--json"]

    @Test("Probe distinguishes absence from failure and never starts or stops the service")
    func probe() async {
        let script = Script([nil, output("{}", code: 1), status(.off), status(.starting), status(.ready), status(.idle)])
        let service = script.service()
        let expected: [LocalModelState?] = [nil, .unavailable, .off, .starting, .ready, .idle]
        for state in expected {
            #expect(await service.probe() == state)
        }
        #expect(await script.commands == Array(repeating: statusCommand, count: expected.count))
    }

    @Test("Only explicit state changes send commands, with fresh status on each request")
    func desiredState() async throws {
        let script = Script([
            status(.off), status(.off), status(.starting), status(.starting),
            status(.ready), status(.idle), status(.idle), status(.off), status(.off)
        ])
        let service = script.service()
        #expect(try await service.setEnabled(false) == .off)
        #expect(try await service.setEnabled(true) == .starting)
        #expect(try await service.setEnabled(true) == .starting)
        #expect(try await service.setEnabled(true) == .ready)
        #expect(try await service.setEnabled(true) == .idle)
        #expect(try await service.setEnabled(false) == .off)
        #expect(try await service.setEnabled(false) == .off)
        #expect(await script.commands == [
            statusCommand, statusCommand, startCommand, statusCommand, statusCommand,
            statusCommand, statusCommand, stopCommand, statusCommand
        ])
    }

    @Test("Revoking control during the status probe prevents a start or stop")
    func revokedControl() async {
        for enabled in [false, true] {
            let script = Script([status(enabled ? .off : .idle)])
            await #expect(throws: LocalModelActionError.expired) {
                _ = try await script.service().setEnabled(enabled) { false }
            }
            #expect(await script.commands == [statusCommand])
        }
    }

    @Test("Failed, foreign or inconsistent status cannot authorize an action")
    func statusFailure() async {
        let oversized = String(decoding: status(.ready).stdout, as: UTF8.self)
            + String(repeating: " ", count: LocalModelService.maximumOutputBytes)
        let failures = [
            output("invalid"), output(#"{"state":"off"}"#), output(#"{"error":"synthetic detail"}"#, code: 1),
            output(oversized),
            status(.ready, model: "another"), status(.ready, service: "different"),
            status(.ready, port: 8080), status(.ready, pid: "null"), status(.ready, ready: false),
            status(.idle, released: "false"), status(.off, pid: "12"), status(.unavailable)
        ]
        for failure in failures {
            let script = Script([failure, failure, failure])
            let service = script.service()
            #expect(await service.probe() == .unavailable)
            for enabled in [false, true] {
                await #expect(throws: LocalModelActionError.unavailable) {
                    _ = try await service.setEnabled(enabled)
                }
            }
            #expect(await script.commands == [statusCommand, statusCommand, statusCommand])
        }
    }

    @Test("A registered service with an unreachable API is never stopped")
    func starting() async {
        for pid in ["null", "23"] {
            let script = Script([status(.starting, pid: pid)])
            await #expect(throws: LocalModelActionError.unavailable) {
                _ = try await script.service().setEnabled(false)
            }
            #expect(await script.commands == [statusCommand])
        }
    }

    @Test("A busy stop is surfaced once without a retry or fallback")
    func busy() async {
        let refusal = output(#"{"error":"Qwen is processing a request. Try again after it finishes."}"#, code: 1)
        let script = Script([status(.ready), refusal])
        await #expect(throws: LocalModelActionError.busy) {
            _ = try await script.service().setEnabled(false)
        }
        #expect(await script.commands == [statusCommand, stopCommand])
    }

    @Test("Missing installs, failed launches and unconfirmed results expose only typed errors")
    func actionFailure() async {
        let missing = Script([nil])
        await #expect(throws: LocalModelActionError.unavailable) {
            _ = try await missing.service().setEnabled(true)
        }
        #expect(await missing.commands == [statusCommand])
        let failing = LocalModelService { _ in throw CocoaError(.fileReadUnknown) }
        #expect(await failing.probe() == .unavailable)
        await #expect(throws: LocalModelActionError.unavailable) {
            _ = try await failing.setEnabled(false)
        }
        for reply in [nil, status(.off), output(#"{"error":"synthetic detail"}"#, code: 1)] {
            let script = Script([status(.off), reply])
            await #expect(throws: LocalModelActionError.unavailable) {
                _ = try await script.service().setEnabled(true)
            }
            #expect(await script.commands == [statusCommand, startCommand])
        }
        let stop = Script([status(.ready), status(.idle)])
        await #expect(throws: LocalModelActionError.unavailable) {
            _ = try await stop.service().setEnabled(false)
        }
    }

    private actor Script {
        var commands: [[String]] = []
        private var outputs: [ProcessOutput?]

        init(_ outputs: [ProcessOutput?]) {
            self.outputs = outputs
        }

        nonisolated func service() -> LocalModelService {
            LocalModelService { await self.next($0) }
        }

        private func next(_ invocation: LocalModelService.Invocation) -> ProcessOutput? {
            commands.append(invocation.arguments)
            return outputs.isEmpty ? nil : outputs.removeFirst()
        }
    }

    private func output(_ text: String, code: Int32 = 0) -> ProcessOutput {
        ProcessOutput(exitCode: code, stdout: Data(text.utf8), stderr: Data("synthetic detail".utf8), durationMs: 1)
    }

    private func status(
        _ state: LocalModelState, model: String = "local/Qwen4-35B-A3B-Unbound",
        service: String = "local.qwen4.api", port: Int = 18435,
        pid: String? = nil, ready: Bool? = nil, released: String? = nil
    ) -> ProcessOutput {
        let active = state != .off
        let available = state == .ready || state == .idle
        let weights = available ? String(state == .idle) : "null"
        return output("""
            {"service":"\(service)","model":"\(model)","base_url":"http://127.0.0.1:\(port)/v1",
             "state":"\(state.rawValue)","enabled":\(active),"loaded":\(active),"pid":\(pid ?? (active ? "23" : "null")),
             "ready":\(ready ?? available),"weights_released":\(released ?? weights)}
            """)
    }

    @Test("The fixed profile and launch agent must agree with the installed files")
    func fixedProfile() throws {
        let fixture = try InstallationFixture()
        defer { fixture.cleanUp() }
        #expect(fixture.installation.isValid())
        #expect(!LocalModelInstallation(home: fixture.home.path).isValid())
        for (field, value) in [
            ("api_model", "other"), ("profile", "singlekv8"), ("port", 9000),
            ("command", ["$Q4HOME/bin/splash", "serve"]), ("required_files", ["../other": 1])
        ] as [(String, Any)] {
            try fixture.writeProfile(overriding: [field: value])
            #expect(!fixture.installation.isValid(), "\(field)")
        }
        try fixture.writeProfile()
        for (field, value) in [
            ("Label", "other"), ("Program", "/tmp/other"), ("ProgramArguments", ["other"]),
            ("WorkingDirectory", "/tmp"), ("EnvironmentVariables", ["HOME": "/tmp"])
        ] as [(String, Any)] {
            try fixture.writeAgent(overriding: [field: value])
            #expect(!fixture.installation.isValid(), "\(field)")
        }
        try fixture.writeAgent()
        #expect(fixture.installation.isValid())
        let draft = fixture.root.appendingPathComponent("models/draft/model.safetensors")
        try Data("short".utf8).write(to: draft)
        #expect(!fixture.installation.isValid())
        try FileManager.default.removeItem(at: draft)
        #expect(!fixture.installation.isValid())
    }

    @Test("Symlinked directories, files, interpreter substitutions and unsafe writes are rejected")
    func substitutions() throws {
        let fixture = try InstallationFixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let python = fixture.root.appendingPathComponent("splash-1.8.2/python/bin/python3")
        let binary = python.appendingPathExtension("13")
        #expect(fixture.installation.isValid())
        for path in [
            fixture.home.appendingPathComponent(".local"), fixture.wrapper, fixture.agent, fixture.root,
            fixture.root.appendingPathComponent("bin/selected.json"), fixture.root.appendingPathComponent("bin/service.py"),
            fixture.root.appendingPathComponent("bin/chat.py"), fixture.root.appendingPathComponent("bin/splash"),
            fixture.root.appendingPathComponent("models/draft/config.json"), binary
        ] {
            let saved = path.appendingPathExtension("original")
            try manager.moveItem(at: path, to: saved)
            try manager.createSymbolicLink(at: path, withDestinationURL: saved)
            #expect(!fixture.installation.isValid(), "\(path.lastPathComponent)")
            try manager.removeItem(at: path)
            try manager.moveItem(at: saved, to: path)
        }
        #expect(fixture.installation.isValid())
        try manager.removeItem(at: python)
        try manager.createSymbolicLink(at: python, withDestinationURL: binary)
        #expect(!fixture.installation.isValid())
        try manager.removeItem(at: python)
        try manager.createSymbolicLink(atPath: python.path, withDestinationPath: "python3.13")
        #expect(fixture.installation.isValid())
        for path in ["api-control.lock", "logs/api-service.log"] {
            let destination = fixture.root.appendingPathComponent(path)
            try manager.createSymbolicLink(at: destination, withDestinationURL: fixture.agent)
            #expect(!fixture.installation.isValid())
            try manager.removeItem(at: destination)
        }
    }

    @Test("Permissions and contents of the executable chain are checked again on discovery")
    func permissions() throws {
        let fixture = try InstallationFixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let script = fixture.root.appendingPathComponent("bin/service.py")
        for url in [
            fixture.wrapper, fixture.root.appendingPathComponent("bin/splash"),
            fixture.root.appendingPathComponent("splash-1.8.2/python/bin/python3.13")
        ] {
            for mode in [0o600, 0o720, 0o702, 0o4700] {
                try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
                #expect(!fixture.installation.isValid())
            }
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        try manager.setAttributes([.posixPermissions: 0o777], ofItemAtPath: fixture.root.path)
        #expect(!fixture.installation.isValid())
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.root.path)
        #expect(fixture.installation.isValid())
        try Data("different script".utf8).write(to: script)
        #expect(!fixture.installation.isValid())
        try InstallationFixture.script.write(to: script)
        #expect(fixture.installation.isValid())
        try Data("different wrapper".utf8).write(to: fixture.wrapper)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.wrapper.path)
        #expect(!fixture.installation.isValid())
    }
}

private struct InstallationFixture {
    static let script = Data("synthetic service".utf8)
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("quota-local-\(UUID().uuidString)")
    let files = LocalModelInstallation.modelFiles.mapValues { _ in Int64(1) }
    var root: URL { home.appendingPathComponent("Library/Application Support/Qwen4-Local") }
    var wrapper: URL { home.appendingPathComponent(".local/bin/qwen4-service") }
    var agent: URL { home.appendingPathComponent("Library/LaunchAgents/local.qwen4.api.plist") }

    var installation: LocalModelInstallation {
        let digest = SHA256.hash(data: Self.script).map { String(format: "%02x", $0) }.joined()
        return LocalModelInstallation(home: home.path, serviceDigest: digest, requiredFiles: files)
    }

    init() throws {
        let manager = FileManager.default
        let python = root.appendingPathComponent("splash-1.8.2/python/bin")
        let directories = [
            wrapper.deletingLastPathComponent(), agent.deletingLastPathComponent(), python,
            root.appendingPathComponent("bin"), root.appendingPathComponent("logs"),
            root.appendingPathComponent("models/draft"), root.appendingPathComponent("models/unbound")
        ]
        for directory in directories {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        for file in files.keys {
            try Data([0]).write(to: root.appendingPathComponent(file))
        }
        try Self.script.write(to: root.appendingPathComponent("bin/service.py"))
        try Data([0]).write(to: root.appendingPathComponent("bin/chat.py"))
        let binary = python.appendingPathComponent("python3.13")
        let splash = root.appendingPathComponent("bin/splash")
        try Data([0]).write(to: binary)
        try Data([0]).write(to: splash)
        try manager.createSymbolicLink(atPath: python.appendingPathComponent("python3").path, withDestinationPath: "python3.13")
        let launcher = """
            #!/bin/sh
            set -eu
            root="$HOME/Library/Application Support/Qwen4-Local"
            exec "$root/splash-1.8.2/python/bin/python3" -IsB -u "$root/bin/service.py" "$@"
            """ + "\n\n"
        try Data(launcher.utf8).write(to: wrapper)
        for file in [wrapper, binary, splash] {
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        }
        try writeProfile()
        try writeAgent()
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: home)
    }

    func writeProfile(overriding fields: [String: Any] = [:]) throws {
        let profile: [String: Any] = [
            "key": "unbound", "profile": "singlekv4", "port": 18435, "context": 131072,
            "title": "Qwen4-35B-A3B-Unbound", "api_model": "local/Qwen4-35B-A3B-Unbound",
            "required_files": files, "ready_path": "/ready", "quantization": "Q5_K_M", "expert_memory": "16G",
            "command": [
                "$Q4HOME/bin/splash", "serve", "--model", "local/Qwen4-35B-A3B-Unbound",
                "--model-dir", "$Q4HOME/models/unbound/Qwen4-35B-A3B-Unbound-Q5_K_M-00001-of-00002.gguf",
                "--draft-model", "$Q4HOME/models/draft", "--language-only", "--offline", "--host", "127.0.0.1",
                "--port", "18435", "--max-context", "131072", "--max-cache-disk", "0", "--idle-release", "10m",
                "--strict-thinking", "on", "--default-reasoning-effort", "high", "--max-concurrent-requests", "1",
                "--kv-format", "nvfp4", "--activations", "bf16", "--state-format", "fp32",
                "--sampling-default", "temperature=0.0", "--expert-memory", "16G"
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: profile.merging(fields) { _, new in new })
        try data.write(to: root.appendingPathComponent("bin/selected.json"))
    }

    func writeAgent(overriding fields: [String: Any] = [:]) throws {
        let definition: [String: Any] = [
            "Label": "local.qwen4.api", "WorkingDirectory": root.path,
            "ProgramArguments": [
                "\(root.path)/splash-1.8.2/python/bin/python3", "-IsB", "-u", "\(root.path)/bin/chat.py", "--managed"
            ],
            "RunAtLoad": true, "KeepAlive": true, "ThrottleInterval": 20, "ExitTimeOut": 45, "Umask": 63,
            "EnvironmentVariables": [
                "HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "LANG": "en_US.UTF-8", "NO_PROXY": "localhost,127.0.0.1"
            ],
            "StandardOutPath": "\(root.path)/logs/api-service.log",
            "StandardErrorPath": "\(root.path)/logs/api-service.log"
        ]
        let updated = definition.merging(fields) { _, new in new }
        try PropertyListSerialization.data(fromPropertyList: updated, format: .xml, options: 0).write(to: agent)
    }
}

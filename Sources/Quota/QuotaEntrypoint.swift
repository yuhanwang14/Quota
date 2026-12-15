import AppKit
import Foundation
import QuotaCore

@MainActor
@main
struct QuotaEntrypoint {
    static func main() {
        let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }

        if args.contains("--dump-snapshot") {
            let exitCode = runDumpSnapshot()
            Foundation.exit(exitCode)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private static func runDumpSnapshot() -> Int32 {
        var resultCode: Int32?

        let keepAlive = Timer(timeInterval: 3600, repeats: false) { _ in }
        RunLoop.main.add(keepAlive, forMode: .default)

        Task {
            let coordinator = makeDumpCoordinator()
            let payload = await coordinator.dumpLiveSnapshot()

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

            let code: Int32
            do {
                let data = try encoder.encode(payload)
                FileHandle.standardOutput.write(data)
                FileHandle.standardOutput.write(Data([0x0A]))
                code = 0
            } catch {
                let reason = QuotaL10n.sanitizeErrorDisplay(error.localizedDescription, locale: .current)
                let msg = QuotaL10n.format("cli.dump_snapshot.encode_failed", locale: .current, reason) + "\n"
                FileHandle.standardError.write(Data(msg.utf8))
                code = 1
            }

            await MainActor.run {
                resultCode = code
                keepAlive.invalidate()
                CFRunLoopStop(CFRunLoopGetMain())
            }
        }

        while resultCode == nil {
            RunLoop.main.run(mode: .default, before: .distantFuture)
        }
        return resultCode ?? 1
    }

    private static func makeDumpCoordinator() -> RefreshCoordinator {
        let defaultHome = (FileManager.default.homeDirectoryForCurrentUser.path as NSString).standardizingPath
        let envHomeRaw = ProcessInfo.processInfo.environment["HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedHome: String
        if let envHomeRaw, !envHomeRaw.isEmpty {
            resolvedHome = (envHomeRaw as NSString).standardizingPath
        } else {
            resolvedHome = defaultHome
        }
        guard resolvedHome != defaultHome else {
            return RefreshCoordinator(preferences: PreferencesStore().load())
        }
        let locator = ToolLocator(homeDirectory: resolvedHome)
        let runner = CommandRunner(locator: locator)
        return RefreshCoordinator(
            preferences: UserPreferences(),
            commandRunner: runner,
            ocxClient: OcxCLIClient(runner: runner),
            agyClient: AgyCLIClient(runner: runner),
            codexReader: CodexHistoryReader(homeDirectory: resolvedHome),
            codexRolloutReader: CodexRolloutReader(homeDirectory: resolvedHome, toolLocator: locator),
            claudeReader: ClaudeHistoryReader(homeDirectory: resolvedHome),
            agyHistoryReader: AgyHistoryReader(homeDirectory: resolvedHome),
            agyTokenReader: AgyTokenHistoryReader(homeDirectory: resolvedHome),
            agyAccountDiscovery: AgyAccountDiscovery(homeDirectory: resolvedHome),
            cursorReader: CursorHistoryReader(homeDirectory: resolvedHome),
            cacheStore: SnapshotCacheStore(
                fileURL: URL(fileURLWithPath: resolvedHome)
                    .appendingPathComponent("Library/Caches/com.yuhanwang.quota/snapshot.json", isDirectory: false)
            )
        )
    }
}

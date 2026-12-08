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
            let prefs = PreferencesStore().load()
            let coordinator = RefreshCoordinator(preferences: prefs)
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
                let msg = "编码快照失败: \(error.localizedDescription)\n"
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
}

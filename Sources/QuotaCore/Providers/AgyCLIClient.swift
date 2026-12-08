import Foundation

public protocol AgyDataClient: Sendable {
    func fetchAccounts() async throws -> [QuotaAccount]
}

public struct AgyCLIClient: AgyDataClient {
    private let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    public func fetchAccounts() async throws -> [QuotaAccount] {
        let output = try await runner.run(.agyUsage)
        guard output.exitCode == 0 else {
            let stderrText = String(data: output.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = stderrText.lowercased()
            if lower.contains("not running") || lower.contains("connection refused") || lower.contains("offline") {
                throw SourceError.daemonOffline(tool: "agy")
            }
            let summary = stderrText.isEmpty ? "exit \(output.exitCode)" : TextSanitizer.sanitizeErrorSummary(stderrText)
            throw SourceError.nonZeroExit(code: output.exitCode, summary: summary)
        }
        return try AgyQuotaMapper.map(jsonData: output.stdout, fetchedAt: Date())
    }
}

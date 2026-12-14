import Foundation

public protocol AgyDataClient: Sendable {
    func fetchAccounts() async throws -> [QuotaAccount]
    func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount]
}

public struct AgyCLIClient: AgyDataClient {
    private static let networkUnavailableMarkers: [String] = [
        "no route to host",
        "network is unreachable",
        "network is down",
        "i/o timeout",
        "context deadline exceeded",
        "no such host",
        "connection reset by peer",
        "tls handshake timeout",
        "temporary failure in name resolution",
        "could not resolve host"
    ]

    private let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    public func fetchAccounts() async throws -> [QuotaAccount] {
        let output = try await runner.run(.agyUsage)
        return try Self.mapAccounts(from: output, extraAccount: nil)
    }

    public func fetchAccounts(for extraAccount: AgyExtraAccount) async throws -> [QuotaAccount] {
        let output = try await runner.run(.agyAccountUsage(extraAccount))
        return try Self.mapAccounts(from: output, extraAccount: extraAccount)
    }

    private static func mapAccounts(from output: ProcessOutput, extraAccount: AgyExtraAccount?) throws -> [QuotaAccount] {
        guard output.exitCode == 0 else {
            let stderrText = String(data: output.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = stderrText.lowercased()
            if lower.contains("not running") || lower.contains("connection refused") || lower.contains("offline") {
                throw SourceError.daemonOffline(tool: "agy")
            }
            if Self.networkUnavailableMarkers.contains(where: { lower.contains($0) }) {
                throw SourceError.networkUnavailable
            }
            let summary = stderrText.isEmpty ? "exit \(output.exitCode)" : TextSanitizer.sanitizeErrorSummary(stderrText)
            throw SourceError.nonZeroExit(code: output.exitCode, summary: summary)
        }
        return try AgyQuotaMapper.map(jsonData: output.stdout, fetchedAt: Date(), extraAccount: extraAccount)
    }
}

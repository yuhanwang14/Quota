import Foundation

public protocol OcxDataClient: Sendable {
    func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount]
    func fetchUsage(range: UsageRange, surface: UsageSurface) async throws -> UsageReport
    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport
}

public extension OcxDataClient {
    func fetchUsage(range: UsageRange, surface: UsageSurface, timeZone: TimeZone) async throws -> UsageReport {
        _ = timeZone
        return try await fetchUsage(range: range, surface: surface)
    }
}

public struct OcxCLIClient: OcxDataClient {
    private let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    public func fetchAccounts(refresh: Bool) async throws -> [QuotaAccount] {
        let output = try await runner.run(.ocxAccountList(refresh: refresh))
        try validateExit(output, tool: "ocx")
        return try OcxQuotaMapper.map(jsonData: output.stdout)
    }

    public func fetchUsage(range: UsageRange, surface: UsageSurface = .all) async throws -> UsageReport {
        try await fetchUsage(range: range, surface: surface, timeZone: .current)
    }

    public func fetchUsage(range: UsageRange, surface: UsageSurface = .all, timeZone: TimeZone) async throws -> UsageReport {
        let output = try await runner.run(.ocxUsage(range: range, surface: surface))
        try validateExit(output, tool: "ocx")
        return try OcxUsageMapper.map(jsonData: output.stdout, expectedRange: range, expectedSurface: surface, timeZone: timeZone)
    }

    private func validateExit(_ output: ProcessOutput, tool: String) throws {
        guard output.exitCode == 0 else {
            let stderrText = String(data: output.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = stderrText.lowercased()
            if lower.contains("econnrefused")
                || lower.contains("connection refused")
                || lower.contains("not running")
                || lower.contains("offline")
                || lower.contains("unable to connect") {
                throw SourceError.daemonOffline(tool: tool)
            }
            if SourceError.isNetworkFailure(stderrText) {
                throw SourceError.networkUnavailable
            }
            let summary = stderrText.isEmpty ? "exit \(output.exitCode)" : TextSanitizer.sanitizeErrorSummary(stderrText)
            throw SourceError.nonZeroExit(code: output.exitCode, summary: summary)
        }
    }
}

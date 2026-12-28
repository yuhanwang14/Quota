import Foundation
import Testing
@testable import QuotaCore

@Suite("Splash checkpoint time zones")
struct SplashCheckpointTimeZoneTests {
    enum ReadPath: CaseIterable, Sendable {
        case memory, disk, append, legacy
    }

    @Test(arguments: ReadPath.allCases)
    func equalWinterOffsetsDoNotValidateSummerDates(_ path: ReadPath) async throws {
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = try installFixture(home: home)
        let cache = home.appendingPathComponent("cache")
        let reader = LocalModelUsageReader(home: home, cacheDirectory: cache)
        let london = try #require(TimeZone(identifier: "Europe/London"))
        let accra = try #require(TimeZone(identifier: "Africa/Accra"))
        let winter = try #require(TimestampNormalizer.date(fromISO8601: "2024-12-01T10:00:00Z"))
        let first = try #require(await reader.read(timeZone: london))
        #expect(first.days["2024-07-02"]?.requests == 1)
        #expect(london.secondsFromGMT(for: first.updatedAt) != accra.secondsFromGMT(for: first.updatedAt))
        #expect(london.secondsFromGMT(for: winter) == accra.secondsFromGMT(for: winter))

        try appendNoise(to: file, modified: winter)
        let cached = try #require(await reader.read(timeZone: london))
        #expect(cached.days == first.days)
        #expect(cached.updatedAt == winter)
        let restarted = LocalModelUsageReader(home: home, cacheDirectory: cache)
        #expect(await restarted.read(timeZone: london) == cached)

        if path == .legacy {
            let checkpoint = cache.appendingPathComponent("local-model-history-v1.json")
            let bytes = try Data(contentsOf: checkpoint)
            var object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            object.removeValue(forKey: "timeZoneIdentifier")
            try JSONSerialization.data(withJSONObject: object).write(to: checkpoint)
        }
        if path == .append {
            try appendNoise(to: file, modified: winter.addingTimeInterval(60))
        }
        let next = path == .memory ? reader : LocalModelUsageReader(home: home, cacheDirectory: cache)
        let rebuilt = try #require(await next.read(timeZone: accra))
        let cold = LocalModelUsageReader(home: home, cacheDirectory: home.appendingPathComponent("cold"))
        #expect(await cold.read(timeZone: accra) == rebuilt)
        #expect(rebuilt.days.isEmpty)
        #expect(rebuilt.unassigned.requests == 1)
        #expect(rebuilt.unassigned.inputTokens == 100)
    }

    private func installFixture(home: URL) throws -> URL {
        let root = home.appendingPathComponent("Library/Application Support/Qwen4-Local")
        for subdirectory in ["bin", "models/unbound", "logs"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(subdirectory), withIntermediateDirectories: true
            )
        }
        let selection = #"{"api_model":"local/Qwen4-35B-A3B-Unbound"}"#
        try Data(selection.utf8).write(to: root.appendingPathComponent("bin/selected.json"))
        let binary = root.appendingPathComponent("bin/splash")
        try Data([0]).write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        for name in LocalModelUsageReader.shards {
            try Data([1]).write(to: root.appendingPathComponent("models/unbound/\(name)"))
        }
        let file = root.appendingPathComponent("logs/api-service.log")
        let line = "00:30:00 Done · request 1 · input 100 · cached 20 · output 10\n"
        try Data(line.utf8).write(to: file)
        let start = try #require(TimestampNormalizer.date(fromISO8601: "2024-07-01T23:20:00Z"))
        try FileManager.default.setAttributes([.creationDate: start], ofItemAtPath: file.path)
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(1200)], ofItemAtPath: file.path)
        return file
    }

    private func appendNoise(to file: URL, modified: Date) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("noise\n".utf8))
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }
}

import Darwin
import Foundation

struct ClaudeActivityReader {
    enum Source: CaseIterable {
        case history
        case memory
    }

    private struct Cache {
        let files: [ClientFiles.Fingerprint]
        let timeZone: TimeZone
        let dates: Set<String>
    }

    private struct HistoryEntry: Decodable {
        let timestamp: Int64
    }

    private var cache: [Source: Cache] = [:]

    mutating func read(home: String, timeZone: TimeZone) -> Set<String> {
        var days = Set<String>()
        for source in Source.allCases {
            guard !Task.isCancelled else { break }
            let files = ClientFiles(home: home, activitySource: source)
            let stamps = files.files.map(\.stamp)
            guard !files.incomplete, !stamps.isEmpty else {
                cache.removeValue(forKey: source)
                continue
            }
            if cache[source]?.files != stamps || cache[source]?.timeZone != timeZone {
                let dates = switch source {
                case .history: Self.historyDates(files, timeZone: timeZone)
                case .memory: Self.memoryDates(files, timeZone: timeZone)
                }
                cache[source] = dates.map { Cache(files: stamps, timeZone: timeZone, dates: $0) }
            }
            if let dates = cache[source]?.dates { days.formUnion(dates) }
        }
        return days
    }

    private static func day(_ milliseconds: Int64, timeZone: TimeZone) -> String? {
        ClientFiles.day(Date(timeIntervalSince1970: Double(milliseconds) / 1000), zone: timeZone)
    }

    private static func historyDates(_ files: ClientFiles, timeZone: TimeZone) -> Set<String>? {
        guard let file = files.files.first, file.stamp.size > 0, file.stamp.size <= 32 * 1_024 * 1_024 else { return nil }
        let decoder = JSONDecoder()
        var dates = Set<String>()
        let good = files.forEachFile { data, _ in
            _ = ClientFiles.lines(in: data) { line in
                guard let entry = try? decoder.decode(HistoryEntry.self, from: line),
                      let date = day(entry.timestamp, timeZone: timeZone) else { return }
                dates.insert(date)
            }
        }
        return good && !Task.isCancelled ? dates : nil
    }

    private static func memoryDates(_ files: ClientFiles, timeZone: TimeZone) -> Set<String>? {
        guard let file = files.files.first,
              let dir = try? LocalFileGuard.openVerifiedDirectory(basePath: files.home, relativeComponents: file.folders).get()
        else { return nil }
        defer { Darwin.close(dir.fd) }
        return try? ReadOnlySQLite.withConnection(
            atPath: dir.canonicalPath + "/" + file.name, expectedContainmentDirectory: dir.canonicalPath
        ) { db -> Set<String>? in
            guard try db.tableExists("user_prompts") else { return nil }
            var dates = Set<String>()
            var rows = 0
            let query = """
                SELECT CASE WHEN typeof(created_at_epoch) = 'integer' THEN created_at_epoch END
                FROM user_prompts LIMIT 300001
                """
            try db.forEachRow(query) { row in
                if Task.isCancelled { throw CancellationError() }
                rows += 1
                guard let timestamp = row.int64(at: 0),
                      let date = day(timestamp, timeZone: timeZone) else { return }
                dates.insert(date)
            }
            return rows <= 300_000 ? dates : nil
        }
    }
}

import Darwin
import Foundation
import QuotaShared

enum ClientDatabaseUsage {
    static func read(_ files: ClientFiles, source: DataSourceKind, timeZone: TimeZone) -> ClientLedger {
        guard let file = files.files.first,
              let dir = try? LocalFileGuard.openVerifiedDirectory(basePath: files.home, relativeComponents: file.folders).get()
        else { return ClientLedger() }
        defer { Darwin.close(dir.fd) }
        do {
            return try ReadOnlySQLite.withConnection(
                atPath: dir.canonicalPath + "/" + file.name, expectedContainmentDirectory: dir.canonicalPath
            ) { db in
                let sql = try source == .openCode ? openCodeQuery(db) : ccSwitchQuery(db)
                guard let sql else { return ClientLedger(incomplete: true) }
                var ledger = ClientLedger()
                var rows = 0
                try db.forEachRow(sql) { row in
                    if Task.isCancelled { throw CancellationError() }
                    rows += 1
                    guard rows <= 300_000 else { ledger.incomplete = true; return }
                    guard let timestamp = TimestampNormalizer.date(fromNumericInt: row.int64(at: 0)),
                          let date = ClientFiles.day(timestamp, zone: timeZone),
                          let model = row.text(at: 1), let input = row.int64(at: 2),
                          let output = row.int64(at: 3), input >= 0, output >= 0 else { return }
                    let read = row.int64(at: 4) ?? 0
                    let write = row.int64(at: 5) ?? 0
                    let client = row.text(at: 6)?.lowercased() ?? ""
                    let origin: DataSourceKind?
                    var fresh = input
                    if source == .ccSwitch {
                        origin = DataSourceKind.client(named: client)
                        if ["codex", "gemini", "grokbuild", "agy"].contains(client) {
                            let semantics = row.int64(at: 7) ?? 0
                            let included = semantics == 1 ? SaturatingMath.add(read, write) : read
                            if (semantics == 0 || semantics == 1) && included >= 0 && input >= included {
                                fresh = input - included
                            }
                        }
                    } else {
                        origin = switch client {
                        case "opencodex", "ocx": .ocx
                        case "cc-switch", "ccswitch": .ccSwitch
                        case "splash", "qwen-local": .splash
                        default: nil
                        }
                    }
                    ledger.record(
                        model: model, day: date,
                        counts: PricedTokenCounts(uncachedInput: fresh, cacheRead: read, cacheWrite: write, output: output),
                        origin: origin, billing: source == .openCode ? ModelPriceCatalog.billing(provider: client) : .standard,
                        hasCache: !row.isNull(at: 4),
                        archiveTimestamp: origin == .claude || origin == .claudeDesktop ? timestamp : nil
                    )
                }
                return ledger
            }
        } catch {
            return ClientLedger(incomplete: true)
        }
    }

    private static func openCodeQuery(_ db: SQLiteReadDatabase) throws -> String? {
        let columns = try db.tableColumns("message")
        guard columns.isSuperset(of: ["data", "time_created"]) else { return nil }
        return """
            SELECT time_created, substr(json_extract(data, '$.modelID'), 1, 181),
                   json_extract(data, '$.tokens.input'), json_extract(data, '$.tokens.output'),
                   json_extract(data, '$.tokens.cache.read'), json_extract(data, '$.tokens.cache.write'),
                   substr(json_extract(data, '$.providerID'), 1, 64), 2
              FROM message
             WHERE CASE WHEN length(CAST(data AS BLOB)) <= 4194304 AND json_valid(data)
                        THEN json_extract(data, '$.role') = 'assistant'
                         AND json_type(data, '$.tokens.input') = 'integer'
                         AND json_type(data, '$.tokens.output') = 'integer'
                        ELSE 0 END
             ORDER BY time_created DESC LIMIT 300001
            """
    }

    private static func ccSwitchQuery(_ db: SQLiteReadDatabase) throws -> String? {
        let columns = try db.tableColumns("proxy_request_logs")
        guard columns.isSuperset(of: [
            "created_at", "model", "input_tokens", "output_tokens", "cache_read_tokens",
            "cache_creation_tokens", "app_type", "status_code", "data_source"
        ]) else { return nil }
        let semantics = columns.contains("input_token_semantics") ? "input_token_semantics" : "0"
        return """
            SELECT created_at, substr(model, 1, 181), input_tokens, output_tokens,
                   cache_read_tokens, cache_creation_tokens, substr(app_type, 1, 64), \(semantics)
              FROM proxy_request_logs
             WHERE data_source = 'proxy' AND status_code BETWEEN 200 AND 299
               AND typeof(input_tokens) = 'integer' AND typeof(output_tokens) = 'integer'
             ORDER BY created_at DESC LIMIT 300001
            """
    }
}

import Foundation
import QuotaShared

enum AssistantUsage {
    private struct Line: Decodable {
        let type: String?
        let timestamp: String?
        let entrypoint: String?
        let requestId: String?
        let id: String?
        let message: Message?
    }

    private struct Message: Decodable {
        let role: String?
        let model: String?
        let provider: String?
        let id: String?
        let usage: Usage?
    }

    private struct Usage: Decodable {
        let input_tokens: Int64?
        let output_tokens: Int64?
        let cache_read_input_tokens: Int64?
        let cache_creation_input_tokens: Int64?
        let input: Int64?
        let output: Int64?
        let cacheRead: Int64?
        let cacheWrite: Int64?
    }

    private struct Completion {
        let source: DataSourceKind
        let model: String
        let date: String
        let timestamp: Date
        let counts: PricedTokenCounts
        let hasCache: Bool
        let origin: DataSourceKind?
        let billing: ModelPriceCatalog.Billing

        var total: Int64 { SaturatingMath.add(counts.promptTokens, counts.output) }
    }

    static func read(
        _ files: ClientFiles, group: DataSourceKind, enabled: Set<DataSourceKind>, timeZone: TimeZone
    ) -> [DataSourceKind: ClientLedger] {
        let decoder = JSONDecoder()
        var records: [Completion] = []
        var lookup: [String: Int] = [:]
        var incomplete = false
        let isPi = group == .pi
        let done = files.forEachFile { data, _ in
            let valid = ClientFiles.lines(in: data) { line in
                guard records.count < 200_000, lookup.count < 450_000 else { incomplete = true; return }
                guard let raw = try? decoder.decode(Line.self, from: line),
                      raw.type == (isPi ? "message" : "assistant"),
                      let message = raw.message, message.role == "assistant" || (!isPi && message.role == nil),
                      let model = message.model, model.utf8.count <= 180, model != "<synthetic>",
                      let usage = message.usage,
                      let date = TimestampNormalizer.date(fromISO8601: raw.timestamp),
                      let day = ClientFiles.day(date, zone: timeZone) else { return }
                let source: DataSourceKind = isPi ? .pi : (raw.entrypoint == "claude-desktop" ? .claudeDesktop : .claude)
                guard enabled.contains(source) else { return }
                let input = isPi ? usage.input : usage.input_tokens
                let output = isPi ? usage.output : usage.output_tokens
                let read = isPi ? usage.cacheRead : usage.cache_read_input_tokens
                let write = isPi ? usage.cacheWrite : usage.cache_creation_input_tokens
                guard let input, let output, input >= 0, output >= 0, (read ?? 0) >= 0, (write ?? 0) >= 0 else { return }
                let provider = message.provider?.lowercased()
                let origin: DataSourceKind? = switch provider {
                case "opencodex", "ocx": .ocx
                case "cc-switch", "ccswitch": .ccSwitch
                case "splash", "qwen-local": .splash
                default: nil
                }
                let event = Completion(
                    source: source, model: model, date: day, timestamp: date,
                    counts: PricedTokenCounts(uncachedInput: input, cacheRead: read ?? 0, cacheWrite: write ?? 0, output: output),
                    hasCache: read != nil, origin: origin, billing: ModelPriceCatalog.billing(provider: provider)
                )
                guard event.total > 0 else { return }
                var ids: [String] = []
                if !isPi, let key = validID(raw.requestId) { ids.append("r" + key) }
                if let key = validID(isPi ? raw.id : message.id) {
                    ids.append(isPi ? "p" + (raw.timestamp ?? "") + key : "m" + key)
                }
                guard !ids.isEmpty else { incomplete = true; return }
                if let index = ids.lazy.compactMap({ lookup[$0] }).first {
                    if records[index].total < event.total { records[index] = event }
                    for key in ids { lookup[key] = index }
                } else {
                    for key in ids { lookup[key] = records.count }
                    records.append(event)
                }
            }
            if !valid { incomplete = true }
        }
        var ledgers = Dictionary(uniqueKeysWithValues: enabled.map { ($0, ClientLedger(incomplete: incomplete || !done)) })
        for record in records {
            if Task.isCancelled { return [:] }
            ledgers[record.source]?.record(
                model: record.model, day: record.date, counts: record.counts,
                origin: record.origin, billing: record.billing, hasCache: record.hasCache,
                archiveTimestamp: isPi ? nil : record.timestamp
            )
        }
        return ledgers
    }

    private static func validID(_ id: String?) -> String? {
        guard let id, !id.isEmpty, id.utf8.count <= 160 else { return nil }
        return id
    }
}

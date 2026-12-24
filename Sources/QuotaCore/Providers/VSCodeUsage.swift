import Foundation
import QuotaShared

enum VSCodeUsage {
    private struct Model: Decodable {
        let model: String
        let inputTokens: Int64
        let cachedTokens: Int64?
        let outputTokens: Int64
    }

    private struct Request: Decodable {
        var requestId: String?
        var timestamp: Int64?
        var modelTotals: [Model]?
    }

    private struct Session: Decodable {
        let requests: [Request]?
    }

    private struct PathPart: Decodable {
        let name: String?
        let index: Int?

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            name = try? value.decode(String.self)
            index = try? value.decode(Int.self)
        }
    }

    private enum Operation: Decodable {
        case replace([Request])
        case append([Request], Int?)
        case request(Int, Request)
        case totals(Int, [Model]?)
        case timestamp(Int, Int64?)
        case skip

        enum CodingKeys: CodingKey { case kind, k, v, i }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decode(Int.self, forKey: .kind)
            if kind == 0 {
                self = .replace(try c.decode(Session.self, forKey: .v).requests ?? [])
                return
            }
            let path = try c.decode([PathPart].self, forKey: .k)
            guard path.first?.name == "requests" else { self = .skip; return }
            if path.count == 1 {
                let values = try c.decodeIfPresent([Request].self, forKey: .v) ?? []
                self = kind == 2 ? .append(values, try c.decodeIfPresent(Int.self, forKey: .i)) : .replace(values)
                return
            }
            guard let index = path[1].index else { self = .skip; return }
            if path.count == 2 {
                self = .request(index, try c.decodeIfPresent(Request.self, forKey: .v) ?? Request())
            } else if path.count == 3, path[2].name == "modelTotals" {
                self = .totals(index, try c.decodeIfPresent([Model].self, forKey: .v))
            } else if path.count == 3, path[2].name == "timestamp" {
                self = .timestamp(index, try c.decodeIfPresent(Int64.self, forKey: .v))
            } else {
                self = .skip
            }
        }

        func apply(to requests: inout [Request]) {
            switch self {
            case .replace(let values): requests = values
            case .append(let values, let start):
                if let start, (0...requests.count).contains(start) { requests.removeSubrange(start...) }
                requests.append(contentsOf: values)
            case .request(let index, let item) where requests.indices.contains(index): requests[index] = item
            case .totals(let index, let totals) where requests.indices.contains(index): requests[index].modelTotals = totals
            case .timestamp(let index, let value) where requests.indices.contains(index): requests[index].timestamp = value
            default: break
            }
        }
    }

    static func read(_ files: ClientFiles, timeZone: TimeZone) -> ClientLedger {
        var ledger = ClientLedger()
        let decoder = JSONDecoder()
        var seen: Set<String> = []
        let done = files.forEachFile { data, log in
            var records: [Request] = []
            if log {
                var valid = true
                let whole = ClientFiles.lines(in: data) { line in
                    guard valid, let op = try? decoder.decode(Operation.self, from: line) else { valid = false; return }
                    op.apply(to: &records)
                    if records.count > 30_000 { valid = false }
                }
                guard whole, valid else { ledger.incomplete = true; return }
            } else if let saved = try? decoder.decode(Session.self, from: data) {
                records = saved.requests ?? []
            } else {
                ledger.incomplete = true
                return
            }
            for item in records {
                guard seen.count < 150_000, !Task.isCancelled else { ledger.incomplete = true; return }
                guard let totals = item.modelTotals, !totals.isEmpty, totals.count <= 128,
                      let id = item.requestId, !id.isEmpty, id.utf8.count <= 160,
                      let date = ClientFiles.date(item.timestamp, zone: timeZone),
                      seen.insert(id).inserted else { continue }
                for model in totals {
                    let read = model.cachedTokens ?? 0
                    guard read >= 0, read <= model.inputTokens else { continue }
                    ledger.record(
                        model: model.model, day: date,
                        counts: PricedTokenCounts(
                            uncachedInput: model.inputTokens - read, cacheRead: read, output: model.outputTokens
                        ), hasCache: model.cachedTokens != nil, hasRequest: false
                    )
                }
            }
        }
        if !done { ledger.incomplete = true }
        return ledger
    }
}

import Foundation

public enum ExchangeRateReference: Codable, Hashable, Sendable {
    case unavailable
    case published(Date)

    init(_ rates: ExchangeRates?) {
        if let rates, let day = TimestampNormalizer.startOfDay(dateString: rates.referenceDay, timeZone: .gmt) {
            self = .published(day)
        } else {
            self = .unavailable
        }
    }
}

public struct ExchangeRates: Codable, Equatable, Sendable {
    public let referenceDay: String
    private let perEuro: [String: Double]

    init?(referenceDay: String, perEuro: [String: Double]) {
        guard let day = TimestampNormalizer.startOfDay(dateString: referenceDay, timeZone: .gmt),
              TimestampNormalizer.utcDayString(from: day) == referenceDay,
              perEuro["EUR"] == nil, perEuro["USD"] != nil, perEuro.count <= 180,
              perEuro.allSatisfy({ code, rate in
                  code.utf8.count == 3 && code.utf8.allSatisfy { (65...90).contains($0) }
                      && rate.isFinite && (0.0001...10_000_000).contains(rate)
              }) else { return nil }
        self.referenceDay = referenceDay
        self.perEuro = perEuro
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let day = try values.decode(String.self, forKey: .referenceDay)
        let table = try values.decode([String: Double].self, forKey: .perEuro)
        guard let rates = Self(referenceDay: day, perEuro: table) else {
            throw DecodingError.dataCorruptedError(forKey: .perEuro, in: values, debugDescription: "Invalid reference rates")
        }
        self = rates
    }

    public func dollarsPerUnit(_ currency: String) -> Double? {
        if currency == "USD" { return 1 }
        guard let dollars = perEuro["USD"] else { return nil }
        if currency == "EUR" { return dollars }
        guard let units = perEuro[currency] else { return nil }
        return dollars / units
    }

    func usable(at now: Date) -> Bool {
        guard let day = TimestampNormalizer.startOfDay(dateString: referenceDay, timeZone: .gmt) else { return false }
        return (0..<(8.0 * 86_400)).contains(now.timeIntervalSince(day))
    }

    static func parse(_ data: Data) -> Self? {
        guard data.count <= ExchangeRateClient.byteLimit,
              let xml = String(data: data, encoding: .utf8), !xml.contains("<!"), !xml.utf8.contains(0) else { return nil }
        let reader = ReferenceRateParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse(), let day = reader.day else { return nil }
        return Self(referenceDay: day, perEuro: reader.rates)
    }
}

private final class ReferenceRateParser: NSObject, XMLParserDelegate {
    var day: String?
    var rates: [String: Double] = [:]
    private var depth = 0

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        guard element == "Cube" else { return }
        depth += 1
        switch depth {
        case 1 where attributes.isEmpty:
            break
        case 2 where day == nil && attributes.count == 1 && attributes["time"] != nil:
            day = attributes["time"]
        case 3:
            guard attributes.count == 2, let code = attributes["currency"], rates[code] == nil,
                  let text = attributes["rate"], let rate = Double(text) else {
                parser.abortParsing()
                return
            }
            rates[code] = rate
        default:
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if element == "Cube" { depth -= 1 }
    }
}

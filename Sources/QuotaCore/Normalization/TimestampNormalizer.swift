import Foundation

public enum TimestampNormalizer {
    public static let millisecondThreshold: Double = 100_000_000_000

    public static func date(fromNumeric value: Double?) -> Date? {
        guard let value, value.isFinite, value > 0 else { return nil }
        let seconds = value >= millisecondThreshold ? (value / 1000.0) : value
        return Date(timeIntervalSince1970: seconds)
    }

    public static func date(fromNumericInt value: Int64?) -> Date? {
        guard let value else { return nil }
        return date(fromNumeric: Double(value))
    }

    public struct ParsedTimestamp: Equatable, Sendable {
        public let date: Date?
        public let isZeroYear: Bool

        public init(date: Date?, isZeroYear: Bool) {
            self.date = date
            self.isZeroYear = isZeroYear
        }
    }

    public static func parseTimestamp(_ raw: String?) -> ParsedTimestamp {
        guard let raw else { return ParsedTimestamp(date: nil, isZeroYear: false) }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return ParsedTimestamp(date: nil, isZeroYear: false) }

        guard s.count >= 10 else { return ParsedTimestamp(date: nil, isZeroYear: false) }
        let bytes = Array(s.utf8)

        guard let year = parseDigits(bytes, start: 0, length: 4),
              bytes.count >= 10,
              bytes[4] == UInt8(ascii: "-"),
              let month = parseDigits(bytes, start: 5, length: 2),
              bytes[7] == UInt8(ascii: "-"),
              let day = parseDigits(bytes, start: 8, length: 2)
        else {
            return ParsedTimestamp(date: nil, isZeroYear: false)
        }

        if year <= 1 {
            return ParsedTimestamp(date: nil, isZeroYear: true)
        }

        var hour = 0
        var minute = 0
        var second = 0
        var nanosecond = 0
        var offsetSeconds = 0

        if bytes.count > 10 {
            let sep = bytes[10]
            guard sep == UInt8(ascii: "T") || sep == UInt8(ascii: "t") || sep == UInt8(ascii: " ") else {
                return ParsedTimestamp(date: nil, isZeroYear: false)
            }
            guard bytes.count >= 19,
                  let h = parseDigits(bytes, start: 11, length: 2),
                  bytes[13] == UInt8(ascii: ":"),
                  let m = parseDigits(bytes, start: 14, length: 2),
                  bytes[16] == UInt8(ascii: ":"),
                  let sec = parseDigits(bytes, start: 17, length: 2)
            else {
                return ParsedTimestamp(date: nil, isZeroYear: false)
            }
            hour = h
            minute = m
            second = sec

            var idx = 19
            if idx < bytes.count && bytes[idx] == UInt8(ascii: ".") {
                idx += 1
                var fracValue = 0
                var fracDigits = 0
                while idx < bytes.count && bytes[idx] >= UInt8(ascii: "0") && bytes[idx] <= UInt8(ascii: "9") {
                    if fracDigits < 9 {
                        fracValue = fracValue * 10 + Int(bytes[idx] - UInt8(ascii: "0"))
                        fracDigits += 1
                    }
                    idx += 1
                }
                while fracDigits < 9 {
                    fracValue *= 10
                    fracDigits += 1
                }
                nanosecond = fracValue
            }

            if idx < bytes.count {
                let tzByte = bytes[idx]
                if tzByte == UInt8(ascii: "Z") || tzByte == UInt8(ascii: "z") {
                    offsetSeconds = 0
                } else if tzByte == UInt8(ascii: "+") || tzByte == UInt8(ascii: "-") {
                    let sign = tzByte == UInt8(ascii: "-") ? -1 : 1
                    idx += 1
                    guard let tzHour = parseDigits(bytes, start: idx, length: 2) else {
                        return ParsedTimestamp(date: nil, isZeroYear: false)
                    }
                    idx += 2
                    var tzMin = 0
                    if idx < bytes.count {
                        if bytes[idx] == UInt8(ascii: ":") {
                            idx += 1
                        }
                        if idx + 2 <= bytes.count, let m = parseDigits(bytes, start: idx, length: 2) {
                            tzMin = m
                        }
                    }
                    offsetSeconds = sign * (tzHour * 3600 + tzMin * 60)
                }
            }
        }

        guard (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second)
        else {
            return ParsedTimestamp(date: nil, isZeroYear: false)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? TimeZone(secondsFromGMT: 0)!
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        components.nanosecond = nanosecond
        guard components.isValidDate(in: calendar) else {
            return ParsedTimestamp(date: nil, isZeroYear: false)
        }
        return ParsedTimestamp(date: calendar.date(from: components), isZeroYear: false)
    }

    public static func date(fromISO8601 raw: String?) -> Date? {
        let parsed = parseTimestamp(raw)
        return parsed.isZeroYear ? nil : parsed.date
    }

    public static func startOfDay(dateString: String, timeZone: TimeZone = .current) -> Date? {
        let bytes = Array(dateString.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        guard bytes.count == 10,
              let year = parseDigits(bytes, start: 0, length: 4),
              bytes[4] == UInt8(ascii: "-"),
              let month = parseDigits(bytes, start: 5, length: 2),
              bytes[7] == UInt8(ascii: "-"),
              let day = parseDigits(bytes, start: 8, length: 2)
        else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 0
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }

    public static func utcDayString(from date: Date) -> String {
        dayString(from: date, timeZone: TimeZone(secondsFromGMT: 0)!)
    }

    public static func dayString(from date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    private static func parseDigits(_ bytes: [UInt8], start: Int, length: Int) -> Int? {
        guard start + length <= bytes.count else { return nil }
        var result = 0
        for i in start..<(start + length) {
            let b = bytes[i]
            guard b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9") else { return nil }
            result = result * 10 + Int(b - UInt8(ascii: "0"))
        }
        return result
    }
}

public struct FlexibleTimestamp: Decodable, Sendable, Equatable {
    public let date: Date?

    public init(date: Date?) {
        self.date = date
    }

    public init(from decoder: Decoder) {
        guard let container = try? decoder.singleValueContainer() else {
            self.date = nil
            return
        }
        if container.decodeNil() {
            self.date = nil
        } else if let num = try? container.decode(Double.self) {
            self.date = TimestampNormalizer.date(fromNumeric: num)
        } else if let str = try? container.decode(String.self) {
            self.date = TimestampNormalizer.date(fromISO8601: str)
        } else {
            self.date = nil
        }
    }
}

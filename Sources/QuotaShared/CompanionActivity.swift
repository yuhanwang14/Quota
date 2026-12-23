import Foundation

public struct CompanionActivity: Sendable {
    public struct Bucket: Identifiable, Sendable {
        public let date: Date
        public var id: Date { date }
        public fileprivate(set) var total: Int64 = 0
        public fileprivate(set) var hasReading = false
        public fileprivate(set) var families: [CompanionModelFamily: Int64] = [:]
        public fileprivate(set) var average: Double?

        mutating func include(_ other: Bucket) {
            hasReading = hasReading || other.hasReading
            total = SaturatingMath.add(total, other.total)
            for (family, count) in other.families {
                families[family] = SaturatingMath.add(families[family, default: 0], count)
            }
        }
    }

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        return calendar
    }()

    public let days: [Bucket]
    public let weeks: [Bucket]

    static func day(for date: Date, timeZone: TimeZone) -> Date {
        var local = Self.calendar
        local.timeZone = timeZone
        let components = local.dateComponents([.year, .month, .day], from: date)
        return Self.calendar.date(from: components) ?? Self.calendar.startOfDay(for: date)
    }

    public init(points: [CompanionDailyPoint], range: CompanionUsageRange, asOf: Date, timeZone: TimeZone) {
        let anchor = Self.day(for: asOf, timeZone: timeZone)
        let span = switch range {
        case .all: CompanionSnapshotCodec.maximumDailyPoints
        case .thirtyDays: 30
        case .sevenDays: 7
        case .today: 1
        }
        let first = Self.calendar.date(byAdding: .day, value: 1 - span, to: anchor) ?? anchor
        var byDay: [Date: Bucket] = [:]
        let format = Date.ISO8601FormatStyle().year().month().day()
        for point in points {
            guard let date = try? Date(point.date, strategy: format),
                  date >= first, date <= anchor else { continue }
            var families = point.measuredFamilies
            let known = families.values.reduce(Int64(0)) { SaturatingMath.add($0, $1) }
            let other = max(point.otherTokens, SaturatingMath.clampedSub(point.totalTokens, known))
            families[.other] = other
            let bucket = Bucket(date: date, total: SaturatingMath.add(known, other), hasReading: true, families: families)
            byDay[date, default: Bucket(date: date)].include(bucket)
        }
        let start = range == .all ? (byDay.keys.min() ?? anchor) : first
        var daily: [Bucket] = []
        var weekly: [Bucket] = []
        for offset in 0..<span {
            guard let day = Self.calendar.date(byAdding: .day, value: offset, to: start), day <= anchor,
                  let monday = Self.calendar.dateInterval(of: .weekOfYear, for: day)?.start else { break }
            let bucket = byDay[day] ?? Bucket(date: day)
            daily.append(bucket)
            if weekly.last?.date != monday { weekly.append(Bucket(date: monday)) }
            weekly[weekly.count - 1].include(bucket)
        }
        if range == .thirtyDays { Self.average(&daily, count: 7) }
        Self.average(&weekly, count: 4)
        days = daily
        weeks = weekly
    }

    private static func average(_ buckets: inout [Bucket], count: Int) {
        for index in buckets.indices {
            let window = buckets[max(0, index + 1 - count)...index]
            buckets[index].average = window.reduce(0.0) { $0 + Double($1.total) } / Double(window.count)
        }
    }
}

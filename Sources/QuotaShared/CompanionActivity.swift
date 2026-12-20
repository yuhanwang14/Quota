import Foundation

public struct CompanionActivity: Sendable {
    public struct Bucket: Identifiable, Sendable {
        public let date: Date
        public var id: Date { date }
        public fileprivate(set) var total: Int64 = 0
        public fileprivate(set) var families: [CompanionModelFamily: Int64] = [:]
        public fileprivate(set) var average: Double?

        mutating func include(_ other: Bucket) {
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

    public init(points: [CompanionDailyPoint], range: CompanionUsageRange, asOf: Date, timeZone: TimeZone) {
        var local = Self.calendar
        local.timeZone = timeZone
        let components = local.dateComponents([.year, .month, .day], from: asOf)
        let anchor = Self.calendar.date(from: components) ?? Self.calendar.startOfDay(for: asOf)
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
            let claude = max(0, point.claudeTokens)
            let gpt = max(0, point.gptTokens)
            let gemini = max(0, point.geminiTokens)
            let qwen = max(0, point.qwenTokens ?? 0)
            let known = SaturatingMath.add(SaturatingMath.add(claude, gpt, gemini), qwen)
            let other = max(point.otherTokens, SaturatingMath.clampedSub(point.totalTokens, known))
            let bucket = Bucket(
                date: date,
                total: SaturatingMath.add(known, other),
                families: [.claude: claude, .gpt: gpt, .gemini: gemini, .qwen: qwen, .other: other]
            )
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

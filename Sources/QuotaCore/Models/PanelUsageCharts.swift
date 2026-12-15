import CoreGraphics
import Foundation
import QuotaShared

public struct PanelDailyBucket: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let totalTokens: Int64
    public let requests: Int
    public let estimatedCostUsd: Double?

    public init(
        id: String,
        date: Date,
        totalTokens: Int64,
        requests: Int,
        estimatedCostUsd: Double?
    ) {
        self.id = id
        self.date = date
        self.totalTokens = totalTokens
        self.requests = requests
        self.estimatedCostUsd = estimatedCostUsd
    }
}

public struct PanelDailyBarPoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let family: ModelFamily
    public let tokens: Int64

    public init(id: String, date: Date, family: ModelFamily, tokens: Int64) {
        self.id = id
        self.date = date
        self.family = family
        self.tokens = tokens
    }
}

public struct BarTopLabelPoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let totalTokens: Int64
    public let yAnchor: Double

    public init(id: String, date: Date, totalTokens: Int64, yAnchor: Double) {
        self.id = id
        self.date = date
        self.totalTokens = totalTokens
        self.yAnchor = yAnchor
    }
}

public struct PanelWeeklyBucket: Identifiable, Equatable, Sendable {
    public let id: String
    public let weekStart: Date
    public let weekEnd: Date
    public let weekCenter: Date
    public let totalTokens: Int64
    public let requests: Int
    public let estimatedCostUsd: Double?
    public let tokensByFamily: [ModelFamily: Int64]

    public init(
        id: String,
        weekStart: Date,
        weekEnd: Date,
        weekCenter: Date,
        totalTokens: Int64,
        requests: Int,
        estimatedCostUsd: Double?,
        tokensByFamily: [ModelFamily: Int64]
    ) {
        self.id = id
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.weekCenter = weekCenter
        self.totalTokens = totalTokens
        self.requests = requests
        self.estimatedCostUsd = estimatedCostUsd
        self.tokensByFamily = tokensByFamily
    }
}

public struct PanelWeeklyBarPoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let weekCenter: Date
    public let family: ModelFamily
    public let tokens: Int64

    public init(id: String, weekCenter: Date, family: ModelFamily, tokens: Int64) {
        self.id = id
        self.weekCenter = weekCenter
        self.family = family
        self.tokens = tokens
    }
}

public struct PanelMovingAveragePoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let averageTokens: Double

    public init(id: String, date: Date, averageTokens: Double) {
        self.id = id
        self.date = date
        self.averageTokens = averageTokens
    }
}

public struct PanelUsageVisualData: Equatable, Sendable {
    public let dailyBuckets: [PanelDailyBucket]
    public let dailyBarPoints: [PanelDailyBarPoint]
    public let dailyDomainStart: Date?
    public let dailyDomainEnd: Date?
    public let sevenDayAveragePoints: [PanelMovingAveragePoint]
    public let weeklyBuckets: [PanelWeeklyBucket]
    public let weeklyBarPoints: [PanelWeeklyBarPoint]
    public let fourWeekAveragePoints: [PanelMovingAveragePoint]
    public let heatmap: OverviewHeatmapModel
    public let dayByYMD: [String: OverviewDayPoint]

    public init(
        dailyBuckets: [PanelDailyBucket] = [],
        dailyBarPoints: [PanelDailyBarPoint],
        dailyDomainStart: Date?,
        dailyDomainEnd: Date?,
        sevenDayAveragePoints: [PanelMovingAveragePoint],
        weeklyBuckets: [PanelWeeklyBucket],
        weeklyBarPoints: [PanelWeeklyBarPoint],
        fourWeekAveragePoints: [PanelMovingAveragePoint],
        heatmap: OverviewHeatmapModel,
        dayByYMD: [String: OverviewDayPoint]
    ) {
        self.dailyBuckets = dailyBuckets
        self.dailyBarPoints = dailyBarPoints
        self.dailyDomainStart = dailyDomainStart
        self.dailyDomainEnd = dailyDomainEnd
        self.sevenDayAveragePoints = sevenDayAveragePoints
        self.weeklyBuckets = weeklyBuckets
        self.weeklyBarPoints = weeklyBarPoints
        self.fourWeekAveragePoints = fourWeekAveragePoints
        self.heatmap = heatmap
        self.dayByYMD = dayByYMD
    }

    public static func build(
        from report: OverviewReport,
        anchorEndToLatestData: Bool = false,
        includeHeatmap: Bool = true,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> PanelUsageVisualData {
        let dayByYMD = Dictionary(
            report.days.map { ($0.date, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        let dailyResult = buildDailyTrend(
            days: report.days,
            dayByYMD: dayByYMD,
            range: report.range,
            now: now,
            timeZone: timeZone
        )

        let weeklyResult: (buckets: [PanelWeeklyBucket], barPoints: [PanelWeeklyBarPoint], avgPoints: [PanelMovingAveragePoint])
        if report.range == .all {
            weeklyResult = buildWeeklyTrend(
                days: report.days,
                anchorEndToLatestData: anchorEndToLatestData,
                now: now,
                timeZone: timeZone
            )
        } else {
            weeklyResult = ([], [], [])
        }

        let heatmap: OverviewHeatmapModel
        if includeHeatmap && report.range == .all {
            heatmap = buildPanelHeatmap(days: report.days, dayByYMD: dayByYMD, now: now, timeZone: timeZone)
        } else {
            heatmap = OverviewHeatmapModel(weeks: [], monthLabels: [], visibleTotalTokens: 0)
        }

        return PanelUsageVisualData(
            dailyBuckets: dailyResult.buckets,
            dailyBarPoints: dailyResult.barPoints,
            dailyDomainStart: dailyResult.domainStart,
            dailyDomainEnd: dailyResult.domainEnd,
            sevenDayAveragePoints: dailyResult.movingAverage,
            weeklyBuckets: weeklyResult.buckets,
            weeklyBarPoints: weeklyResult.barPoints,
            fourWeekAveragePoints: weeklyResult.avgPoints,
            heatmap: heatmap,
            dayByYMD: dayByYMD
        )
    }

    public static func heatmapCellSize(
        weekCount: Int,
        availableWidth: CGFloat,
        spacing: CGFloat = 1.5,
        minSize: CGFloat = 4,
        maxSize: CGFloat = 14
    ) -> CGFloat {
        let cols = max(1, weekCount)
        let usable = max(0, availableWidth - CGFloat(cols - 1) * spacing)
        let raw = usable / CGFloat(cols)
        let stepped = floor(raw * 100.0) / 100.0
        return min(maxSize, max(minSize, stepped))
    }

    public static func barChartYUpperBound(
        barTotals: [Int64],
        movingAverageValues: [Double] = [],
        headroomFactor: Double = 1.24
    ) -> Double? {
        let maxBar = Double(barTotals.map { max(0, $0) }.max() ?? 0)
        let maxAvg = movingAverageValues.filter(\.isFinite).map { max(0, $0) }.max() ?? 0
        let peak = max(maxBar, maxAvg)
        guard peak > 0 else { return nil }
        return peak * max(1.12, headroomFactor)
    }

    public static func buildBarTopLabels(
        slots: [(id: String, date: Date, totalTokens: Int64)],
        movingAverageValues: [Double] = [],
        yUpperBound: Double?,
        plotHeight: CGFloat
    ) -> [BarTopLabelPoint] {
        guard !slots.isEmpty, let yUpperBound, yUpperBound > 0 else { return [] }
        let labelBandData = yUpperBound * (18.0 / max(48.0, Double(plotHeight)))

        func resolvedAnchor(at index: Int, barValue: Double) -> Double {
            guard !movingAverageValues.isEmpty, index < movingAverageValues.count else {
                return barValue
            }
            let center = max(0, movingAverageValues[index])
            let left = index > 0 ? max(0, movingAverageValues[index - 1]) : center
            let right = index + 1 < movingAverageValues.count ? max(0, movingAverageValues[index + 1]) : center
            let nearLeft = 0.6 * center + 0.4 * left
            let nearRight = 0.6 * center + 0.4 * right
            let localMin = min(center, min(nearLeft, nearRight))
            let localMax = max(center, max(nearLeft, nearRight))
            let bandTop = barValue + labelBandData
            let tolerance = yUpperBound * 0.015
            if localMax >= barValue - tolerance && localMin <= bandTop {
                let lifted = max(barValue, localMax) + yUpperBound * 0.025
                return min(yUpperBound - labelBandData * 0.85, lifted)
            }
            return barValue
        }

        let nonZeroCount = slots.reduce(0) { $0 + ($1.totalTokens > 0 ? 1 : 0) }
        if nonZeroCount <= 14 {
            return slots.enumerated().compactMap { idx, slot in
                guard slot.totalTokens > 0 else { return nil }
                let anchor = resolvedAnchor(at: idx, barValue: Double(slot.totalTokens))
                return BarTopLabelPoint(id: slot.id, date: slot.date, totalTokens: slot.totalTokens, yAnchor: anchor)
            }
        }

        guard let peakEntry = slots.enumerated()
            .filter({ $0.element.totalTokens > 0 })
            .max(by: { lhs, rhs in
                if lhs.element.totalTokens != rhs.element.totalTokens {
                    return lhs.element.totalTokens < rhs.element.totalTokens
                }
                return lhs.offset < rhs.offset
            }) else {
            return []
        }
        let anchor = resolvedAnchor(at: peakEntry.offset, barValue: Double(peakEntry.element.totalTokens))
        return [
            BarTopLabelPoint(
                id: peakEntry.element.id,
                date: peakEntry.element.date,
                totalTokens: peakEntry.element.totalTokens,
                yAnchor: anchor
            )
        ]
    }

    private static func buildDailyTrend(
        days: [OverviewDayPoint],
        dayByYMD: [String: OverviewDayPoint],
        range: UsageRange,
        now: Date,
        timeZone: TimeZone
    ) -> (
        buckets: [PanelDailyBucket],
        barPoints: [PanelDailyBarPoint],
        domainStart: Date?,
        domainEnd: Date?,
        movingAverage: [PanelMovingAveragePoint]
    ) {
        guard range == .sevenDays || range == .thirtyDays else {
            return ([], [], nil, nil, [])
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let todayStart = calendar.startOfDay(for: now)
        let spanDays = (range == .sevenDays) ? 6 : 29
        let startDate = calendar.date(byAdding: .day, value: -spanDays, to: todayStart) ?? todayStart
        let endDate = todayStart

        var buckets: [PanelDailyBucket] = []
        var barPoints: [PanelDailyBarPoint] = []
        var orderedDates: [(ymd: String, date: Date)] = []
        var dailyTotals: [Double] = []

        var cursor = startDate
        while cursor <= endDate {
            if Task.isCancelled { return ([], [], nil, nil, []) }
            let ymd = TimestampNormalizer.dayString(from: cursor, timeZone: timeZone)
            let day = dayByYMD[ymd]
            let dayTotal = max(Int64(0), day?.totalTokens ?? 0)
            buckets.append(PanelDailyBucket(
                id: ymd,
                date: cursor,
                totalTokens: dayTotal,
                requests: max(0, day?.requests ?? 0),
                estimatedCostUsd: day?.estimatedCostUsd
            ))
            orderedDates.append((ymd, cursor))
            dailyTotals.append(Double(dayTotal))

            if let day, day.totalTokens > 0 {
                let familyMap = normalizedFamilyTokens(for: day)
                for family in ModelFamily.allCases {
                    let tok = familyMap[family] ?? 0
                    if tok > 0 {
                        barPoints.append(PanelDailyBarPoint(
                            id: "\(ymd)-\(family.rawValue)",
                            date: cursor,
                            family: family,
                            tokens: tok
                        ))
                    }
                }
            }

            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        if barPoints.isEmpty, !days.isEmpty {
            buckets.removeAll()
            for day in days where day.totalTokens > 0 {
                if Task.isCancelled { return ([], [], nil, nil, []) }
                guard let date = TimestampNormalizer.startOfDay(dateString: day.date, timeZone: timeZone) else { continue }
                buckets.append(PanelDailyBucket(
                    id: day.date,
                    date: date,
                    totalTokens: max(0, day.totalTokens),
                    requests: max(0, day.requests),
                    estimatedCostUsd: day.estimatedCostUsd
                ))
                let familyMap = normalizedFamilyTokens(for: day)
                for family in ModelFamily.allCases {
                    let tok = familyMap[family] ?? 0
                    if tok > 0 {
                        barPoints.append(PanelDailyBarPoint(
                            id: "\(day.date)-\(family.rawValue)",
                            date: date,
                            family: family,
                            tokens: tok
                        ))
                    }
                }
            }
        }

        guard !barPoints.isEmpty else {
            return ([], [], nil, nil, [])
        }

        var movingAverage: [PanelMovingAveragePoint] = []
        if range == .thirtyDays, dailyTotals.contains(where: { $0 > 0 }) {
            for i in orderedDates.indices {
                let lo = max(0, i - 6)
                let slice = dailyTotals[lo...i]
                let sum = slice.reduce(0, +)
                let avg = sum / Double(slice.count)
                movingAverage.append(PanelMovingAveragePoint(
                    id: orderedDates[i].ymd,
                    date: orderedDates[i].date,
                    averageTokens: avg
                ))
            }
        }

        return (buckets, barPoints, startDate, endDate, movingAverage)
    }

    private static func buildWeeklyTrend(
        days: [OverviewDayPoint],
        anchorEndToLatestData: Bool = false,
        now: Date,
        timeZone: TimeZone
    ) -> (
        buckets: [PanelWeeklyBucket],
        barPoints: [PanelWeeklyBarPoint],
        avgPoints: [PanelMovingAveragePoint]
    ) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let parsedDays: [(date: Date, point: OverviewDayPoint)] = days.compactMap { day in
            guard let date = TimestampNormalizer.startOfDay(dateString: day.date, timeZone: timeZone) else {
                return nil
            }
            return (date, day)
        }
        guard !parsedDays.isEmpty else {
            return ([], [], [])
        }

        let positiveDays = parsedDays.filter { $0.point.totalTokens > 0 }
        guard let firstDate = (positiveDays.first ?? parsedDays.first)?.date else {
            return ([], [], [])
        }

        let todayStart = calendar.startOfDay(for: now)
        let latestDataDate = (positiveDays.last ?? parsedDays.last)?.date ?? todayStart
        let firstWeekStart = mondayStartOfWeek(for: firstDate, calendar: calendar)
        let endAnchorDate = anchorEndToLatestData ? latestDataDate : max(todayStart, latestDataDate)
        let lastWeekStart = mondayStartOfWeek(for: endAnchorDate, calendar: calendar)

        struct WeekAccum {
            var totalTokens: Int64 = 0
            var requests: Int = 0
            var estimatedCostUsd: Double?
            var tokensByFamily: [ModelFamily: Int64] = [:]
        }

        var weekMap: [Date: WeekAccum] = [:]
        for entry in parsedDays {
            if Task.isCancelled { return ([], [], []) }
            let weekStart = mondayStartOfWeek(for: entry.date, calendar: calendar)
            guard weekStart >= firstWeekStart else { continue }
            var acc = weekMap[weekStart] ?? WeekAccum()
            acc.requests = SaturatingMath.addInt(acc.requests, max(0, entry.point.requests))
            acc.totalTokens = SaturatingMath.add(acc.totalTokens, max(0, entry.point.totalTokens))
            if let cost = entry.point.estimatedCostUsd, cost.isFinite {
                acc.estimatedCostUsd = (acc.estimatedCostUsd ?? 0) + max(0, cost)
            }
            let familyMap = normalizedFamilyTokens(for: entry.point)
            for (family, tok) in familyMap where tok > 0 {
                acc.tokensByFamily[family] = SaturatingMath.add(acc.tokensByFamily[family] ?? 0, tok)
            }
            weekMap[weekStart] = acc
        }

        var buckets: [PanelWeeklyBucket] = []
        var barPoints: [PanelWeeklyBarPoint] = []
        var cursor = firstWeekStart
        while cursor <= lastWeekStart {
            if Task.isCancelled { return ([], [], []) }
            let weekYMD = TimestampNormalizer.dayString(from: cursor, timeZone: timeZone)
            let weekEnd = calendar.date(byAdding: .day, value: 6, to: cursor) ?? cursor
            let weekCenter = calendar.date(byAdding: .hour, value: 84, to: cursor) ?? cursor
            let acc = weekMap[cursor] ?? WeekAccum()

            buckets.append(PanelWeeklyBucket(
                id: weekYMD,
                weekStart: cursor,
                weekEnd: weekEnd,
                weekCenter: weekCenter,
                totalTokens: acc.totalTokens,
                requests: acc.requests,
                estimatedCostUsd: acc.estimatedCostUsd,
                tokensByFamily: acc.tokensByFamily
            ))

            if acc.totalTokens > 0 {
                for family in ModelFamily.allCases {
                    let tok = acc.tokensByFamily[family] ?? 0
                    if tok > 0 {
                        barPoints.append(PanelWeeklyBarPoint(
                            id: "\(weekYMD)-\(family.rawValue)",
                            weekCenter: weekCenter,
                            family: family,
                            tokens: tok
                        ))
                    }
                }
            }

            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }

        guard !barPoints.isEmpty else {
            return ([], [], [])
        }

        var avgPoints: [PanelMovingAveragePoint] = []
        for i in buckets.indices {
            let lo = max(0, i - 3)
            let slice = buckets[lo...i]
            let sum = slice.reduce(0.0) { $0 + Double($1.totalTokens) }
            let avg = sum / Double(slice.count)
            avgPoints.append(PanelMovingAveragePoint(
                id: buckets[i].id,
                date: buckets[i].weekCenter,
                averageTokens: avg
            ))
        }

        return (buckets, barPoints, avgPoints)
    }

    private static func buildPanelHeatmap(
        days: [OverviewDayPoint],
        dayByYMD: [String: OverviewDayPoint],
        now: Date,
        timeZone: TimeZone
    ) -> OverviewHeatmapModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let todayStart = calendar.startOfDay(for: now)
        let twelveMonthsAgo = calendar.date(byAdding: .month, value: -12, to: todayStart) ?? todayStart

        let firstPositiveDate = days
            .filter { $0.totalTokens > 0 }
            .compactMap { TimestampNormalizer.startOfDay(dateString: $0.date, timeZone: timeZone) }
            .min()
        let firstAnyDate = days
            .compactMap { TimestampNormalizer.startOfDay(dateString: $0.date, timeZone: timeZone) }
            .min()

        let rawFirst = firstPositiveDate ?? firstAnyDate ?? todayStart
        let windowStart = max(twelveMonthsAgo, min(todayStart, rawFirst))

        let gridStart = mondayStartOfWeek(for: windowStart, calendar: calendar)
        let lastWeekStart = mondayStartOfWeek(for: todayStart, calendar: calendar)
        let gridEnd = calendar.date(byAdding: .day, value: 6, to: lastWeekStart) ?? todayStart

        var positiveTokens: [Int64] = []
        var visibleTotalTokens: Int64 = 0
        var scanCursor = gridStart
        while scanCursor <= gridEnd {
            if Task.isCancelled { break }
            if scanCursor >= windowStart && scanCursor <= todayStart {
                let ymd = TimestampNormalizer.dayString(from: scanCursor, timeZone: timeZone)
                if let pt = dayByYMD[ymd], pt.totalTokens > 0 {
                    positiveTokens.append(pt.totalTokens)
                    visibleTotalTokens = SaturatingMath.add(visibleTotalTokens, pt.totalTokens)
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: scanCursor) else { break }
            scanCursor = next
        }

        let thresholds = computeQuartileThresholds(positiveTokens)

        var weeks: [OverviewHeatmapWeek] = []
        var monthLabels: [OverviewHeatmapMonthLabel] = []
        var lastMonthKey: String?

        var weekCursor = gridStart
        var colIndex = 0
        while weekCursor <= gridEnd {
            if Task.isCancelled { break }
            var cells: [OverviewHeatmapCell] = []
            var firstInWindowMonth: (month: Int, key: String)?

            for rowIndex in 0..<7 {
                let cellDate = calendar.date(byAdding: .day, value: rowIndex, to: weekCursor) ?? weekCursor
                let inWindow = (cellDate >= windowStart && cellDate <= todayStart)
                let ymd = TimestampNormalizer.dayString(from: cellDate, timeZone: timeZone)
                let point = inWindow ? dayByYMD[ymd] : nil
                let tokens = point?.totalTokens ?? 0
                let level = inWindow ? intensityLevel(for: tokens, thresholds: thresholds) : 0

                if inWindow {
                    let comps = calendar.dateComponents([.year, .month, .day], from: cellDate)
                    if let m = comps.month, let y = comps.year {
                        let key = "\(y)-\(m)"
                        if comps.day == 1 || firstInWindowMonth == nil {
                            firstInWindowMonth = (m, key)
                        }
                    }
                }

                cells.append(OverviewHeatmapCell(
                    id: "\(colIndex)-\(rowIndex)-\(ymd)",
                    date: ymd,
                    inWindow: inWindow,
                    level: level,
                    dayPoint: point
                ))
            }

            if let info = firstInWindowMonth, info.key != lastMonthKey {
                lastMonthKey = info.key
                monthLabels.append(OverviewHeatmapMonthLabel(
                    id: "\(colIndex)-\(info.key)",
                    columnIndex: colIndex,
                    month: info.month
                ))
            }

            weeks.append(OverviewHeatmapWeek(id: colIndex, cells: cells))
            colIndex += 1
            guard let nextWeek = calendar.date(byAdding: .day, value: 7, to: weekCursor) else { break }
            weekCursor = nextWeek
        }

        return OverviewHeatmapModel(
            weeks: weeks,
            monthLabels: monthLabels,
            visibleTotalTokens: visibleTotalTokens
        )
    }

    private static func normalizedFamilyTokens(for day: OverviewDayPoint) -> [ModelFamily: Int64] {
        var map = day.tokensByFamily
        let familySum = map.values.reduce(Int64(0)) { SaturatingMath.add($0, max(0, $1)) }
        if day.totalTokens > familySum {
            map[.other] = SaturatingMath.add(map[.other] ?? 0, SaturatingMath.clampedSub(day.totalTokens, familySum))
        }
        return map
    }

    private static func mondayStartOfWeek(for date: Date, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        let sundayBasedWeekday = calendar.component(.weekday, from: dayStart)
        let daysSinceMonday = (sundayBasedWeekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: dayStart) ?? dayStart
    }

    private static func computeQuartileThresholds(_ values: [Int64]) -> (t1: Int64, t2: Int64, t3: Int64) {
        guard !values.isEmpty else { return (1, 1, 1) }
        let sorted = values.sorted()
        let count = sorted.count
        let q1 = sorted[min(count - 1, Int(Double(count - 1) * 0.25))]
        let q2 = sorted[min(count - 1, Int(Double(count - 1) * 0.50))]
        let q3 = sorted[min(count - 1, Int(Double(count - 1) * 0.75))]
        if q1 < q3 {
            return (q1, q2, q3)
        }
        let maxVal = sorted[count - 1]
        return (
            max(1, SaturatingMath.clampedInt64(from: Double(maxVal) * 0.25)),
            max(1, SaturatingMath.clampedInt64(from: Double(maxVal) * 0.50)),
            max(1, SaturatingMath.clampedInt64(from: Double(maxVal) * 0.75))
        )
    }

    private static func intensityLevel(for tokens: Int64, thresholds: (t1: Int64, t2: Int64, t3: Int64)) -> Int {
        guard tokens > 0 else { return 0 }
        if tokens <= thresholds.t1 { return 1 }
        if tokens <= thresholds.t2 { return 2 }
        if tokens <= thresholds.t3 { return 3 }
        return 4
    }
}

public enum PanelUsageStatusHelper {
    public static func updatedAt(
        for range: UsageRange,
        report: OverviewReport?,
        snapshot: CoordinatorSnapshot
    ) -> Date? {
        guard let report, !report.participatingSources.isEmpty else {
            return nil
        }
        var times: [Date] = []
        if report.participatingSources.contains(.ocx),
           snapshot.sourceAvailability.isActive(.ocx),
           let ocxTime = snapshot.usageState(for: range).fetchedAt {
            times.append(ocxTime)
        }
        if report.participatingSources.contains(.agy),
           snapshot.sourceAvailability.isActive(.agy),
           let agyTime = snapshot.agyTokenHistory.fetchedAt {
            times.append(agyTime)
        }
        if report.participatingSources.contains(.codex),
           snapshot.sourceAvailability.isActive(.codex),
           let codexTime = snapshot.codexTokenHistory.fetchedAt {
            times.append(codexTime)
        }
        if report.participatingSources.contains(.claude),
           snapshot.sourceAvailability.isActive(.claude),
           let claudeTime = snapshot.claudeHistory.fetchedAt {
            times.append(claudeTime)
        }
        return times.min()
    }

    public static func isTabRefreshing(
        tab: PanelTabKind,
        range: UsageRange,
        isComputingOverview: Bool,
        snapshot: CoordinatorSnapshot
    ) -> Bool {
        let availability = snapshot.sourceAvailability
        switch tab {
        case .quota:
            let ocxBusy = availability.isQuotaActive(.ocx) && snapshot.ocxAccounts.isRefreshing
            let agyBusy = availability.isQuotaActive(.agy) && snapshot.mergedAgyAccounts.isRefreshing
            return ocxBusy || agyBusy
        case .usage:
            let ocxBusy = availability.isActive(.ocx) && snapshot.usageState(for: range).isRefreshing
            let agyBusy = availability.isActive(.agy) && snapshot.agyTokenHistory.isRefreshing
            let baseRefreshing = ocxBusy || agyBusy || isComputingOverview
            if range == .all {
                let codexBusy = availability.isActive(.codex) && snapshot.codexTokenHistory.isRefreshing
                let claudeBusy = availability.isActive(.claude) && snapshot.claudeHistory.isRefreshing
                return baseRefreshing || codexBusy || claudeBusy
            }
            return baseRefreshing
        }
    }

    public static func errorTooltip(
        tab: PanelTabKind,
        range: UsageRange,
        snapshot: CoordinatorSnapshot,
        locale: Locale = .current
    ) -> String? {
        let availability = snapshot.sourceAvailability
        var errors: [String] = []
        if availability.isQuotaActive(.ocx), let e = snapshot.ocxAccounts.lastError {
            errors.append(CoreL10n.format("panel.error.ocx_quota", locale: locale, e.shortDescription(locale: locale)))
        }
        if availability.isQuotaActive(.agy) {
            if let e = snapshot.agyAccounts.lastError {
                errors.append(CoreL10n.format("panel.error.agy_quota", locale: locale, e.shortDescription(locale: locale)))
            }
            for (name, state) in snapshot.agyExtraAccounts.sorted(by: { $0.key < $1.key }) {
                if let e = state.lastError {
                    errors.append(
                        CoreL10n.format(
                            "panel.error.agy_extra_quota",
                            locale: locale,
                            AgyExtraAccount.label(forName: name),
                            e.shortDescription(locale: locale)
                        )
                    )
                }
            }
        }
        if availability.isActive(.ocx), let e = snapshot.ocxUsageToday.lastError {
            errors.append(CoreL10n.format("panel.error.today_usage", locale: locale, e.shortDescription(locale: locale)))
        }
        if tab == .usage {
            if availability.isActive(.ocx),
               range != .today,
               let e = snapshot.usageState(for: range).lastError {
                errors.append(
                    CoreL10n.format(
                        "panel.error.range_usage",
                        locale: locale,
                        range.displayTitle(locale: locale),
                        e.shortDescription(locale: locale)
                    )
                )
            }
            if availability.isActive(.agy),
               let e = snapshot.agyTokenHistory.lastError,
               e != .fileMissing {
                errors.append(CoreL10n.format("panel.error.agy_usage", locale: locale, e.shortDescription(locale: locale)))
            }
            if range == .all {
                if availability.isActive(.codex),
                   let e = snapshot.codexTokenHistory.lastError,
                   e != .fileMissing {
                    errors.append(CoreL10n.format("panel.error.codex_history", locale: locale, e.shortDescription(locale: locale)))
                }
                if availability.isActive(.claude),
                   let e = snapshot.claudeHistory.lastError,
                   e != .fileMissing {
                    errors.append(CoreL10n.format("panel.error.claude_history", locale: locale, e.shortDescription(locale: locale)))
                }
            }
        }
        return errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    public static func formatPanelModelSecondaryText(
        requests: Int,
        requestsLabel: String,
        tokensLabel: String,
        locale: Locale = .current
    ) -> String {
        if requests > 0 {
            let key = requests == 1 ? "panel.model.secondary.one" : "panel.model.secondary.other"
            return CoreL10n.format(key, locale: locale, requestsLabel, tokensLabel)
        }
        return tokensLabel
    }

    public static func formatPanelRemainingModelsTitle(
        expanded: Bool,
        remainingCount: Int,
        totalRequests: Int,
        requestsLabel: String,
        locale: Locale = .current
    ) -> String {
        if expanded {
            let resource = CoreL10n.resource("panel.models.collapse_remaining", defaultValue: "Collapse \(remainingCount) other models")
            return AppLocalization.string(resource, locale: locale)
        }
        let modelsResource = CoreL10n.resource("panel.models.expand_remaining", defaultValue: "\(remainingCount) other models")
        let modelsText = AppLocalization.string(modelsResource, locale: locale)
        if totalRequests > 0 {
            let reqKey = totalRequests == 1 ? "panel.unit.requests.one" : "panel.unit.requests.other"
            let reqText = CoreL10n.format(reqKey, locale: locale, requestsLabel)
            return CoreL10n.format("panel.models.expand_remaining_with_requests", locale: locale, modelsText, reqText)
        }
        return modelsText
    }
}

public struct NilLastOptionalDoubleComparator: SortComparator, Hashable, Sendable {
    public var order: SortOrder

    public init(order: SortOrder = .forward) {
        self.order = order
    }

    public func compare(_ lhs: Double?, _ rhs: Double?) -> ComparisonResult {
        let left = lhs.flatMap { $0.isFinite ? $0 : nil }
        let right = rhs.flatMap { $0.isFinite ? $0 : nil }
        switch (left, right) {
        case (nil, nil):
            return .orderedSame
        case (nil, _):
            return .orderedDescending
        case (_, nil):
            return .orderedAscending
        case let (l?, r?):
            if l == r { return .orderedSame }
            let asc = l < r
            if order == .forward {
                return asc ? .orderedAscending : .orderedDescending
            }
            return asc ? .orderedDescending : .orderedAscending
        }
    }
}

public struct BreakdownColumnVisibility: Equatable, Sendable {
    public let showRequests: Bool
    public let showMeasuredRequests: Bool
    public let showThroughput: Bool
    public let showCacheHitRate: Bool

    public init(
        showRequests: Bool,
        showMeasuredRequests: Bool,
        showThroughput: Bool,
        showCacheHitRate: Bool = true
    ) {
        self.showRequests = showRequests
        self.showMeasuredRequests = showMeasuredRequests
        self.showThroughput = showThroughput
        self.showCacheHitRate = showCacheHitRate
    }

    public static func resolve(
        report: OverviewReport,
        rows: [OverviewBreakdownRow],
        hideEmptyColumns: Bool
    ) -> BreakdownColumnVisibility {
        guard hideEmptyColumns else {
            return BreakdownColumnVisibility(
                showRequests: true,
                showMeasuredRequests: true,
                showThroughput: true,
                showCacheHitRate: true
            )
        }
        let tracksRequests = (report.sourceFilter != .claude)
        let hasRequests = tracksRequests && rows.contains { row in
            row.requests > 0 || row.sources.contains { $0.requests > 0 }
        }
        let hasMeasured = tracksRequests && rows.contains { row in
            row.measuredRequests > 0 || row.sources.contains { $0.measuredRequests > 0 }
        }
        let hasThroughput = rows.contains { row in
            row.throughputTokensPerSec != nil || row.sources.contains { $0.throughputTokensPerSec != nil }
        }
        let hasCacheHitRate = rows.contains { row in
            row.cacheHitRate != nil || row.sources.contains { $0.cacheHitRate != nil }
        }
        return BreakdownColumnVisibility(
            showRequests: hasRequests,
            showMeasuredRequests: hasMeasured,
            showThroughput: hasThroughput,
            showCacheHitRate: hasCacheHitRate
        )
    }
}

import CoreGraphics
import Foundation
import QuotaShared

public struct OverviewCacheKey: Equatable, Hashable, Sendable {
    public let ocxDataVersion: UInt64
    public let localHistory: LocalModelHistory?
    public let clientHistory: ClientUsageHistory?
    public let codexDataVersion: UInt64
    public let claudeDataVersion: UInt64
    public let agyDataVersion: UInt64
    public let range: UsageRange
    public let sourceFilter: OverviewSourceFilter
    public let ocxSurface: UsageSurface
    public let localDay: String
    public let timeZoneIdentifier: String
    public let codexCutoffTimestamp: TimeInterval?

    public init(
        ocxDataVersion: UInt64,
        localHistory: LocalModelHistory? = nil,
        clientHistory: ClientUsageHistory? = nil,
        codexDataVersion: UInt64 = 0,
        claudeDataVersion: UInt64 = 0,
        agyDataVersion: UInt64,
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        ocxSurface: UsageSurface = .all,
        localDay: String,
        timeZoneIdentifier: String,
        codexCutoffTimestamp: TimeInterval? = nil
    ) {
        self.ocxDataVersion = ocxDataVersion
        self.localHistory = localHistory
        self.clientHistory = clientHistory
        self.codexDataVersion = codexDataVersion
        self.claudeDataVersion = claudeDataVersion
        self.agyDataVersion = agyDataVersion
        self.range = range
        self.sourceFilter = sourceFilter
        self.ocxSurface = ocxSurface
        self.localDay = localDay
        self.timeZoneIdentifier = timeZoneIdentifier
        self.codexCutoffTimestamp = codexCutoffTimestamp
    }
}

extension OverviewCacheKey {
    public func showsSameView(as other: OverviewCacheKey) -> Bool {
        range == other.range
            && sourceFilter == other.sourceFilter
            && ocxSurface == other.ocxSurface
            && localDay == other.localDay
            && timeZoneIdentifier == other.timeZoneIdentifier
    }
}

public struct OverviewSparklinePoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let value: Double

    public init(id: String, date: Date, value: Double) {
        self.id = id
        self.date = date
        self.value = value
    }
}

public struct OverviewBarChartPoint: Identifiable, Equatable, Sendable {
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

public struct OverviewHeatmapCell: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: String
    public let inWindow: Bool
    public let level: Int
    public let dayPoint: OverviewDayPoint?

    public init(
        id: String,
        date: String,
        inWindow: Bool,
        level: Int,
        dayPoint: OverviewDayPoint?
    ) {
        self.id = id
        self.date = date
        self.inWindow = inWindow
        self.level = level
        self.dayPoint = dayPoint
    }
}

public struct OverviewHeatmapWeek: Identifiable, Equatable, Sendable {
    public let id: Int
    public let cells: [OverviewHeatmapCell]

    public init(id: Int, cells: [OverviewHeatmapCell]) {
        self.id = id
        self.cells = cells
    }
}

public struct OverviewHeatmapMonthLabel: Identifiable, Equatable, Sendable {
    public let id: String
    public let columnIndex: Int
    public let month: Int?
    private let fallbackTitle: String

    public init(id: String, columnIndex: Int, title: String) {
        self.id = id
        self.columnIndex = columnIndex
        self.month = nil
        self.fallbackTitle = title
    }

    public init(id: String, columnIndex: Int, month: Int) {
        self.id = id
        self.columnIndex = columnIndex
        self.month = month
        self.fallbackTitle = "\(month)"
    }

    public var title: String {
        title(locale: .current)
    }

    public func title(locale: Locale) -> String {
        guard let month, (1...12).contains(month) else {
            return fallbackTitle
        }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: AppLocalization.resolvedLanguageCode(for: locale))
        let symbols = formatter.shortMonthSymbols ?? []
        guard symbols.indices.contains(month - 1) else {
            return fallbackTitle
        }
        return symbols[month - 1]
    }
}

public struct OverviewPositionedMonthLabel: Identifiable, Equatable, Sendable {
    public let label: OverviewHeatmapMonthLabel
    public let offsetX: CGFloat

    public var id: String { label.id }

    public init(label: OverviewHeatmapMonthLabel, offsetX: CGFloat) {
        self.label = label
        self.offsetX = offsetX
    }
}

public struct OverviewHeatmapModel: Equatable, Sendable {
    public let weeks: [OverviewHeatmapWeek]
    public let monthLabels: [OverviewHeatmapMonthLabel]
    public let visibleTotalTokens: Int64
    public let isAnchoredToSourceSpan: Bool
    public let windowSpan: DateSpan?
    public let hasIncompleteLeadingMonthLabel: Bool

    public init(
        weeks: [OverviewHeatmapWeek],
        monthLabels: [OverviewHeatmapMonthLabel],
        visibleTotalTokens: Int64,
        isAnchoredToSourceSpan: Bool = false,
        windowSpan: DateSpan? = nil,
        hasIncompleteLeadingMonthLabel: Bool = false
    ) {
        self.weeks = weeks
        self.monthLabels = monthLabels
        self.visibleTotalTokens = visibleTotalTokens
        self.isAnchoredToSourceSpan = isAnchoredToSourceSpan
        self.windowSpan = windowSpan
        self.hasIncompleteLeadingMonthLabel = hasIncompleteLeadingMonthLabel
    }

    public func positionedMonthLabels(
        pitch: CGFloat,
        gridWidth: CGFloat,
        minLabelGap: CGFloat = 24,
        trailingReserve: CGFloat = 22
    ) -> [OverviewPositionedMonthLabel] {
        var result: [OverviewPositionedMonthLabel] = []
        var lastOffsetX: CGFloat = -1000
        let maxOffsetX = max(0, gridWidth - trailingReserve)
        var canReplaceLeading = hasIncompleteLeadingMonthLabel

        for item in monthLabels {
            let rawX = min(CGFloat(item.columnIndex) * pitch, maxOffsetX)
            if rawX - lastOffsetX >= minLabelGap {
                result.append(OverviewPositionedMonthLabel(label: item, offsetX: rawX))
                lastOffsetX = rawX
            } else if canReplaceLeading, result.count == 1 {
                result[0] = OverviewPositionedMonthLabel(label: item, offsetX: rawX)
                lastOffsetX = rawX
                canReplaceLeading = false
            }
            if result.count > 1 {
                canReplaceLeading = false
            }
        }
        return result
    }
}

public struct OverviewChartData: Equatable, Sendable {
    public let requestSparkline: [OverviewSparklinePoint]
    public let tokenSparkline: [OverviewSparklinePoint]
    public let costSparkline: [OverviewSparklinePoint]
    public let dailyBarPoints: [OverviewBarChartPoint]
    public let dayByYMD: [String: OverviewDayPoint]
    public let heatmap: OverviewHeatmapModel
    public let trendData: PanelUsageVisualData

    public init(
        requestSparkline: [OverviewSparklinePoint],
        tokenSparkline: [OverviewSparklinePoint],
        costSparkline: [OverviewSparklinePoint],
        dailyBarPoints: [OverviewBarChartPoint],
        dayByYMD: [String: OverviewDayPoint],
        heatmap: OverviewHeatmapModel,
        trendData: PanelUsageVisualData? = nil
    ) {
        self.requestSparkline = requestSparkline
        self.tokenSparkline = tokenSparkline
        self.costSparkline = costSparkline
        self.dailyBarPoints = dailyBarPoints
        self.dayByYMD = dayByYMD
        self.heatmap = heatmap
        self.trendData = trendData ?? PanelUsageVisualData(
            dailyBarPoints: [],
            dailyDomainStart: nil,
            dailyDomainEnd: nil,
            sevenDayAveragePoints: [],
            weeklyBuckets: [],
            weeklyBarPoints: [],
            fourWeekAveragePoints: [],
            heatmap: heatmap,
            dayByYMD: dayByYMD
        )
    }

    public static func build(
        from report: OverviewReport,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> OverviewChartData {
        let dayByYMD = Dictionary(
            report.days.map { ($0.date, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let sparklines = buildSparklines(
            days: report.days,
            dayByYMD: dayByYMD,
            range: report.range,
            sourceFilter: report.sourceFilter,
            now: now,
            timeZone: timeZone
        )
        let barPoints = buildDailyBarPoints(days: report.days, timeZone: timeZone)
        let heatmap = buildHeatmap(
            days: report.days,
            dayByYMD: dayByYMD,
            range: report.range,
            sourceFilter: report.sourceFilter,
            now: now,
            timeZone: timeZone
        )
        let trendData = PanelUsageVisualData.build(
            from: report,
            anchorEndToLatestData: heatmap.isAnchoredToSourceSpan,
            includeHeatmap: false,
            now: now,
            timeZone: timeZone
        )
        return OverviewChartData(
            requestSparkline: report.requestEvidence == .unavailable ? [] : sparklines.requests,
            tokenSparkline: sparklines.tokens,
            costSparkline: sparklines.costs,
            dailyBarPoints: barPoints,
            dayByYMD: dayByYMD,
            heatmap: heatmap,
            trendData: trendData
        )
    }

    private static func buildSparklines(
        days: [OverviewDayPoint],
        dayByYMD: [String: OverviewDayPoint],
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        now: Date,
        timeZone: TimeZone
    ) -> (requests: [OverviewSparklinePoint], tokens: [OverviewSparklinePoint], costs: [OverviewSparklinePoint]) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let today = calendar.startOfDay(for: now)
        let startDate: Date
        let endDate: Date
        switch range {
        case .sevenDays:
            startDate = calendar.chartDay(byAdding: -6, to: today) ?? today
            endDate = today
        case .thirtyDays:
            startDate = calendar.chartDay(byAdding: -29, to: today) ?? today
            endDate = today
        case .today:
            return ([], [], [])
        case .all:
            let parsedFirst = days.first.flatMap { parseLocalYMD($0.date, timeZone: timeZone) }
            let parsedLast = days.last.flatMap { parseLocalYMD($0.date, timeZone: timeZone) }
            startDate = parsedFirst ?? today
            endDate = sourceFilter == .claude ? (parsedLast ?? today) : max(today, parsedLast ?? today)
        }

        var reqs: [OverviewSparklinePoint] = []
        var toks: [OverviewSparklinePoint] = []
        var costs: [OverviewSparklinePoint] = []

        var cursor = startDate
        while cursor <= endDate {
            if Task.isCancelled { break }
            let ymd = TimestampNormalizer.dayString(from: cursor, timeZone: timeZone)
            let pt = dayByYMD[ymd]
            reqs.append(OverviewSparklinePoint(id: ymd, date: cursor, value: Double(pt?.requests ?? 0)))
            toks.append(OverviewSparklinePoint(id: ymd, date: cursor, value: Double(pt?.totalTokens ?? 0)))
            costs.append(OverviewSparklinePoint(id: ymd, date: cursor, value: max(0, pt?.estimatedCostUsd ?? 0)))
            guard let next = calendar.chartDay(byAdding: 1, to: cursor), next > cursor else { break }
            cursor = next
        }

        return (reqs, toks, costs)
    }

    private static func buildDailyBarPoints(
        days: [OverviewDayPoint],
        timeZone: TimeZone
    ) -> [OverviewBarChartPoint] {
        var points: [OverviewBarChartPoint] = []
        for day in days {
            if Task.isCancelled { break }
            guard let date = parseLocalYMD(day.date, timeZone: timeZone) else { continue }
            for family in ModelFamily.allCases {
                let val = day.tokensByFamily[family] ?? 0
                if val > 0 {
                    points.append(OverviewBarChartPoint(
                        id: "\(day.date)-\(family.rawValue)",
                        date: date,
                        family: family,
                        tokens: val
                    ))
                }
            }
        }
        return points
    }

    private static func buildHeatmap(
        days: [OverviewDayPoint],
        dayByYMD: [String: OverviewDayPoint],
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        now: Date,
        timeZone: TimeZone
    ) -> OverviewHeatmapModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let todayStart = calendar.startOfDay(for: now)
        let twelveMonthsAgo = calendar.startOfDay(for: calendar.date(byAdding: .month, value: -12, to: todayStart) ?? todayStart)

        let windowStart: Date
        let windowEnd: Date
        let isAnchoredToSourceSpan: Bool
        let windowSpan: DateSpan?

        switch range {
        case .all:
            let positiveDates = days
                .filter { $0.totalTokens > 0 || $0.requests > 0 }
                .compactMap { parseLocalYMD($0.date, timeZone: timeZone) }
            let allDates = days.compactMap { parseLocalYMD($0.date, timeZone: timeZone) }
            let firstDataDate = positiveDates.min() ?? allDates.min()
            let lastDataDate = positiveDates.max() ?? allDates.max()
            let usesRecordedSpan = sourceFilter == .claude
            let isOlderThanTwelveMonths = lastDataDate.map { $0 < twelveMonthsAgo } ?? false

            if (usesRecordedSpan || isOlderThanTwelveMonths),
               let first = firstDataDate,
               let last = lastDataDate {
                windowStart = first
                windowEnd = max(first, last)
                isAnchoredToSourceSpan = true
                windowSpan = DateSpan(
                    start: TimestampNormalizer.dayString(from: windowStart, timeZone: timeZone),
                    end: TimestampNormalizer.dayString(from: windowEnd, timeZone: timeZone)
                )
            } else {
                windowStart = twelveMonthsAgo
                windowEnd = todayStart
                isAnchoredToSourceSpan = false
                windowSpan = nil
            }
        case .thirtyDays:
            windowStart = calendar.chartDay(byAdding: -29, to: todayStart) ?? todayStart
            windowEnd = todayStart
            isAnchoredToSourceSpan = false
            windowSpan = nil
        case .sevenDays:
            windowStart = calendar.chartDay(byAdding: -6, to: todayStart) ?? todayStart
            windowEnd = todayStart
            isAnchoredToSourceSpan = false
            windowSpan = nil
        case .today:
            windowStart = todayStart
            windowEnd = todayStart
            isAnchoredToSourceSpan = false
            windowSpan = nil
        }

        return OverviewHeatmapModel.buildGrid(
            windowStart: windowStart,
            windowEnd: windowEnd,
            dayByYMD: dayByYMD,
            calendar: calendar,
            timeZone: timeZone,
            isAnchoredToSourceSpan: isAnchoredToSourceSpan,
            windowSpan: windowSpan
        )
    }

    private static func parseLocalYMD(_ ymd: String, timeZone: TimeZone) -> Date? {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps).map { calendar.startOfDay(for: $0) }
    }
}

extension OverviewHeatmapModel {
    static func buildGrid(
        windowStart: Date,
        windowEnd: Date,
        dayByYMD: [String: OverviewDayPoint],
        calendar: Calendar,
        timeZone: TimeZone,
        isAnchoredToSourceSpan: Bool = false,
        windowSpan: DateSpan? = nil
    ) -> OverviewHeatmapModel {
        let startWeekdayOffset = mondayWeekdayIndex(for: windowStart, calendar: calendar)
        let gridStart = calendar.chartDay(byAdding: -startWeekdayOffset, to: windowStart) ?? windowStart
        let endWeekdayOffset = mondayWeekdayIndex(for: windowEnd, calendar: calendar)
        let gridEnd = calendar.chartDay(byAdding: 6 - endWeekdayOffset, to: windowEnd) ?? windowEnd

        var inWindowPositiveTokens: [Int64] = []
        var visibleTotalTokens: Int64 = 0
        var cursor = gridStart
        while cursor <= gridEnd {
            if Task.isCancelled { break }
            if cursor >= windowStart && cursor <= windowEnd {
                let ymd = TimestampNormalizer.dayString(from: cursor, timeZone: timeZone)
                if let pt = dayByYMD[ymd], pt.totalTokens > 0 {
                    inWindowPositiveTokens.append(pt.totalTokens)
                    visibleTotalTokens = SaturatingMath.add(visibleTotalTokens, pt.totalTokens)
                }
            }
            guard let next = calendar.chartDay(byAdding: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        let thresholds = computeQuartileThresholds(inWindowPositiveTokens)

        let startComps = calendar.dateComponents([.year, .month, .day], from: windowStart)
        let leadingIncompleteKey: String? = if let y = startComps.year, let m = startComps.month, let d = startComps.day, d > 1 {
            "\(y)-\(m)"
        } else {
            nil
        }

        var weeks: [OverviewHeatmapWeek] = []
        var monthLabels: [OverviewHeatmapMonthLabel] = []
        var lastMonthKey: String?
        var lastLabelCol = -10
        var hasReplaceableLeadingLabel = false
        var leadingIncompleteLabelID: String?

        var weekCursor = gridStart
        var colIndex = 0
        while weekCursor <= gridEnd {
            if Task.isCancelled { break }
            var cells: [OverviewHeatmapCell] = []
            var firstInWindowMonth: (month: Int, key: String)?

            for rowIndex in 0..<7 {
                let cellDate = calendar.chartDay(byAdding: rowIndex, to: weekCursor) ?? weekCursor
                let inWindow = (cellDate >= windowStart && cellDate <= windowEnd)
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
                let label = OverviewHeatmapMonthLabel(
                    id: "\(colIndex)-\(info.key)",
                    columnIndex: colIndex,
                    month: info.month
                )
                if colIndex - lastLabelCol >= 3 {
                    monthLabels.append(label)
                    lastLabelCol = colIndex
                    hasReplaceableLeadingLabel = (monthLabels.count == 1 && info.key == leadingIncompleteKey)
                    if hasReplaceableLeadingLabel {
                        leadingIncompleteLabelID = label.id
                    }
                } else if hasReplaceableLeadingLabel, !monthLabels.isEmpty {
                    monthLabels[monthLabels.count - 1] = label
                    lastLabelCol = colIndex
                    hasReplaceableLeadingLabel = false
                    leadingIncompleteLabelID = nil
                }
            }

            weeks.append(OverviewHeatmapWeek(id: colIndex, cells: cells))
            colIndex += 1
            guard let nextWeek = calendar.chartDay(byAdding: 7, to: weekCursor), nextWeek > weekCursor else { break }
            weekCursor = nextWeek
        }

        return OverviewHeatmapModel(
            weeks: weeks,
            monthLabels: monthLabels,
            visibleTotalTokens: visibleTotalTokens,
            isAnchoredToSourceSpan: isAnchoredToSourceSpan,
            windowSpan: windowSpan,
            hasIncompleteLeadingMonthLabel: leadingIncompleteLabelID != nil && monthLabels.first?.id == leadingIncompleteLabelID
        )
    }

    private static func mondayWeekdayIndex(for date: Date, calendar: Calendar) -> Int {
        let sundayBasedWeekday = calendar.component(.weekday, from: date)
        let daysSinceMonday = (sundayBasedWeekday + 5) % 7
        return daysSinceMonday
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

public struct OverviewCachedBundle: OverviewKeyedEntry {
    public let key: OverviewCacheKey
    public let report: OverviewReport
    public let chartData: OverviewChartData
    public let familyUsage: [FamilyUsage]

    public init(key: OverviewCacheKey, report: OverviewReport, chartData: OverviewChartData) {
        self.key = key
        self.report = report
        self.chartData = chartData
        self.familyUsage = report.familyUsage
    }

    public static func build(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary? = nil,
        claude: ClaudeArchiveSummary? = nil,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> OverviewCachedBundle {
        let report = OverviewReport.build(
            ocx: ocx,
            codex: codex,
            claude: claude,
            agy: agy,
            range: key.range,
            sourceFilter: key.sourceFilter,
            now: now,
            timeZone: timeZone,
            ocxFallbackWindowStart: ocxFallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff,
            localHistory: key.localHistory,
            clientHistory: key.clientHistory
        )
        let chartData = OverviewChartData.build(from: report, now: now, timeZone: timeZone)
        return OverviewCachedBundle(key: key, report: report, chartData: chartData)
    }

    public static func buildIfNotCancelled(
        key: OverviewCacheKey,
        ocx: UsageReport?,
        codex: CodexRolloutHistorySummary? = nil,
        claude: ClaudeArchiveSummary? = nil,
        agy: AgyTokenHistorySummary?,
        now: Date = Date(),
        timeZone: TimeZone,
        ocxFallbackWindowStart: Date? = nil,
        ocxAllReport: UsageReport? = nil,
        fallbackCodexCutoff: Date? = nil
    ) -> OverviewCachedBundle? {
        guard !Task.isCancelled else { return nil }
        let report = OverviewReport.build(
            ocx: ocx,
            codex: codex,
            claude: claude,
            agy: agy,
            range: key.range,
            sourceFilter: key.sourceFilter,
            now: now,
            timeZone: timeZone,
            ocxFallbackWindowStart: ocxFallbackWindowStart,
            ocxAllReport: ocxAllReport,
            fallbackCodexCutoff: fallbackCodexCutoff,
            localHistory: key.localHistory,
            clientHistory: key.clientHistory
        )
        guard !Task.isCancelled else { return nil }
        let chartData = OverviewChartData.build(from: report, now: now, timeZone: timeZone)
        guard !Task.isCancelled else { return nil }
        return OverviewCachedBundle(key: key, report: report, chartData: chartData)
    }
}

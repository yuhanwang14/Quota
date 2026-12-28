import Foundation

public struct UsageTableFields: OptionSet, Codable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let requests = Self(rawValue: 1 << 0)
    public static let metered = Self(rawValue: 1 << 1)
    public static let split = Self(rawValue: 1 << 2)
    public static let cacheRead = Self(rawValue: 1 << 3)
    public static let cacheWrite = Self(rawValue: 1 << 4)
    public static let tokens = Self(rawValue: 1 << 5)
    static let all: Self = [.requests, .metered, .split, .cacheRead, .cacheWrite, .tokens]

    init(
        requests: Int?, metered: Int?, total: Int64?,
        input: Int64? = nil, output: Int64? = nil, read: Int64? = nil, write: Int64? = nil
    ) {
        self = []
        if let requests, requests >= 0 { insert(.requests) }
        if let metered, metered >= 0 { insert(.metered) }
        if let total, total >= 0 { insert(.tokens) }
        if let input, let output, input >= 0, output >= 0 { insert(.split) }
        if let read, read >= 0 { insert(.cacheRead) }
        if let write, write >= 0 { insert(.cacheWrite) }
    }

    public func requestEvidence(for requests: Int) -> RequestEvidence {
        if contains(.requests) { return .complete }
        return requests > 0 ? .partial : .unavailable
    }

    static func derived(
        provider: ProviderID, requests: Int, metered: Int?, total: Int64,
        input: Int64?, output: Int64?, read: Int64?, write: Int64?, observed: Int64?
    ) -> Self {
        let tokenOnly = provider == DataSourceKind.vscode.usageProvider
        return Self(
            requests: tokenOnly ? nil : requests, metered: tokenOnly ? nil : metered, total: total,
            input: input, output: output, read: observed != nil || (read ?? 0) > 0 ? read : nil,
            write: tokenOnly ? nil : write
        )
    }

    static func legacy(
        requests: Int, metered: Int, total: Int64, input: Int64 = 0, output: Int64 = 0,
        read: Int64 = 0, write: Int64 = 0
    ) -> Self {
        Self(
            requests: requests > 0 ? requests : nil, metered: metered > 0 ? metered : nil, total: total > 0 ? total : nil,
            input: input > 0 ? input : nil, output: output > 0 ? output : nil,
            read: read > 0 ? read : nil, write: write > 0 ? write : nil
        )
    }
}

public struct UsageTokenSplit: Equatable, Codable, Sendable {
    public let input: Int64
    public let output: Int64

    init?(
        input: Int64?, output: Int64?, total: Int64,
        cacheRead: Int64 = 0, cacheWrite: Int64 = 0, excludedCacheWrite: Int64 = 0
    ) {
        guard let input, let output, input >= 0, output >= 0 else { return nil }
        let normalized = TokenCacheMath.inputIncludingCache(
            input: input, output: output, total: total,
            cacheRead: cacheRead, cacheWrite: cacheWrite, excludedCacheWrite: excludedCacheWrite
        )
        guard normalized > 0 || output > 0 || total == 0 else { return nil }
        self.input = normalized
        self.output = output
    }

    static func sum(_ values: [Self?]) -> Self? {
        guard !values.isEmpty else { return nil }
        var input: Int64 = 0
        var output: Int64 = 0
        for value in values {
            guard let value else { return nil }
            input = SaturatingMath.add(input, value.input)
            output = SaturatingMath.add(output, value.output)
        }
        return Self(input: input, output: output, total: SaturatingMath.add(input, output))
    }
}

public enum UsageTablePrice: Equatable, Sendable {
    case amount(Double)
    case free
    case unavailable

    public init(dollars: Double?, isFree: Bool) {
        if let dollars {
            self = dollars.isFinite && dollars >= 0 ? .amount(dollars) : .unavailable
        } else {
            self = isFree ? .free : .unavailable
        }
    }

    public var sortValue: Double? {
        switch self {
        case .amount(let dollars): dollars
        case .free: 0
        case .unavailable: nil
        }
    }
}

public struct UsageTableMetrics: Sendable {
    private let locale: Locale
    private let usesChineseUnits: Bool

    public init(locale: Locale) {
        self.locale = locale
        self.usesChineseUnits = locale.language.languageCode?.identifier == "zh"
    }

    public func tokens(_ count: Int64) -> String {
        guard usesChineseUnits else { return MetricFormatters.formatTokens(count) }
        guard count >= 10_000 else { return String(max(0, count)) }
        let hundredMillion = count >= 99_999_500
        let divisor: Double = hundredMillion ? 100_000_000 : 10_000
        let number = (Double(count) / divisor).formatted(
            .number.locale(locale).grouping(.never).precision(.fractionLength(0...1))
        )
        if hundredMillion {
            return CoreL10n.format("usage.table.hundred_million", locale: locale, number)
        }
        return CoreL10n.format("usage.table.ten_thousand", locale: locale, number)
    }

    public func price(_ dollars: Double?, exact: Bool) -> String {
        guard let dollars, dollars.isFinite, dollars >= 0 else { return "—" }
        if dollars == 0 { return "$0.00" }
        if dollars < 0.00005 { return "<$0.0001" }
        let amount = dollars.formatted(
            .number.locale(Locale(identifier: "en_US")).grouping(.automatic).precision(.fractionLength(4))
        )
        return (exact ? "$" : "~$") + amount
    }

    public func speed(_ rate: Double?) -> String {
        guard let rate, rate.isFinite, rate > 0 else { return "—" }
        if rate < 0.05 { return "<0.1 tok/s" }
        return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(1))) + " tok/s"
    }

    public func share(_ ratio: Double) -> String {
        guard ratio.isFinite, ratio > 0 else { return "0%" }
        if ratio < 0.0001 { return "<0.01%" }
        if ratio >= 0.01 { return MetricFormatters.formatPercent(min(ratio, 1)) }
        return (ratio * 100).formatted(.number.locale(locale).precision(.fractionLength(0...2))) + "%"
    }
}

public enum UsageTableColumn: CaseIterable, Sendable {
    case name, tokens, price, requests, split, speed, cache

    fileprivate var minimum: CGFloat {
        switch self {
        case .name: 146
        case .tokens: 80
        case .price: 104
        case .requests: 74
        case .split: 116
        case .speed: 76
        case .cache: 124
        }
    }

    fileprivate var growth: CGFloat {
        switch self {
        case .name: 110
        case .tokens: 58
        case .price: 46
        case .requests: 24
        case .split: 35
        case .speed: 36
        case .cache: 51
        }
    }
}

public struct UsageTableLayout: Sendable {
    public let columns: [UsageTableColumn]
    public let overflow: [UsageTableColumn]
    public let moreWidth: CGFloat
    private let growth: CGFloat

    public init(width: CGFloat, columns: [UsageTableColumn]) {
        let available = max(0, width)
        var visible = columns
        var minimum = visible.reduce(0) { $0 + $1.minimum }
        let moreWidth = minimum > available && columns.count > 1 ? min(40, available) : 0
        while visible.count > 1 && minimum + moreWidth > available {
            minimum -= visible.removeLast().minimum
        }
        self.columns = visible
        self.overflow = Array(columns.dropFirst(visible.count))
        self.moreWidth = moreWidth
        self.growth = (available - minimum - moreWidth) / max(1, visible.reduce(0) { $0 + $1.growth })
    }

    public func width(for column: UsageTableColumn) -> CGFloat {
        columns.contains(column) ? max(0, column.minimum + growth * column.growth) : 0
    }
}

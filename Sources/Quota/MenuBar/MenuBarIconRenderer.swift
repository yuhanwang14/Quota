import AppKit
import QuotaCore

struct MenuBarContent {
    let providerFractions: [VisualProviderGroup: Double]
    let providerReadings: [VisualProviderGroup: GroupQuotaReading]
    let averageFraction: Double?
    let todayTokens: Int64?
    let alertLevel: MenuBarAlertLevel
    let direction: QuotaDisplayDirection
    let increaseContrast: Bool

    init(
        providerFractions: [VisualProviderGroup: Double],
        providerReadings: [VisualProviderGroup: GroupQuotaReading] = [:],
        averageFraction: Double?,
        todayTokens: Int64?,
        alertLevel: MenuBarAlertLevel,
        direction: QuotaDisplayDirection = .remaining,
        increaseContrast: Bool = false
    ) {
        self.providerFractions = providerFractions
        self.providerReadings = providerReadings
        self.averageFraction = averageFraction
        self.todayTokens = todayTokens
        self.alertLevel = alertLevel
        self.direction = direction
        self.increaseContrast = increaseContrast
    }
}

enum MenuBarIconRenderer {
    private struct DualRingItem {
        let bottleneck: Double?
        let fiveHour: Double?
        let weekly: Double?
        let color: NSColor
    }

    static let providerGroups: [(group: VisualProviderGroup, label: String, color: NSColor)] = [
        (.claude, "Claude", .systemOrange),
        (.codex, "GPT", .systemBlue),
        (.antigravity, "Gemini", .systemPurple)
    ]

    static func image(for mode: MenuBarMode, content: MenuBarContent) -> NSImage {
        let rings = providerGroups.map { (fraction: content.providerFractions[$0.group], color: $0.color) }
        switch mode {
        case .providerRings:
            return makeRingsImage(rings: rings, alertLevel: content.alertLevel)
        case .numberedRings:
            return makeNumberedRingsImage(rings: rings, alertLevel: content.alertLevel)
        case .dualRings:
            let dualItems = providerGroups.map { entry in
                let reading = content.providerReadings[entry.group]
                let bottleneck = content.providerFractions[entry.group]
                let fiveHour: Double?
                let weekly: Double?
                if let reading, reading.showsDualLayer, let rawFiveHour = reading.fiveHour, let rawWeekly = reading.weekly {
                    fiveHour = content.direction == .remaining ? rawFiveHour : 1 - rawFiveHour
                    weekly = content.direction == .remaining ? rawWeekly : 1 - rawWeekly
                } else {
                    fiveHour = nil
                    weekly = nil
                }
                return DualRingItem(bottleneck: bottleneck, fiveHour: fiveHour, weekly: weekly, color: entry.color)
            }
            return makeDualRingsImage(
                rings: dualItems,
                alertLevel: content.alertLevel,
                increaseContrast: content.increaseContrast
            )
        case .logoAndTokens:
            return makeLogoGaugeImage(fraction: content.averageFraction, alertLevel: content.alertLevel)
        }
    }

    static func title(for mode: MenuBarMode, content: MenuBarContent) -> String {
        let averageText = MetricFormatters.formatPercent(content.averageFraction)
        switch mode {
        case .providerRings:
            return averageText
        case .numberedRings, .dualRings:
            return ""
        case .logoAndTokens:
            let todayTokens = content.todayTokens.map { MetricFormatters.formatTokens($0) } ?? "—"
            return "\(averageText) · \(todayTokens)"
        }
    }

    static func accessibilityValue(
        content: MenuBarContent,
        focus: FocusStatus,
        otherAccounts: [QuotaAccount] = [],
        updatedAt: Date?,
        now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        func formatted(_ remaining: Double) -> String {
            let display = content.direction == .remaining ? remaining : 1 - remaining
            return MetricFormatters.formatPercent(display)
        }

        var lines: [String] = []
        for provider in providerGroups {
            if let reading = content.providerReadings[provider.group] {
                if reading.showsDualLayer, let fiveHour = reading.fiveHour, let weekly = reading.weekly {
                    let key = content.direction == .remaining
                        ? "menubar.accessibility.provider_dual_remaining"
                        : "menubar.accessibility.provider_dual_used"
                    lines.append(QuotaL10n.format(key, locale: locale, provider.label, formatted(fiveHour), formatted(weekly)))
                } else {
                    let key = content.direction == .remaining
                        ? "menubar.accessibility.provider_single_remaining"
                        : "menubar.accessibility.provider_single_used"
                    lines.append(QuotaL10n.format(key, locale: locale, provider.label, formatted(reading.bottleneck)))
                }
            } else {
                lines.append(QuotaL10n.format("menubar.accessibility.provider_no_data", locale: locale, provider.label))
            }
        }
        lines += summaryLines(content: content, otherAccounts: otherAccounts, locale: locale)
        if focus.ocxTrack.isOffline {
            lines.append(QuotaL10n.string("menubar.accessibility.proxy_offline", locale: locale))
        }
        if focus.agyTrack.isOffline {
            lines.append(QuotaL10n.string("menubar.accessibility.agy_offline", locale: locale))
        }
        lines.append(contentsOf: focus.localizedBackupHints(locale: locale).map {
            QuotaL10n.localizeSanitized($0, locale: locale)
        })
        if let updatedAt {
            if now.timeIntervalSince(updatedAt) < 60 {
                lines.append(QuotaL10n.string("menubar.accessibility.updated_just_now", locale: locale))
            } else {
                let age = MetricFormatters.formatRelativeAge(since: updatedAt, now: now, locale: locale)
                lines.append(QuotaL10n.format("menubar.accessibility.updated", locale: locale, age))
            }
        }
        return lines.joined(separator: "\n")
    }

    static func statusCardText(
        content: MenuBarContent,
        backupHints: [String],
        otherAccounts: [QuotaAccount] = [],
        updatedAt: Date?,
        now: Date = Date(),
        locale: Locale = .current
    ) -> String {
        let titleKey = content.direction == .remaining
            ? "menubar.card.title.remaining"
            : "menubar.card.title.used"
        var lines = [QuotaL10n.string(titleKey, locale: locale)]
        if !content.providerFractions.isEmpty {
            for provider in providerGroups {
                lines.append(providerStatusLine(label: provider.label, group: provider.group, content: content, locale: locale))
            }
        } else if otherAccounts.isEmpty {
            lines.append(QuotaL10n.string("menubar.card.empty", locale: locale))
        }
        lines += summaryLines(content: content, otherAccounts: otherAccounts, locale: locale)
        lines.append(contentsOf: backupHints.map { QuotaL10n.localizeSanitized($0, locale: locale) })
        if let updatedAt {
            let age = MetricFormatters.formatRelativeAge(since: updatedAt, now: now, locale: locale)
            lines.append(QuotaL10n.format("menubar.card.updated", locale: locale, age))
        }
        return lines.joined(separator: "\n")
    }

    static func ringLabel(for account: QuotaAccount) -> String? {
        let group = account.quotaProvider.visualGroup
        guard group != .antigravity || AgyQuotaMapper.isGeminiPool(account) else { return nil }
        return providerGroups.first { $0.group == group }?.label
    }

    private static func summaryLines(
        content: MenuBarContent,
        otherAccounts: [QuotaAccount],
        locale: Locale
    ) -> [String] {
        let rings = providerGroups.filter { content.providerFractions[$0.group] != nil }
        var lines: [String] = []
        if rings.count == 1, let ring = rings.first {
            let key = content.direction == .remaining ? "menubar.card.single_remaining" : "menubar.card.single_used"
            let value = MetricFormatters.formatPercent(content.providerFractions[ring.group])
            lines.append(QuotaL10n.format(key, locale: locale, ring.label, value))
        } else if rings.count > 1, let average = content.averageFraction {
            let key = rings.count == 2 ? "menubar.card.avg_two" : "menubar.card.avg"
            lines.append(QuotaL10n.format(key, locale: locale, MetricFormatters.formatPercent(average)))
        }
        if !otherAccounts.isEmpty {
            let key = content.direction == .remaining ? "menubar.card.other_remaining" : "menubar.card.other_used"
            lines.append(QuotaL10n.string(key, locale: locale))
            for account in otherAccounts {
                let name = [account.localizedDisplayName(locale: locale), account.localizedDisambiguator(locale: locale)]
                    .compactMap { $0 }.joined(separator: " · ")
                let label = QuotaL10n.sanitizeDisplay(name, locale: locale)
                let windows = account.primaryWindows.compactMap { window -> (QuotaWindow, Double)? in
                    account.activeRemainingFraction(for: window).map { (window, $0) }
                }
                if let (window, remaining) = windows.min(by: { $0.1 < $1.1 }) {
                    let kind = QuotaL10n.sanitizeDisplay(window.localizedLabel(locale: locale), locale: locale)
                    let value = MetricFormatters.formatPercent(content.direction == .remaining ? remaining : 1 - remaining)
                    lines.append(QuotaL10n.format("menubar.card.window_line", locale: locale, label, kind, value))
                } else {
                    lines.append(QuotaL10n.format("menubar.card.pair_line", locale: locale, label, "—"))
                }
            }
        }
        if let todayTokens = content.todayTokens {
            lines.append(QuotaL10n.format("menubar.card.today_tokens", locale: locale, MetricFormatters.formatTokens(todayTokens)))
        }
        return lines
    }

    private static func providerStatusLine(
        label: String,
        group: VisualProviderGroup,
        content: MenuBarContent,
        locale: Locale
    ) -> String {
        guard let reading = content.providerReadings[group] else {
            if let fallback = content.providerFractions[group] {
                return QuotaL10n.format("menubar.card.pair_line", locale: locale, label, MetricFormatters.formatPercent(fallback))
            }
            return QuotaL10n.format("menubar.card.pair_line", locale: locale, label, "—")
        }
        func formatted(_ remaining: Double) -> String {
            let display = content.direction == .remaining ? remaining : 1 - remaining
            return MetricFormatters.formatPercent(display)
        }
        if reading.showsDualLayer, let fiveHour = reading.fiveHour, let weekly = reading.weekly {
            return QuotaL10n.format("menubar.card.dual_line", locale: locale, label, formatted(fiveHour), formatted(weekly))
        }
        let kindTitle = reading.bottleneckKind.displayTitle(locale: locale)
        return QuotaL10n.format("menubar.card.window_line", locale: locale, label, kindTitle, formatted(reading.bottleneck))
    }

    private static func makeRingsImage(
        rings: [(fraction: Double?, color: NSColor)],
        alertLevel: MenuBarAlertLevel
    ) -> NSImage {
        let diameter: CGFloat = 12
        let spacing: CGFloat = 3
        let width = CGFloat(rings.count) * (diameter + spacing) - spacing + 2
        return NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
            for (index, ring) in rings.enumerated() {
                let center = NSPoint(x: 1 + diameter / 2 + CGFloat(index) * (diameter + spacing), y: 9)
                drawRing(center: center, diameter: diameter, lineWidth: 2, fraction: ring.fraction, color: ring.color)
            }
            if alertLevel != .none {
                drawAlertDot(alertLevel, at: NSPoint(x: width - 4, y: 14))
            }
            return true
        }
    }

    private static func makeNumberedRingsImage(
        rings: [(fraction: Double?, color: NSColor)],
        alertLevel: MenuBarAlertLevel
    ) -> NSImage {
        let diameter: CGFloat = 18
        let spacing: CGFloat = 4
        let width = CGFloat(rings.count) * (diameter + spacing) - spacing + 2
        return NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            for (index, ring) in rings.enumerated() {
                let center = NSPoint(x: 1 + diameter / 2 + CGFloat(index) * (diameter + spacing), y: 10)
                drawRing(center: center, diameter: diameter, lineWidth: 1.8, fraction: ring.fraction, color: ring.color)

                let number = formattedRingNumber(ring.fraction)
                let fontSize: CGFloat = number.count >= 3 ? 6.5 : 8
                drawCenteredNumber(number, fontSize: fontSize, color: ring.color, center: center)
            }
            if alertLevel != .none {
                drawAlertDot(alertLevel, at: NSPoint(x: width - 4, y: 16))
            }
            return true
        }
    }

    private static func makeDualRingsImage(
        rings: [DualRingItem],
        alertLevel: MenuBarAlertLevel,
        increaseContrast: Bool
    ) -> NSImage {
        let diameter: CGFloat = 20
        let spacing: CGFloat = 4
        let outerLineWidth: CGFloat = 1.25
        let gap: CGFloat = 1
        let innerLineWidth: CGFloat = 1.25
        let innerDiameter = diameter - 2 * (outerLineWidth + gap)
        let height: CGFloat = 22
        let width = CGFloat(rings.count) * (diameter + spacing) - spacing + 2
        let innerAlpha: CGFloat = increaseContrast ? 1 : 0.75
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            for (index, ring) in rings.enumerated() {
                let center = NSPoint(x: 1 + diameter / 2 + CGFloat(index) * (diameter + spacing), y: height / 2)
                if let fiveHour = ring.fiveHour, let weekly = ring.weekly {
                    drawRing(center: center, diameter: diameter, lineWidth: outerLineWidth, fraction: fiveHour, color: ring.color, alpha: 1)
                    drawRing(center: center, diameter: innerDiameter, lineWidth: innerLineWidth, fraction: weekly, color: ring.color, alpha: innerAlpha)
                } else {
                    drawRing(center: center, diameter: diameter, lineWidth: outerLineWidth, fraction: ring.bottleneck, color: ring.color, alpha: 1)
                }

                let number = formattedRingNumber(ring.bottleneck)
                let fontSize: CGFloat = number.count >= 3 ? 6 : 7.5
                drawCenteredNumber(number, fontSize: fontSize, color: ring.color, center: center)
            }
            if alertLevel != .none {
                drawAlertDot(alertLevel, at: NSPoint(x: width - 4, y: height - 4))
            }
            return true
        }
    }

    private static func formattedRingNumber(_ fraction: Double?) -> String {
        fraction.map { MetricFormatters.formatPercent($0).replacingOccurrences(of: "%", with: "") } ?? "—"
    }

    private static func drawCenteredNumber(_ number: String, fontSize: CGFloat, color: NSColor, center: NSPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: color
        ]
        let textSize = (number as NSString).size(withAttributes: attributes)
        (number as NSString).draw(
            at: NSPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2),
            withAttributes: attributes
        )
    }

    private static func drawRing(
        center: NSPoint,
        diameter: CGFloat,
        lineWidth: CGFloat,
        fraction: Double?,
        color: NSColor,
        alpha: CGFloat = 1
    ) {
        let radius = (diameter - lineWidth) / 2
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = lineWidth
        color.withAlphaComponent(0.28 * alpha).setStroke()
        track.stroke()

        guard let fraction, fraction > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: 90,
            endAngle: 90 - 360 * CGFloat(min(fraction, 1)),
            clockwise: true
        )
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        color.withAlphaComponent(alpha).setStroke()
        arc.stroke()
    }

    private static func makeLogoGaugeImage(fraction: Double?, alertLevel: MenuBarAlertLevel) -> NSImage {
        let hasAlertDot = alertLevel != .none
        let segmentCount = 16
        let litCount = Int(((fraction ?? 0) * Double(segmentCount)).rounded())
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let baseColor: NSColor = hasAlertDot ? .labelColor : .black
            let center = NSPoint(x: 9, y: 9)
            for index in 0..<segmentCount {
                let angle = (90 - (Double(index) + 0.5) * 360 / Double(segmentCount)) * .pi / 180
                let direction = NSPoint(x: cos(angle), y: sin(angle))
                let segment = NSBezierPath()
                segment.move(to: NSPoint(x: center.x + direction.x * 4.6, y: center.y + direction.y * 4.6))
                segment.line(to: NSPoint(x: center.x + direction.x * 7.4, y: center.y + direction.y * 7.4))
                segment.lineWidth = 1.7
                segment.lineCapStyle = .round
                baseColor.withAlphaComponent(index < litCount ? 1 : 0.3).setStroke()
                segment.stroke()
            }
            if hasAlertDot {
                drawAlertDot(alertLevel, at: NSPoint(x: 14, y: 14))
            }
            return true
        }
        image.isTemplate = !hasAlertDot
        return image
    }

    private static func drawAlertDot(_ level: MenuBarAlertLevel, at origin: NSPoint) {
        let color: NSColor = level == .red ? .systemRed : .systemOrange
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: origin.x, y: origin.y, width: 4, height: 4)).fill()
    }
}


import AppKit
import QuotaCore

struct MenuBarContent {
    let providerFractions: [VisualProviderGroup: Double]
    let averageFraction: Double?
    let todayTokens: Int64?
    let alertLevel: MenuBarAlertLevel
}

enum MenuBarIconRenderer {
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
        case .logoAndTokens:
            return makeLogoGaugeImage(fraction: content.averageFraction, alertLevel: content.alertLevel)
        }
    }

    static func title(for mode: MenuBarMode, content: MenuBarContent) -> String {
        let averageText = MetricFormatters.formatPercent(content.averageFraction)
        switch mode {
        case .providerRings:
            return averageText
        case .numberedRings:
            return ""
        case .logoAndTokens:
            let todayTokens = content.todayTokens.map { MetricFormatters.formatTokens($0) } ?? "—"
            return "\(averageText) · \(todayTokens)"
        }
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

                let number = ring.fraction.map { MetricFormatters.formatPercent($0).replacingOccurrences(of: "%", with: "") } ?? "—"
                let fontSize: CGFloat = number.count >= 3 ? 6.5 : 8
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
                    .foregroundColor: ring.color
                ]
                let textSize = (number as NSString).size(withAttributes: attributes)
                (number as NSString).draw(
                    at: NSPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2),
                    withAttributes: attributes
                )
            }
            if alertLevel != .none {
                drawAlertDot(alertLevel, at: NSPoint(x: width - 4, y: 16))
            }
            return true
        }
    }

    private static func drawRing(center: NSPoint, diameter: CGFloat, lineWidth: CGFloat, fraction: Double?, color: NSColor) {
        let radius = (diameter - lineWidth) / 2
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = lineWidth
        color.withAlphaComponent(0.28).setStroke()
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
        color.setStroke()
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


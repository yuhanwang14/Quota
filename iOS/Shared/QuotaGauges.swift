import SwiftUI
import WidgetKit

enum QuotaFraction {
    static func clamped(_ fraction: Double?) -> Double {
        guard let fraction, fraction.isFinite else {
            return 0
        }
        return min(max(fraction, 0), 1)
    }
}

struct QuotaRing: View {
    let fraction: Double?
    let tint: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: QuotaFraction.clamped(fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(lineWidth / 2)
    }
}

struct QuotaBar: View {
    let fraction: Double?
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let filled = QuotaFraction.clamped(fraction)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(tint.opacity(0.18))
                if filled > 0 {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, proxy.size.width * filled))
                        .widgetAccentable()
                }
            }
        }
        .frame(height: height)
    }
}

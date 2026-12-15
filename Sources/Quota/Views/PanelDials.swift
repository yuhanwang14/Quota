import QuotaCore
import QuotaDesign
import SwiftUI

struct PanelDials: View {
    let readings: [VisualProviderGroup: GroupQuotaReading]
    let direction: QuotaDisplayDirection
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: QuotaStyle.medium) {
            ForEach(CompanionSnapshotProjector.ringGroups, id: \.family) { entry in
                let reading = readings[entry.group]
                let bottleneck = reading.map { direction == .remaining ? $0.bottleneck : 1 - $0.bottleneck }
                let fiveHour: Double? = if let reading, reading.showsDualLayer, let value = reading.fiveHour {
                    direction == .remaining ? value : 1 - value
                } else {
                    nil
                }
                let weekly: Double? = if let reading, reading.showsDualLayer, let value = reading.weekly {
                    direction == .remaining ? value : 1 - value
                } else {
                    nil
                }
                let alert = MenuBarAlertLevel(remainingFraction: reading?.bottleneck)
                QuotaInstrument(
                    family: entry.family,
                    fraction: bottleneck,
                    fiveHourFraction: fiveHour,
                    weeklyFraction: weekly,
                    alert: CompanionAlertLevel(alert),
                    compact: true,
                    direction: direction.displayTitle(locale: locale)
                )
                .frame(width: 72)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }
}

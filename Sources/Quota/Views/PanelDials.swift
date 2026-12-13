import QuotaCore
import QuotaDesign
import SwiftUI

struct PanelDials: View {
    let fractions: [VisualProviderGroup: Double]
    let direction: QuotaDisplayDirection

    var body: some View {
        HStack(spacing: QuotaStyle.medium) {
            ForEach(CompanionSnapshotProjector.ringGroups, id: \.family) { entry in
                let fraction = fractions[entry.group]
                let remaining = fraction.map { direction == .remaining ? $0 : 1 - $0 }
                let alert = MenuBarAlertLevel(remainingFraction: remaining)
                QuotaInstrument(
                    family: entry.family, fraction: fraction,
                    alert: CompanionAlertLevel(alert), compact: true, direction: direction.displayTitle
                )
                .frame(width: 72)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }
}

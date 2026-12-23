import QuotaShared
import SwiftUI

private enum FamilyUsageMode: String, CaseIterable {
    case ranking, share, cards

    var title: LocalizedStringKey {
        switch self {
        case .ranking: "design.families.ranking"
        case .share: "design.families.share"
        case .cards: "design.families.cards"
        }
    }

    var shortTitle: LocalizedStringKey {
        switch self {
        case .ranking: "design.families.ranking.short"
        case .share: "design.families.share.short"
        case .cards: "design.families.cards.short"
        }
    }

    var symbol: String {
        switch self {
        case .ranking: "list.number"
        case .share: "chart.pie"
        case .cards: "square.grid.2x2"
        }
    }
}

#if !os(watchOS)
public struct FamilyLayoutMenu: View {
    @AppStorage("familyUsageMode") private var mode: FamilyUsageMode = .ranking

    public init() {}

    public var body: some View {
        Menu {
            Picker(selection: $mode) {
                ForEach(FamilyUsageMode.allCases, id: \.self) { option in
                    Label { Text(option.title, bundle: .module) } icon: { Image(systemName: option.symbol) }
                        .tag(option)
                }
            } label: {
                Text("design.families.layout", bundle: .module)
            }
            .pickerStyle(.inline)
        } label: {
            #if os(macOS)
            Text(mode == .share ? mode.title : mode.shortTitle, bundle: .module)
                .font(.subheadline.weight(.medium))
            #else
            HStack(spacing: 6) {
                Text(mode == .share ? mode.title : mode.shortTitle, bundle: .module)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            #endif
        }
        #if os(macOS)
        .controlSize(.small)
        .menuIndicator(.visible)
        .fixedSize()
        #else
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .tint(.primary)
        #endif
        .accessibilityLabel(Text("design.families.layout", bundle: .module))
        .accessibilityValue(Text(mode.title, bundle: .module))
    }
}
#endif

public struct FamilyUsageBreakdown: View {
    private let distribution: FamilyUsageDistribution
    private let selection: CompanionModelFamily?
    private let open: ((FamilyUsage) -> Void)?
    private let showsCardBar: Bool
    private let showsHeader: Bool
    private let period: Text?

    #if os(watchOS)
    @State private var choosingMode = false
    #endif
    @AppStorage("familyUsageMode") private var mode: FamilyUsageMode = .ranking
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    public init(
        totals: [FamilyUsage],
        selection: CompanionModelFamily? = nil,
        showsCardBar: Bool = false,
        showsHeader: Bool = true,
        period: Text? = nil,
        open: ((FamilyUsage) -> Void)? = nil
    ) {
        self.distribution = FamilyUsageDistribution(totals)
        self.selection = selection
        self.showsCardBar = showsCardBar
        self.showsHeader = showsHeader
        self.period = period
        self.open = open
    }

    public var body: some View {
        if distribution.cards.count == 1, let item = distribution.cards.first {
            VStack(alignment: .leading, spacing: 0) {
                if showsHeader, let period {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("design.families.title", bundle: .module).font(.headline)
                        period.font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                singleFamily(item)
            }
        } else if !distribution.ranked.isEmpty {
            VStack(alignment: .leading, spacing: headerSpacing) {
                if showsHeader { header }
                switch mode {
                case .ranking:
                    FamilyUsageRows(entries: distribution.ranked, ranked: true, selection: selection, open: open)
                case .share:
                    FamilyShareView(distribution: distribution, selection: selection, open: open)
                case .cards:
                    if showsCardBar { shareBar }
                    FamilyUsageGrid(totals: distribution.cards, selection: selection, open: open)
                }
            }
            .animation(reduceMotion ? nil : QuotaStyle.transition, value: mode)
            #if os(iOS)
            .sensoryFeedback(.selection, trigger: mode)
            #endif
        }
    }

    private var headerSpacing: CGFloat {
        #if os(watchOS)
        4
        #else
        QuotaStyle.small
        #endif
    }

    private func singleFamily(_ item: FamilyUsage) -> some View {
        let name = item.family.displayName(locale: locale)
        let selected = selection == item.family
        let tokens = Text(verbatim: MetricFormatters.formatTokens(item.tokens)).font(QuotaStyle.number(.body))
        return FamilyUsageAction(item: item, selected: selected, open: open) {
            HStack(spacing: 6) {
                ModelBrandMark(item.family, size: 20)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(verbatim: name).fixedSize()
                        Spacer(minLength: 0)
                        tokens.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name)
                        tokens
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if open != nil {
                    Image(systemName: selected ? "checkmark" : "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.body.weight(.medium))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AppLocalization.format(
                "design.families.single", bundle: .module, locale: locale, name, MetricFormatters.formatTokensExact(item.tokens)
            ))
        }
    }

    private var header: some View {
        #if os(watchOS)
        Button {
            choosingMode = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: mode.symbol)
                Text(mode.shortTitle, bundle: .module)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.quaternary, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("design.families.layout", bundle: .module))
        .accessibilityValue(Text(mode.title, bundle: .module))
        .sheet(isPresented: $choosingMode) {
            NavigationStack {
                List(FamilyUsageMode.allCases, id: \.self) { option in
                    Button {
                        mode = option
                        choosingMode = false
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: option.symbol)
                            Text(option.shortTitle, bundle: .module)
                            Spacer(minLength: 0)
                            if mode == option { Image(systemName: "checkmark") }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(option.title, bundle: .module))
                    .accessibilityAddTraits(mode == option ? .isSelected : [])
                }
                .navigationTitle(Text("design.families.layout.short", bundle: .module))
            }
        }
        #else
        let title = HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("design.families.title", bundle: .module)
                .font(.headline)
            if let period {
                period.font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                FamilyLayoutMenu().fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("design.families.title", bundle: .module)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let period { period.font(.subheadline).foregroundStyle(.secondary) }
                FamilyLayoutMenu()
            }
        }
        #endif
    }

    private var shareBar: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(distribution.cards) { item in
                    if let entry = distribution.ranked.first(where: { $0.id == item.family }) {
                        item.family.color.frame(width: proxy.size.width * entry.share)
                            .help(Text(verbatim: "\(item.family.displayName(locale: locale)) · \(entry.percentage)"))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

struct FamilyUsageAction<Content: View>: View {
    let item: FamilyUsage
    let selected: Bool
    let open: ((FamilyUsage) -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        if let open {
            Button { open(item) } label: { content }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            content
        }
    }
}

private struct FamilyUsageRows: View {
    let entries: [FamilyUsageDistribution.Entry]
    let ranked: Bool
    let selection: CompanionModelFamily?
    let open: ((FamilyUsage) -> Void)?

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var logoSize: CGFloat = 18

    var body: some View {
        VStack(spacing: 0) {
            ForEach(entries) { entry in
                let selected = entry.id == selection
                FamilyUsageAction(item: entry.usage, selected: selected, open: open) {
                    row(entry)
                        .padding(.horizontal, 5)
                        #if os(watchOS)
                        .padding(.vertical, 3)
                        .frame(minHeight: 42)
                        #else
                        .padding(.vertical, ranked ? 6 : 4)
                        #if os(iOS)
                        .frame(minHeight: 44)
                        #endif
                        #endif
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if selected {
                                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                                shape.fill(entry.id.color.opacity(0.11))
                                shape.strokeBorder(entry.id.color, lineWidth: 1)
                            }
                        }
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(AppLocalization.format(
                            "design.families.reading", bundle: .module, locale: locale,
                            Int64(entry.rank), entry.id.displayName(locale: locale),
                            MetricFormatters.formatTokensExact(entry.usage.tokens), entry.percentage
                        ))
                }
            }
        }
    }

    private func row(_ entry: FamilyUsageDistribution.Entry) -> some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ViewThatFits(in: .horizontal) {
                #if !os(watchOS)
                HStack(spacing: 7) {
                    label(entry).fixedSize()
                    Spacer(minLength: 2)
                    values(entry).fixedSize()
                }
                #endif
                VStack(alignment: .leading, spacing: 2) {
                    label(entry)
                    values(entry)
                }
            }
            if ranked {
                GeometryReader { proxy in
                    Capsule().fill(.quaternary)
                        .overlay(alignment: .leading) {
                            Capsule().fill(entry.id.color)
                                .frame(width: max(1, proxy.size.width * entry.share))
                        }
                }
                .frame(height: 4)
            }
        }
    }

    private var rowSpacing: CGFloat {
        #if os(watchOS)
        2
        #else
        5
        #endif
    }

    private func label(_ entry: FamilyUsageDistribution.Entry) -> some View {
        HStack(spacing: 6) {
            if ranked {
                Text(verbatim: String(entry.rank))
                    .font(QuotaStyle.number(.caption))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: min(logoSize, 26))
            } else {
                Circle().fill(entry.id.color).frame(width: 8, height: 8)
            }
            ModelBrandMark(entry.id, size: min(logoSize, 26))
            Text(verbatim: entry.id.displayName(locale: locale))
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func values(_ entry: FamilyUsageDistribution.Entry) -> some View {
        HStack(spacing: 7) {
            Text(verbatim: MetricFormatters.formatTokens(entry.usage.tokens))
                .font(QuotaStyle.number(.subheadline))
            Spacer(minLength: 1)
            Text(verbatim: "<0.01%")
                .hidden()
                .overlay(alignment: .trailing) {
                    Text(verbatim: entry.percentage)
                }
                .font(QuotaStyle.number(.footnote))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

private struct FamilyShareView: View {
    let distribution: FamilyUsageDistribution
    let selection: CompanionModelFamily?
    let open: ((FamilyUsage) -> Void)?

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    @State private var inspected: CompanionModelFamily?

    private var current: FamilyUsageDistribution.Entry? {
        distribution.ranked.first { $0.id == focus } ?? distribution.ranked.first
    }

    private var focus: CompanionModelFamily? {
        let current = inspected ?? selection
        return distribution.ranked.contains { $0.id == current } ? current : nil
    }

    var body: some View {
        #if os(watchOS)
        VStack(spacing: 6) {
            if size >= .xxLarge, let current {
                VStack(spacing: 0) {
                    Text(verbatim: current.id.displayName(locale: locale))
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: current.percentage).font(QuotaStyle.number(.headline))
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                ring(diameter: 78, showsReading: false)
            } else {
                ViewThatFits(in: .horizontal) {
                    ring(diameter: 126).frame(minWidth: 192)
                    ring(diameter: 110).frame(minWidth: 170)
                    ring(diameter: 88)
                }
            }
            legend
        }
        #else
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 24) {
                ring(diameter: 184)
                legend.frame(minWidth: 306)
            }
            .frame(minWidth: 514)
            VStack(spacing: 8) {
                ring(diameter: 150)
                legend
            }
        }
        #endif
    }

    private var legend: some View {
        FamilyUsageRows(entries: distribution.ranked, ranked: false, selection: focus) { item in
            if let open {
                open(item)
            } else {
                inspected = inspected == item.family ? nil : item.family
            }
        }
    }

    private func ring(diameter: CGFloat, showsReading: Bool = true) -> some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = size.width * 0.411
                for entry in distribution.ranked where !entry.sector.isEmpty {
                    let gap = distribution.ranked.count == 1 ? 0 : min(0.002, entry.share * 0.04)
                    var arc = Path()
                    arc.addArc(
                        center: center, radius: radius,
                        startAngle: .degrees((entry.sector.lowerBound + gap) * 360 - 90),
                        endAngle: .degrees((entry.sector.upperBound - gap) * 360 - 90),
                        clockwise: false
                    )
                    let width = size.width * (focus == entry.id ? 0.174 : 0.138)
                    context.stroke(arc, with: .color(entry.id.color), lineWidth: width)
                }
            }
            if let current, showsReading {
                VStack(spacing: 2) {
                    ModelBrandMark(current.id, size: diameter * 0.15)
                    Text(verbatim: current.percentage)
                        .font(.system(size: diameter * 0.15, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(verbatim: current.id.displayName(locale: locale))
                        .font(.system(size: max(11, diameter * 0.095)))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: diameter * 0.59, height: diameter * 0.59)
            } else if let current {
                ModelBrandMark(current.id, size: diameter * 0.32)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onTapGesture { point in
            if let entry = entry(at: point, diameter: diameter) ?? current {
                if let open {
                    open(entry.usage)
                } else {
                    inspected = inspected == entry.id ? nil : entry.id
                }
            }
        }
        #if os(macOS)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                let family = entry(at: point, diameter: diameter)?.id
                if family != inspected { inspected = family }
            case .ended: inspected = nil
            }
        }
        #endif
        .accessibilityHidden(true)
    }

    private func entry(at point: CGPoint, diameter: CGFloat) -> FamilyUsageDistribution.Entry? {
        let x = point.x - diameter / 2
        let y = point.y - diameter / 2
        guard hypot(x, y) >= diameter * 0.31 else { return nil }
        let turn = atan2(x, -y) / (2 * .pi)
        return distribution.entry(atTurn: turn < 0 ? turn + 1 : turn)
    }
}

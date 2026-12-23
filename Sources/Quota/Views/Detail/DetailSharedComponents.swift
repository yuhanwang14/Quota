import Charts
import QuotaCore
import QuotaDesign
import SwiftUI

struct AllHistoryActivity<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(.top, 8)
        } label: {
            Text("detail.source.all_history_activity", tableName: "Detail", bundle: .module)
                .font(.headline)
        }
    }
}

struct DetailPageScaffold<HeaderAccessory: View, Content: View>: View {
    let title: LocalizedStringResource
    let subtitle: String?
    @ViewBuilder let headerAccessory: HeaderAccessory
    @ViewBuilder let content: Content

    init(
        title: LocalizedStringResource,
        subtitle: String? = nil,
        @ViewBuilder headerAccessory: () -> HeaderAccessory = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 22, weight: .bold))
            if let subtitle, !subtitle.isEmpty {
                Text(verbatim: subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: QuotaStyle.inset) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        pageTitle.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        headerAccessory.fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        pageTitle
                        headerAccessory
                    }
                }

                content
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DetailCard<Content: View>: View {
    let reduceTransparency: Bool
    @ViewBuilder let content: Content

    var body: some View {
        TonalCard(reduceTransparency: reduceTransparency, padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)) {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct DetailStatCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    let reduceTransparency: Bool
    var tooltip: String? = nil

    var body: some View {
        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(value)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .hoverCard(tooltip ?? "")
    }
}

struct DetailNoticeBanner: View {
    let message: String
    let systemImage: String
    let tint: Color
    let reduceTransparency: Bool
    var actionTitle: LocalizedStringResource? = nil
    var action: (() -> Void)? = nil

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)

            Text(verbatim: QuotaL10n.localizeSanitized(message, locale: locale))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(reduceTransparency ? 0.14 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 0.5)
        )
    }
}

struct DetailSourcePlaceholder: View {
    let isRefreshing: Bool
    let error: SourceError?
    let emptyMessage: String
    let reduceTransparency: Bool
    let onRetry: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        DetailCard(reduceTransparency: reduceTransparency) {
            HStack(spacing: 10) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                    Text("detail.common.loading_data", tableName: "Detail", bundle: .module)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                } else if let error {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(verbatim: error.displayShortDescription(locale: locale))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: onRetry) {
                        Text("detail.common.retry", tableName: "Detail", bundle: .module)
                    }
                    .controlSize(.small)
                } else {
                    Text(verbatim: emptyMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

enum DetailFormatting {
    static let utcFullDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func formatUTCYearMonth(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle.dateTime.year(.twoDigits).month(.abbreviated)
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        style.locale = locale
        return date.formatted(style)
    }

    static func formatLocalDateTime(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle.dateTime.year().month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute().second()
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = .current
        style.locale = locale
        return date.formatted(style)
    }

    static func formatShortFullDate(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle.dateTime.year().month(.abbreviated).day()
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        style.locale = locale
        return date.formatted(style)
    }

    static func formatSpanDate(_ ymd: String, isUTC: Bool, locale: Locale) -> String {
        guard let date = DateParsingHelper.parseYMD(ymd) else { return ymd }
        var style = Date.FormatStyle.dateTime.year().month(.abbreviated).day()
        style.calendar = Calendar(identifier: .gregorian)
        style.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        style.locale = locale
        return date.formatted(style)
    }

    static func parseYearMonthUTC(_ ym: String) -> Date? {
        DateParsingHelper.parseYMD("\(ym)-01")
    }

    static func formatSpanBadge(_ span: DateSpan?, isUTC: Bool, locale: Locale) -> String {
        guard let span else {
            return QuotaL10n.string("detail.common.no_dates", table: "Detail", locale: locale)
        }
        let today = isUTC
            ? utcFullDateFormatter.string(from: Date())
            : DateParsingHelper.localFullDateString(from: Date())
        let startText = formatSpanDate(span.start, isUTC: isUTC, locale: locale)
        if span.end == today {
            return QuotaL10n.format("detail.common.span_to_present", table: "Detail", locale: locale, startText)
        }
        let endText = formatSpanDate(span.end, isUTC: isUTC, locale: locale)
        return QuotaL10n.format("detail.common.span_range", table: "Detail", locale: locale, startText, endText)
    }
}

import Charts
import QuotaCore
import SwiftUI

struct DetailPageScaffold<HeaderAccessory: View, Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let headerAccessory: HeaderAccessory
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder headerAccessory: () -> HeaderAccessory = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 20, weight: .semibold))
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 8)

                    headerAccessory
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
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(PanelMetrics.cardFillOpacity(reduceTransparency: reduceTransparency)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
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
                    Text(subtitle)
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
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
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

    var body: some View {
        DetailCard(reduceTransparency: reduceTransparency) {
            HStack(spacing: 10) {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在读取数据…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                } else if let error {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error.shortChineseDescription)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重试", action: onRetry)
                        .controlSize(.small)
                } else {
                    Text(emptyMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

enum DetailFormatting {
    static let utcMonthDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "M/d"
        return formatter
    }()

    static let utcYearMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yy/MM"
        return formatter
    }()

    static let utcFullDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let localDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func parseYearMonthUTC(_ ym: String) -> Date? {
        DateParsingHelper.parseYMD("\(ym)-01")
    }

    static func formatSpanBadge(_ span: DateSpan?, isUTC: Bool) -> String {
        guard let span else { return "暂无日期" }
        let today = isUTC
            ? utcFullDateFormatter.string(from: Date())
            : DateParsingHelper.localFullDateString(from: Date())
        if span.end == today {
            return "\(span.start) 至今"
        }
        return "\(span.start) – \(span.end)"
    }
}

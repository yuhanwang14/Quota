import QuotaShared
import SwiftUI
import WidgetKit

@main
struct QuotaWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuotaWidget()
        UsageWidget()
        PeriodControl()
        WidgetPrivacyControl()
        #if os(iOS)
        UsageControl()
        QuotaActivityWidget()
        #endif
    }
}

private var supportedSizes: [WidgetFamily] {
    #if os(iOS)
    [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
    #else
    [.systemSmall, .systemMedium, .systemLarge]
    #endif
}

struct QuotaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuotaWidget", provider: QuotaTimelineProvider()) { entry in
            GlanceView(entry: entry, destination: .quota)
        }
        .configurationDisplayName("剩余额度")
        .description("Claude、GPT 与 Gemini 的剩余额度")
        .supportedFamilies(supportedSizes)
    }
}

struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuotaUsage", provider: QuotaTimelineProvider()) { entry in
            GlanceView(entry: entry, destination: .usage)
        }
        .configurationDisplayName("用量趋势")
        .description("Token、请求数、缓存命中率和近七天趋势")
        .supportedFamilies(supportedSizes)
    }
}

struct GlanceView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuotaEntry
    let destination: GlanceDestination

    var body: some View {
        Group {
            if entry.hidden {
                Label("已隐藏", systemImage: "eye.slash")
                    .font(.caption)
            } else if let snapshot = entry.snapshot {
                Group {
                    if destination == .quota {
                        QuotaWidgetView(entry: entry)
                    } else {
                        UsageWidgetView(snapshot: snapshot, now: entry.date, weekly: entry.weekly)
                    }
                }
                .privacySensitive()
            } else {
                NotSyncedView(family: family)
            }
        }
        .widgetURL(destination == .usage && entry.weekly ? GlanceDestination.week.url : destination.url)
        .containerBackground(.fill.tertiary, for: .widget)
        .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
    }
}

private struct WidgetLocaleModifier: ViewModifier {
    let languageCode: String?

    func body(content: Content) -> some View {
        if let languageCode {
            content.environment(\.locale, Locale(identifier: languageCode))
        } else {
            content
        }
    }
}

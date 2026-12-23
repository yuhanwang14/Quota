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
        .configurationDisplayName("widget.quota.display_name")
        .description("widget.quota.description")
        .supportedFamilies(supportedSizes)
    }
}

struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuotaUsage", provider: QuotaTimelineProvider()) { entry in
            GlanceView(entry: entry, destination: .usage)
        }
        .configurationDisplayName("widget.usage.display_name")
        .description("widget.usage.description")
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
                ViewThatFits(in: .horizontal) {
                    Label("widget.state.hidden", systemImage: "eye.slash")
                    Image(systemName: "eye.slash").accessibilityLabel(Text("widget.state.hidden"))
                }
                .font(.caption)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .lineLimit(1)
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

struct WidgetLocaleModifier: ViewModifier {
    let languageCode: String?

    func body(content: Content) -> some View {
        if let languageCode {
            content.environment(\.locale, Locale(identifier: languageCode))
        } else {
            content
        }
    }
}

import AppIntents
import QuotaShared
import SwiftUI
import WidgetKit

enum WidgetOptions {
    private static var defaults: UserDefaults? {
        #if os(macOS)
        UserDefaults(suiteName: DesktopWidgetCache.group)
        #else
        UserDefaults(suiteName: CompanionCloudSchema.appGroupIdentifier)
        #endif
    }

    static var weekly: Bool {
        get { defaults?.bool(forKey: "weeklyWidgetUsage") ?? false }
        set { defaults?.set(newValue, forKey: "weeklyWidgetUsage") }
    }

    static var hidden: Bool {
        get { defaults?.bool(forKey: "hideWidgetMetrics") ?? false }
        set { defaults?.set(newValue, forKey: "hideWidgetMetrics") }
    }

    static var appLanguage: String? {
        guard let raw = defaults?.string(forKey: "appLanguage"), !raw.isEmpty else {
            return nil
        }
        return raw
    }
}

struct WidgetPrivacyControl: ControlWidget {
    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }
        func currentValue() async throws -> Bool { WidgetOptions.hidden }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "QuotaWidgetPrivacy", provider: Provider()) { hidden in
            ControlWidgetToggle(LocalizedStringResource("control.privacy.title"), isOn: hidden, action: HideWidgetMetrics()) { on in
                Label(on ? LocalizedStringResource("control.privacy.hidden") : LocalizedStringResource("control.privacy.visible"), systemImage: on ? "eye.slash.fill" : "eye")
            }
        }
        .displayName(LocalizedStringResource("control.privacy.title"))
        .description(LocalizedStringResource("control.privacy.description"))
    }
}

struct HideWidgetMetrics: SetValueIntent {
    static let title: LocalizedStringResource = "control.privacy.title"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @Parameter(title: "control.privacy.parameter.hide") var value: Bool

    func perform() async throws -> some IntentResult {
        WidgetOptions.hidden = value
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct PeriodControl: ControlWidget {
    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }
        func currentValue() async throws -> Bool { WidgetOptions.weekly }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "QuotaWidgetPeriod", provider: Provider()) { weekly in
            ControlWidgetToggle(LocalizedStringResource("control.period.toggle_title"), isOn: weekly, action: SetWidgetPeriod()) { enabled in
                Label(enabled ? LocalizedStringResource("control.period.seven_days") : LocalizedStringResource("control.period.today"), systemImage: enabled ? "calendar" : "sun.max")
            }
        }
        .displayName(LocalizedStringResource("control.period.display_name"))
        .description(LocalizedStringResource("control.period.description"))
    }
}

struct SetWidgetPeriod: SetValueIntent {
    static let title: LocalizedStringResource = "control.period.intent.title"
    @Parameter(title: "control.period.seven_days") var value: Bool

    func perform() async throws -> some IntentResult {
        WidgetOptions.weekly = value
        WidgetCenter.shared.reloadTimelines(ofKind: "QuotaUsage")
        return .result()
    }
}

#if os(iOS)
struct UsageControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "QuotaShowUsage") {
            ControlWidgetButton(action: ShowUsageIntent()) {
                Label(LocalizedStringResource("control.usage.button"), systemImage: "chart.bar.xaxis")
            }
        }
        .displayName(LocalizedStringResource("control.usage.display_name"))
        .description(LocalizedStringResource("control.usage.description"))
    }
}
#endif

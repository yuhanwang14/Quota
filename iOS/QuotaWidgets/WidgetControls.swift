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
            ControlWidgetToggle("隐藏小组件数据", isOn: hidden, action: HideWidgetMetrics()) { on in
                Label(on ? "已隐藏" : "可见", systemImage: on ? "eye.slash.fill" : "eye")
            }
        }
        .displayName("隐藏小组件数据")
        .description("切换这台设备上 Quota 小组件的数字显示。")
    }
}

struct HideWidgetMetrics: SetValueIntent {
    static let title: LocalizedStringResource = "隐藏小组件数据"
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
    @Parameter(title: "隐藏") var value: Bool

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
            ControlWidgetToggle("小组件用量周期", isOn: weekly, action: SetWidgetPeriod()) { enabled in
                Label(enabled ? "近 7 天" : "今日", systemImage: enabled ? "calendar" : "sun.max")
            }
        }
        .displayName("用量周期")
        .description("在今日与近 7 天之间切换用量小组件。")
    }
}

struct SetWidgetPeriod: SetValueIntent {
    static let title: LocalizedStringResource = "小组件显示近 7 天用量"
    @Parameter(title: "近 7 天") var value: Bool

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
                Label("今日用量", systemImage: "chart.bar.xaxis")
            }
        }
        .displayName("查看用量")
        .description("直接打开 Quota 的用量页。")
    }
}
#endif

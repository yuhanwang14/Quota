#if os(iOS)
import AppIntents
import Observation
import QuotaShared

@MainActor
@Observable
final class GlanceRouter {
    static let shared = GlanceRouter()
    var destination: GlanceDestination?
}

struct ShowUsageIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("intent.show_usage.title", table: "Shared")
    static var supportedModes: IntentModes { .foreground }

    @MainActor
    func perform() async throws -> some IntentResult {
        GlanceRouter.shared.destination = .usage
        return .result()
    }
}
#endif

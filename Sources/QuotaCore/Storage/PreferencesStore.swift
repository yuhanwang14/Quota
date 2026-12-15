import Foundation

public final class PreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let preferencesKey: String
    private let lock = NSLock()

    public init(suiteName: String? = nil, preferencesKey: String = "com.yuhanwang.quota.preferences") {
        self.defaults = suiteName.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        self.preferencesKey = preferencesKey
    }

    public func load() -> UserPreferences {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: preferencesKey) else {
            return UserPreferences()
        }
        guard var decoded = try? JSONDecoder().decode(UserPreferences.self, from: data) else {
            return UserPreferences()
        }
        let presence = try? JSONDecoder().decode(MigrationPresence.self, from: data)
        let hadValidRawKeys = presence?.ocxPollIntervalSeconds != nil
            && presence?.agyPollIntervalSeconds != nil
            && presence?.appLanguage != nil
        let didMigrateValues = decoded.migratePollIntervals()
        if didMigrateValues || !hadValidRawKeys {
            saveLocked(decoded)
        }
        return decoded
    }

    public func save(_ preferences: UserPreferences) {
        lock.lock()
        defer { lock.unlock() }
        saveLocked(preferences)
    }

    private func saveLocked(_ preferences: UserPreferences) {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: preferencesKey)
        }
    }

    private struct MigrationPresence: Decodable {
        let ocxPollIntervalSeconds: TimeInterval?
        let agyPollIntervalSeconds: TimeInterval?
        let appLanguage: AppLanguage?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.ocxPollIntervalSeconds = (try? c.decodeIfPresent(TimeInterval.self, forKey: .ocxPollIntervalSeconds)) ?? nil
            self.agyPollIntervalSeconds = (try? c.decodeIfPresent(TimeInterval.self, forKey: .agyPollIntervalSeconds)) ?? nil
            self.appLanguage = (try? c.decodeIfPresent(AppLanguage.self, forKey: .appLanguage)) ?? nil
        }

        private enum CodingKeys: String, CodingKey {
            case ocxPollIntervalSeconds
            case agyPollIntervalSeconds
            case appLanguage
        }
    }
}

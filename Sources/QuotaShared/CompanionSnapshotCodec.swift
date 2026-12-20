import Foundation

public enum CompanionSnapshotError: Error, Equatable, Sendable {
    case tooLarge(bytes: Int)
    case unsupportedSchema(version: Int)
    case invalidContent(field: String)
    case unreadablePayload
}

public enum CompanionSnapshotCodec {
    public static let maximumEncodedBytes = 512 * 1024
    public static let maximumAccounts = 64
    public static let maximumWindowsPerAccount = 6
    public static let maximumDailyPoints = 400
    static let legacyModelRows = 30
    public static let maximumModelRows = 512
    public static let maximumTextLength = 64

    private static let forbiddenFragments = ["@", "/Users/", "sk-", "****", "file://"]

    public static func encode(_ snapshot: CompanionSnapshot) throws -> Data {
        try validate(snapshot)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(snapshot)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data
        guard compressed.count <= maximumEncodedBytes else {
            throw CompanionSnapshotError.tooLarge(bytes: compressed.count)
        }
        return compressed
    }

    public static func decode(_ data: Data) throws -> CompanionSnapshot {
        guard data.count <= maximumEncodedBytes else {
            throw CompanionSnapshotError.tooLarge(bytes: data.count)
        }
        guard let json = try? (data as NSData).decompressed(using: .lzfse) as Data else {
            throw CompanionSnapshotError.unreadablePayload
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        struct VersionProbe: Decodable { let schemaVersion: Int }
        guard let probe = try? decoder.decode(VersionProbe.self, from: json) else {
            throw CompanionSnapshotError.unreadablePayload
        }
        guard probe.schemaVersion <= CompanionSnapshot.currentSchemaVersion else {
            throw CompanionSnapshotError.unsupportedSchema(version: probe.schemaVersion)
        }
        guard let snapshot = try? decoder.decode(CompanionSnapshot.self, from: json) else {
            throw CompanionSnapshotError.unreadablePayload
        }
        try validate(snapshot)
        return snapshot
    }

    public static func validate(_ snapshot: CompanionSnapshot) throws {
        for ring in snapshot.rings {
            try checkOptionalUnitFraction(ring.fiveHourRemaining, field: "ring.fiveHourRemaining")
            try checkOptionalUnitFraction(ring.weeklyRemaining, field: "ring.weeklyRemaining")
        }
        let accounts = snapshot.groups.flatMap(\.accounts)
        guard accounts.count <= maximumAccounts else {
            throw CompanionSnapshotError.invalidContent(field: "accounts")
        }
        for account in accounts {
            try checkText(account.id, field: "account.id")
            try checkText(account.name, field: "account.name")
            try checkOptionalText(account.poolLabel, field: "account.poolLabel")
            try checkOptionalText(account.slotTag, field: "account.slotTag")
            try checkOptionalText(account.planTitle, field: "account.planTitle")
            guard account.windows.count <= maximumWindowsPerAccount else {
                throw CompanionSnapshotError.invalidContent(field: "account.windows")
            }
            for window in account.windows {
                try checkText(window.label, field: "window.label")
                if let value = window.value {
                    guard value.isValid, window.remainingFraction == nil, !window.isDisabled else {
                        throw CompanionSnapshotError.invalidContent(field: "window.value")
                    }
                    if case .money(let amount) = value { try checkText(amount, field: "window.value") }
                }
            }
        }
        for summary in snapshot.usage {
            guard FamilyUsage.isValid(summary.fullFamilyUsage),
                  summary.extraFamilyTokens?.fits(summary.fullFamilyUsage) != false,
                  summary.daily.count <= maximumDailyPoints,
                  summary.models.count <= legacyModelRows,
                  (summary.additionalModels?.count ?? 0) <= maximumModelRows - summary.models.count else {
                throw CompanionSnapshotError.invalidContent(field: "usage")
            }
            for point in summary.daily {
                try checkText(point.date, field: "daily.date")
            }
            for model in summary.allModels {
                try checkText(model.displayName, field: "model.displayName")
            }
        }
        try checkText(snapshot.timeZoneIdentifier, field: "timeZoneIdentifier")
    }

    private static func checkOptionalUnitFraction(_ value: Double?, field: String) throws {
        guard let value else { return }
        guard value.isFinite, value >= 0, value <= 1 else {
            throw CompanionSnapshotError.invalidContent(field: field)
        }
    }

    private static func checkOptionalText(_ text: String?, field: String) throws {
        if let text {
            try checkText(text, field: field)
        }
    }

    static func checkText(_ text: String, field: String) throws {
        guard text.count <= maximumTextLength,
              !text.contains(where: \.isNewline),
              !forbiddenFragments.contains(where: { text.contains($0) })
        else {
            throw CompanionSnapshotError.invalidContent(field: field)
        }
    }
}

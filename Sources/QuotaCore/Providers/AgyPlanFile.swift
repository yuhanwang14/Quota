import Darwin
import Foundation

public struct AgyPlanRecord: Equatable, Sendable {
    public static let maximumFileSize = 4096
    public static let maximumPlanLength = 64

    public let plan: String
    public let maskedEmail: String

    public init?(jsonData: Data, account: String) {
        guard jsonData.count <= Self.maximumFileSize,
              let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              Set(object.keys) == ["account", "plan", "maskedEmail", "capturedAt"],
              object["account"] as? String == account,
              let plan = object["plan"] as? String,
              let maskedEmail = object["maskedEmail"] as? String,
              let capturedAt = object["capturedAt"] as? String,
              Self.isValidPlan(plan),
              Self.isValidMaskedEmail(maskedEmail),
              TimestampNormalizer.date(fromISO8601: capturedAt) != nil
        else {
            return nil
        }
        self.plan = TextSanitizer.sanitizeField(plan)
        self.maskedEmail = TextSanitizer.sanitizeField(maskedEmail)
    }

    public static func isValidMaskedEmail(_ value: String) -> Bool {
        value.wholeMatch(of: /[^@\s*]\*\*\*[^@\s*]?/) != nil
    }

    private static func isValidPlan(_ plan: String) -> Bool {
        let hasVisibleText = !plan.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasVisibleText && plan.count <= maximumPlanLength && !plan.contains(where: \.isNewline)
    }
}

enum AgyPlanFile {
    static func read(agyAccountsDirectory: String, account: String, discoveredAccounts: [AgyExtraAccount]) -> AgyPlanRecord? {
        let isDiscoveredExtraAccount = AgyAccountDiscovery.isValidAccountName(account)
            && discoveredAccounts.contains { $0.name == account }
        guard account == AgyAccountDiscovery.reservedPrimaryName || isDiscoveredExtraAccount else {
            return nil
        }
        let rootFD = Darwin.open(agyAccountsDirectory, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard rootFD >= 0 else { return nil }
        defer { Darwin.close(rootFD) }

        guard let stateFD = openComponent("state", in: rootFD, expectedType: S_IFDIR) else { return nil }
        defer { Darwin.close(stateFD) }
        guard let plansFD = openComponent("plans", in: stateFD, expectedType: S_IFDIR) else { return nil }
        defer { Darwin.close(plansFD) }
        guard let fileFD = openComponent("\(account).json", in: plansFD, expectedType: S_IFREG) else { return nil }
        defer { Darwin.close(fileFD) }

        guard let data = readCapped(fileFD) else { return nil }
        return AgyPlanRecord(jsonData: data, account: account)
    }

    private static func openComponent(_ name: String, in parentFD: Int32, expectedType: mode_t) -> Int32? {
        var linkStatus = stat()
        guard fstatat(parentFD, name, &linkStatus, AT_SYMLINK_NOFOLLOW) == 0,
              (linkStatus.st_mode & S_IFMT) == expectedType
        else {
            return nil
        }
        let typeFlag = expectedType == S_IFDIR ? O_DIRECTORY : O_NONBLOCK
        let fd = Darwin.openat(parentFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | typeFlag)
        guard fd >= 0 else { return nil }
        var openedStatus = stat()
        guard fstat(fd, &openedStatus) == 0,
              openedStatus.st_dev == linkStatus.st_dev,
              openedStatus.st_ino == linkStatus.st_ino
        else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }

    private static func readCapped(_ fd: Int32) -> Data? {
        var status = stat()
        guard fstat(fd, &status) == 0, status.st_size <= AgyPlanRecord.maximumFileSize else { return nil }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: AgyPlanRecord.maximumFileSize + 1)
        while data.count <= AgyPlanRecord.maximumFileSize {
            let count = Darwin.read(fd, &chunk, chunk.count)
            guard count >= 0 else { return nil }
            if count == 0 { return data }
            data.append(contentsOf: chunk[0..<count])
        }
        return nil
    }
}

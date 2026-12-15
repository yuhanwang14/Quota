import Darwin
import Foundation

public struct AgyExtraAccount: Equatable, Hashable, Sendable {
    public let name: String
    public let homeDirectory: String

    init(name: String, homeDirectory: String) {
        self.name = name
        self.homeDirectory = homeDirectory
    }

    public var label: String {
        Self.label(forName: name)
    }

    public static func label(forName name: String) -> String {
        TextSanitizer.sanitizeField("agy · \(name)")
    }

    var antigravityDirectory: String {
        (homeDirectory as NSString).appendingPathComponent(".gemini/antigravity-cli")
    }

    var summaryDatabasePath: String {
        (antigravityDirectory as NSString).appendingPathComponent("conversation_summaries.db")
    }

    var conversationsDirectory: String {
        (antigravityDirectory as NSString).appendingPathComponent("conversations")
    }
}

public struct AgyAccountDiscovery: Sendable {
    public static let reservedPrimaryName = "main"

    private let agyAccountsDirectory: String
    private let accountsDirectory: String

    public init(homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.agyAccountsDirectory = (homeDirectory as NSString).appendingPathComponent(".agy-accounts")
        self.accountsDirectory = (agyAccountsDirectory as NSString).appendingPathComponent("accounts")
    }

    public func extraAccounts() -> [AgyExtraAccount] {
        guard Self.isDirectoryAndNotSymlink(atPath: accountsDirectory) else {
            return []
        }
        let entryNames = (try? FileManager.default.contentsOfDirectory(atPath: accountsDirectory)) ?? []
        return entryNames
            .filter(Self.isValidAccountName)
            .sorted()
            .map { name in
                AgyExtraAccount(
                    name: name,
                    homeDirectory: (accountsDirectory as NSString).appendingPathComponent("\(name)/home")
                )
            }
            .filter(Self.hasNoSymlinkedDirectories)
    }

    public func planRecord(forAccount name: String) -> AgyPlanRecord? {
        if name == Self.reservedPrimaryName {
            return AgyPlanFile.read(agyAccountsDirectory: agyAccountsDirectory, account: name, discoveredAccounts: [])
        }
        guard Self.isValidAccountName(name),
              Self.isDirectoryAndNotSymlink(atPath: accountsDirectory)
        else {
            return nil
        }
        let account = AgyExtraAccount(
            name: name,
            homeDirectory: (accountsDirectory as NSString).appendingPathComponent("\(name)/home")
        )
        guard Self.hasNoSymlinkedDirectories(account) else {
            return nil
        }
        return AgyPlanFile.read(agyAccountsDirectory: agyAccountsDirectory, account: name, discoveredAccounts: [account])
    }

    public func planRecord(forAccount name: String, discoveredAccounts: [AgyExtraAccount]) -> AgyPlanRecord? {
        AgyPlanFile.read(agyAccountsDirectory: agyAccountsDirectory, account: name, discoveredAccounts: discoveredAccounts)
    }

    public static func isValidAccountName(_ name: String) -> Bool {
        name != reservedPrimaryName && name.wholeMatch(of: /[a-z0-9][a-z0-9_-]{0,31}/) != nil
    }

    private static func hasNoSymlinkedDirectories(_ account: AgyExtraAccount) -> Bool {
        let homeDirectory = account.homeDirectory as NSString
        return [
            homeDirectory.deletingLastPathComponent,
            account.homeDirectory,
            homeDirectory.appendingPathComponent(".gemini"),
            account.antigravityDirectory
        ].allSatisfy(isDirectoryAndNotSymlink)
    }

    private static func isDirectoryAndNotSymlink(atPath path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0 && (status.st_mode & S_IFMT) == S_IFDIR
    }
}

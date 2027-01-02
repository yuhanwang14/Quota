import Darwin
import Foundation
import QuotaShared

public actor ClientUsageReader {
    private struct Cached {
        let files: [ClientFiles.Fingerprint]
        let timeZone: TimeZone
        let sources: Set<DataSourceKind>
        let data: [DataSourceKind: ClientLedger]
    }

    private let home: String
    private var cache: [DataSourceKind: Cached] = [:]
    private var activityReader = ClaudeActivityReader()

    public init(homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        home = homeDirectory
    }

    public func readPriced(timeZone: TimeZone, disabled: Set<DataSourceKind>, using store: ExchangeRateStore) async -> ClientUsageHistory {
        await read(timeZone: timeZone, disabled: disabled).priced(using: store)
    }

    public func read(timeZone: TimeZone, disabled: Set<DataSourceKind> = []) -> ClientUsageHistory {
        let enabled = DataSourceKind.meteredClients.subtracting(disabled)
        var history = ClientUsageHistory(timeZone: timeZone)
        if enabled.contains(.claude) {
            history.claudeActivityDates = activityReader.read(home: home, timeZone: timeZone)
        } else {
            activityReader = ClaudeActivityReader()
        }
        for group in [DataSourceKind.claude, .pi, .vscode, .openCode, .ccSwitch] {
            let sources = enabled.intersection(group == .claude ? [.claude, .claudeDesktop] : [group])
            guard !sources.isEmpty else {
                cache.removeValue(forKey: group)
                continue
            }
            if Task.isCancelled { return history }
            let files = ClientFiles(home: home, group: group)
            let stamps = files.files.map(\.stamp)
            if let previous = cache[group], !files.incomplete, previous.files == stamps,
               previous.sources == sources, previous.timeZone == timeZone {
                history.ledgers.merge(previous.data) { _, latest in latest }
                continue
            }
            var fresh: [DataSourceKind: ClientLedger]
            switch group {
            case .claude, .pi:
                fresh = AssistantUsage.read(files, group: group, enabled: sources, timeZone: timeZone)
            case .vscode:
                fresh = [.vscode: VSCodeUsage.read(files, timeZone: timeZone)]
            case .openCode, .ccSwitch:
                fresh = [group: ClientDatabaseUsage.read(files, source: group, timeZone: timeZone)]
            default:
                continue
            }
            if Task.isCancelled { return history }
            if files.incomplete {
                for source in sources { fresh[source, default: ClientLedger()].incomplete = true }
            }
            if fresh.values.contains(where: \.incomplete) {
                cache.removeValue(forKey: group)
            } else {
                cache[group] = Cached(files: stamps, timeZone: timeZone, sources: sources, data: fresh)
            }
            history.ledgers.merge(fresh) { _, latest in latest }
        }
        return history
    }
}

struct ClientFiles {
    struct Fingerprint: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified: Int
        let nanos: Int
        let changed: Int
        let changeNanos: Int

        init(_ st: stat) {
            device = st.st_dev
            inode = st.st_ino
            size = st.st_size
            modified = st.st_mtimespec.tv_sec
            nanos = st.st_mtimespec.tv_nsec
            changed = st.st_ctimespec.tv_sec
            changeNanos = st.st_ctimespec.tv_nsec
        }
    }

    struct File {
        let folders: [String]
        let name: String
        let stamp: Fingerprint
    }

    private enum Level { case projects, project, subagents, sessions, session, workspaces, chat }
    private static let maxBytes = 64 * 1_024 * 1_024
    let home: String
    private(set) var files: [File] = []
    private(set) var incomplete = false
    private var entriesRemaining = 60_000

    init(home: String, group: DataSourceKind) {
        self.home = home
        switch group {
        case .claude: walk([".claude", "projects"], .projects)
        case .pi: walk([".pi", "agent", "sessions"], .sessions)
        case .vscode:
            let user = ["Library", "Application Support", "Code", "User"]
            walk(user + ["workspaceStorage"], .workspaces)
            walk(user + ["globalStorage", "emptyWindowChatSessions"], .chat)
        case .openCode: database([".local", "share", "opencode"], "opencode.db")
        case .ccSwitch: database([".cc-switch"], "cc-switch.db")
        default: break
        }
    }

    init(home: String, activitySource: ClaudeActivityReader.Source) {
        self.home = home
        switch activitySource {
        case .history: fixedFiles([".claude"], ["history.jsonl"])
        case .memory: database([".claude-mem"], "claude-mem.db")
        }
    }

    private mutating func database(_ path: [String], _ name: String) {
        fixedFiles(path, [name, name + "-wal"])
    }

    private mutating func fixedFiles(_ path: [String], _ names: [String]) {
        guard let dir = try? LocalFileGuard.openVerifiedDirectory(basePath: home, relativeComponents: path).get()
        else { return }
        defer { Darwin.close(dir.fd) }
        for leaf in names {
            var st = stat()
            if Darwin.fstatat(dir.fd, leaf, &st, AT_SYMLINK_NOFOLLOW) != 0 {
                if leaf == names.first { return }
                continue
            }
            guard (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1 else {
                incomplete = true
                files.removeAll()
                return
            }
            files.append(File(folders: path, name: leaf, stamp: Fingerprint(st)))
        }
    }

    private mutating func walk(_ path: [String], _ level: Level) {
        guard !Task.isCancelled, entriesRemaining > 0, files.count < 12_000 else { incomplete = true; return }
        guard let dir = try? LocalFileGuard.openVerifiedDirectory(basePath: home, relativeComponents: path).get()
        else { return }
        defer { Darwin.close(dir.fd) }
        guard let names = LocalFileGuard.listDirectoryEntries(fd: dir.fd, limit: entriesRemaining) else {
            incomplete = true
            return
        }
        entriesRemaining -= names.count
        for name in names.sorted() where !name.hasPrefix(".") && LocalFileGuard.isSafeSingleFilenameComponent(name) {
            guard !Task.isCancelled, files.count < 12_000 else { incomplete = true; return }
            var st = stat()
            guard Darwin.fstatat(dir.fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            if (st.st_mode & S_IFMT) == S_IFDIR {
                switch level {
                case .projects: walk(path + [name], .project)
                case .project: walk(path + [name, "subagents"], .subagents)
                case .sessions: walk(path + [name], .session)
                case .workspaces: walk(path + [name, "chatSessions"], .chat)
                default: break
                }
            } else if (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1, st.st_size > 0,
                      name.hasSuffix(".jsonl") || (level == .chat && name.hasSuffix(".json")) {
                if level == .workspaces || level == .projects { continue }
                if level == .subagents && !name.hasPrefix("agent-") { continue }
                guard st.st_size <= Self.maxBytes else { incomplete = true; continue }
                files.append(File(folders: path, name: name, stamp: Fingerprint(st)))
            }
        }
    }

    func forEachFile(_ consume: (Data, Bool) -> Void) -> Bool {
        var good = !incomplete
        var budget = 512 * 1_024 * 1_024
        for file in files.sorted(by: { $0.stamp.modified > $1.stamp.modified }) {
            guard !Task.isCancelled else { return false }
            guard file.stamp.size <= budget else { good = false; continue }
            guard let dir = try? LocalFileGuard.openVerifiedDirectory(
                basePath: home, relativeComponents: file.folders
            ).get() else { good = false; continue }
            defer { Darwin.close(dir.fd) }
            let limit = Int(file.stamp.size)
            budget -= limit
            guard let data = try? LocalFileGuard.readVerifiedRegularFile(
                inDirectoryFD: dir.fd, canonicalDirectory: dir.canonicalPath,
                fileName: file.name, maxBytes: limit, singleLinkOnly: true
            ).get(), data.count == limit else { good = false; continue }
            consume(data, file.name.hasSuffix(".jsonl"))
        }
        return good
    }

    static func lines(in data: Data, consume: (Data) -> Void) -> Bool {
        var offset = data.startIndex
        var good = true
        while offset < data.endIndex {
            guard !Task.isCancelled else { return false }
            let end = data[offset...].firstIndex(of: 10) ?? data.endIndex
            if end - offset > 4 * 1_024 * 1_024 {
                good = false
            } else if end > offset {
                consume(data[offset..<end])
            }
            offset = end + 1
        }
        return good
    }

    static func date(_ value: Int64?, zone: TimeZone) -> String? {
        guard let date = TimestampNormalizer.date(fromNumericInt: value) else { return nil }
        return day(date, zone: zone)
    }

    static func day(_ date: Date, zone: TimeZone) -> String? {
        guard date.timeIntervalSince1970 >= 946_684_800, date.timeIntervalSince1970 < 4_102_444_800 else { return nil }
        return TimestampNormalizer.dayString(from: date, timeZone: zone)
    }
}

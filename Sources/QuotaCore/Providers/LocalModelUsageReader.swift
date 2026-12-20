import Darwin
import Dispatch
import Foundation
import QuotaShared

public struct LocalModelLog: Equatable, Sendable {
    public let startedAt: Date
    public let updatedAt: Date
    public let days: [String: LocalModelMetrics]

    public let unassigned: LocalModelMetrics

    public init(startedAt: Date, updatedAt: Date, days: [String: LocalModelMetrics], unassigned: LocalModelMetrics = .init()) {
        self.unassigned = unassigned
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.days = days
    }
}

public actor LocalModelUsageReader {
    private static let logName = "api-service.log"
    private static let root = ["Library", "Application Support", "Qwen4-Local"]
    static let shards = [
        "Qwen4-35B-A3B-Unbound-Q5_K_M-00001-of-00002.gguf",
        "Qwen4-35B-A3B-Unbound-Q5_K_M-00002-of-00002.gguf"
    ]
    private static let scanLimit: Int64 = 64 * 1024 * 1024
    private let queue = DispatchSerialQueue(label: "com.yuhanwang.quota.local-model-usage", qos: .utility)
    private let home: URL
    private let cacheDirectory: URL
    private var previous: Checkpoint?

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    public init() {
        home = FileManager.default.homeDirectoryForCurrentUser
        cacheDirectory = SnapshotCacheStore().fileURL.deletingLastPathComponent()
    }

    init(home: URL, cacheDirectory: URL) {
        self.home = home
        self.cacheDirectory = cacheDirectory
    }

    private struct Selection: Decodable {
        let apiModel: String

        enum CodingKeys: String, CodingKey {
            case apiModel = "api_model"
        }
    }

    private var isInstalled: Bool {
        guard let bin = try? LocalFileGuard.openVerifiedDirectory(
            basePath: home.path, relativeComponents: Self.root + ["bin"]
        ).get() else { return false }
        defer { Darwin.close(bin.fd) }
        guard Self.trustedDirectory(bin.fd),
              Self.hasFile("splash", in: bin.fd, executable: true),
              Self.hasFile("selected.json", in: bin.fd),
              let contents = try? LocalFileGuard.readVerifiedRegularFile(
                inDirectoryFD: bin.fd, canonicalDirectory: bin.canonicalPath,
                fileName: "selected.json", maxBytes: 64 * 1024
              ).get(),
              let selection = try? JSONDecoder().decode(Selection.self, from: contents),
              selection.apiModel == ModelPriceCatalog.managedLocalModel,
              let models = try? LocalFileGuard.openVerifiedDirectory(
                basePath: home.path, relativeComponents: Self.root + ["models", "unbound"]
              ).get() else { return false }
        defer { Darwin.close(models.fd) }
        return Self.trustedDirectory(models.fd) && Self.shards.allSatisfy { Self.hasFile($0, in: models.fd) }
    }

    private static func hasFile(_ name: String, in directory: Int32, executable: Bool = false) -> Bool {
        var info = stat()
        return Darwin.fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0
            && trusted(info) && info.st_size > 0 && (!executable || info.st_mode & 0o100 != 0)
    }

    public func read(timeZone: TimeZone) async -> LocalModelLog? {
        guard !Task.isCancelled, getuid() == geteuid(), isInstalled,
              let directory = try? LocalFileGuard.openVerifiedDirectory(
                basePath: home.path, relativeComponents: Self.root + ["logs"]
              ).get() else { return nil }
        defer { Darwin.close(directory.fd) }

        var entry = stat()
        guard Self.trustedDirectory(directory.fd),
              Darwin.fstatat(directory.fd, Self.logName, &entry, AT_SYMLINK_NOFOLLOW) == 0,
              Self.trusted(entry) else { return nil }
        let fd = Darwin.openat(directory.fd, Self.logName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var info = stat()
        guard Darwin.fstat(fd, &info) == 0, Self.trusted(info),
              info.st_dev == entry.st_dev, info.st_ino == entry.st_ino,
              LocalFileGuard.pathFromFD(fd) == directory.canonicalPath + "/" + Self.logName else { return nil }
        let stamp = Stamp(info)
        let end = min(stamp.modified, Date())
        if let previous, previous.stamp == stamp, stamp.modified <= end,
           previous.zoneOffset == timeZone.secondsFromGMT(for: stamp.modified) {
            return LocalModelLog(startedAt: stamp.birth, updatedAt: end, days: previous.days, unassigned: previous.unassigned)
        }
        let saved = previous ?? Checkpoint.load(from: cacheDirectory)
        let prior = saved.flatMap { $0.reusable(fd: fd, stamp: stamp, end: end, timeZone: timeZone) ? $0 : nil }
        if let prior, prior.stamp == stamp {
            previous = prior
            return LocalModelLog(startedAt: stamp.birth, updatedAt: end, days: prior.days, unassigned: prior.unassigned)
        }

        let start = prior?.offset ?? 0
        var scanner = SplashLogScanner(offset: start, skipping: prior?.skipping ?? false)
        guard stamp.size - start <= Self.scanLimit,
              scanner.scan(fd: fd, size: stamp.size), !Task.isCancelled,
              Darwin.fstat(fd, &info) == 0, Stamp(info) == stamp,
              Darwin.fstatat(directory.fd, Self.logName, &entry, AT_SYMLINK_NOFOLLOW) == 0,
              Stamp(entry) == stamp else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var days = prior?.days ?? [:]
        var unassigned = prior?.unassigned ?? LocalModelMetrics()
        scanner.addDays(
            to: &days, unassigned: &unassigned, since: prior?.stamp.modified ?? stamp.birth,
            through: end, calendar: calendar
        )
        guard days.count <= SplashLogScanner.dayLimit else { return nil }
        let checkpoint = Checkpoint(
            stamp: stamp, zoneOffset: timeZone.secondsFromGMT(for: stamp.modified),
            offset: scanner.offset, skipping: scanner.skipping,
            first: prior?.first ?? scanner.first, last: scanner.last ?? prior?.last, days: days,
            unassigned: unassigned
        )
        previous = checkpoint
        checkpoint.save(to: cacheDirectory)
        return LocalModelLog(startedAt: stamp.birth, updatedAt: end, days: days, unassigned: unassigned)
    }

    private static func trusted(_ info: stat) -> Bool {
        info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o7022 == 0
            && info.st_uid == getuid() && info.st_nlink == 1 && info.st_size >= 0
    }

    private static func trustedDirectory(_ fd: Int32) -> Bool {
        var info = stat()
        return Darwin.fstat(fd, &info) == 0 && info.st_uid == getuid() && info.st_mode & 0o022 == 0
    }

    private struct Stamp: Codable, Equatable {
        let device: dev_t
        let inode: ino_t
        let birth: Date
        let modified: Date
        let changeSeconds: Int
        let changeNanoseconds: Int
        let size: Int64

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            let birthTime = info.st_birthtimespec
            birth = Date(timeIntervalSince1970: Double(birthTime.tv_sec) + Double(birthTime.tv_nsec) / 1e9)
            modified = LocalFileGuard.modificationDate(from: info)
            changeSeconds = info.st_ctimespec.tv_sec
            changeNanoseconds = info.st_ctimespec.tv_nsec
            size = info.st_size
        }
    }

    private struct Checkpoint: Codable {
        static let name = "local-model-history-v1.json"
        static let limit = 2 * 1024 * 1024
        let stamp: Stamp
        let zoneOffset: Int
        let offset: Int64
        let skipping: Bool
        let first: SplashLogScanner.Sample?
        let last: SplashLogScanner.Sample?
        let days: [String: LocalModelMetrics]
        let unassigned: LocalModelMetrics

        func reusable(fd: Int32, stamp current: Stamp, end: Date, timeZone: TimeZone) -> Bool {
            guard stamp.device == current.device, stamp.inode == current.inode, stamp.birth == current.birth,
                  stamp == current || (stamp.size < current.size && stamp.modified <= current.modified),
                  zoneOffset == timeZone.secondsFromGMT(for: stamp.modified),
                  (days.keys.max() ?? "") <= TimestampNormalizer.dayString(from: end, timeZone: timeZone),
                  SplashLogScanner(offset: offset, skipping: skipping).canResume(fd: fd, priorSize: stamp.size)
            else { return false }
            if let first, !first.matches(fd: fd, through: offset) { return false }
            if let last, last != first, !last.matches(fd: fd, through: offset) { return false }
            return true
        }

        static func load(from directory: URL) -> Self? {
            guard let dir = try? LocalFileGuard.openVerifiedDirectory(
                basePath: directory.path, relativeComponents: []
            ).get() else { return nil }
            defer { Darwin.close(dir.fd) }
            var info = stat()
            guard LocalModelUsageReader.trustedDirectory(dir.fd),
                  Darwin.fstatat(dir.fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  LocalModelUsageReader.trusted(info),
                  let bytes = try? LocalFileGuard.readVerifiedRegularFile(
                    inDirectoryFD: dir.fd, canonicalDirectory: dir.canonicalPath, fileName: name, maxBytes: limit
                  ).get(),
                  let cached = try? JSONDecoder().decode(Self.self, from: bytes),
                  cached.days.count <= SplashLogScanner.dayLimit,
                  cached.unassigned.adding(LocalModelMetrics()) == cached.unassigned,
                  cached.unassigned.requests > 0 || cached.unassigned == LocalModelMetrics(),
                  (cached.days.isEmpty && cached.unassigned.requests == 0) == (cached.first == nil),
                  (cached.first == nil) == (cached.last == nil)
            else { return nil }
            for (day, metrics) in cached.days {
                guard let date = TimestampNormalizer.startOfDay(dateString: day, timeZone: .gmt),
                      TimestampNormalizer.utcDayString(from: date) == day,
                      metrics.requests > 0, metrics.adding(LocalModelMetrics()) == metrics else { return nil }
            }
            return cached
        }

        func save(to directory: URL) {
            guard let bytes = try? JSONEncoder().encode(self), bytes.count <= Self.limit,
                  let parent = try? LocalFileGuard.openVerifiedParentDirectory(forFilePath: directory.path).get()
            else { return }
            defer { Darwin.close(parent.fd) }
            guard Darwin.mkdirat(parent.fd, parent.fileName, 0o700) == 0 || errno == EEXIST,
                  let dir = try? LocalFileGuard.openVerifiedDirectory(
                    basePath: parent.canonicalDir, relativeComponents: [parent.fileName]
                  ).get() else { return }
            defer { Darwin.close(dir.fd) }
            var info = stat()
            guard LocalModelUsageReader.trustedDirectory(dir.fd) else { return }
            if Darwin.fstatat(dir.fd, Self.name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
                guard LocalModelUsageReader.trusted(info) else { return }
            } else if errno != ENOENT {
                return
            }
            let temporary = ".\(Self.name).\(UUID().uuidString)"
            let fd = Darwin.openat(dir.fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return }
            defer { Darwin.close(fd) }
            let written = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if written != bytes.count || Darwin.renameat(dir.fd, temporary, dir.fd, Self.name) != 0 {
                Darwin.unlinkat(dir.fd, temporary, 0)
            }
        }
    }
}

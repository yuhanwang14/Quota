import Darwin
import Foundation
import SQLite3

public enum ReadOnlySQLite {
    private static let backoffNanoseconds: [UInt64] = [50_000_000, 150_000_000]

    private struct FileFingerprint: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let mtimeSec: Int
        let mtimeNsec: Int
    }

    private enum AttemptFailure: Error {
        case busy
        case cantOpen(SourceError)
        case fatal(Error)
    }

    public static func withConnection<T>(
        atPath path: String,
        expectedContainmentDirectory: String? = nil,
        body: (SQLiteReadDatabase) throws -> T
    ) throws -> T {
        let resolvedTargetPath: String
        if let expectedContainmentDirectory {
            resolvedTargetPath = try validateRegularFileWithinRoot(atPath: path, canonicalRoot: expectedContainmentDirectory)
        } else {
            guard FileManager.default.fileExists(atPath: path) else {
                throw SourceError.fileMissing
            }
            resolvedTargetPath = path
        }

        var lastError: AttemptFailure?
        for attempt in 0...backoffNanoseconds.count {
            do {
                return try openAndRunDirect(
                    atPath: resolvedTargetPath,
                    expectedContainmentDirectory: expectedContainmentDirectory,
                    body: body
                )
            } catch let failure as AttemptFailure {
                lastError = failure
                switch failure {
                case .busy:
                    if attempt < backoffNanoseconds.count {
                        Thread.sleep(forTimeInterval: Double(backoffNanoseconds[attempt]) / 1_000_000_000.0)
                        continue
                    }
                case .cantOpen:
                    if canUseImmutableFallback(atPath: resolvedTargetPath) {
                        return try openAndRunImmutable(
                            atPath: resolvedTargetPath,
                            expectedContainmentDirectory: expectedContainmentDirectory,
                            body: body
                        )
                    }
                    if attempt < backoffNanoseconds.count {
                        Thread.sleep(forTimeInterval: Double(backoffNanoseconds[attempt]) / 1_000_000_000.0)
                        continue
                    }
                case .fatal(let error):
                    throw error
                }
                break
            }
        }

        if case .cantOpen(let cantOpenError) = lastError {
            if canUseImmutableFallback(atPath: resolvedTargetPath) {
                return try openAndRunImmutable(
                    atPath: resolvedTargetPath,
                    expectedContainmentDirectory: expectedContainmentDirectory,
                    body: body
                )
            }
            throw cantOpenError
        }

        if case .busy = lastError {
            throw SourceError.databaseBusy
        }

        throw SourceError.databaseOpenFailed(summary: "unknown sqlite error")
    }

    public static func combinedModificationDate(atPath path: String) -> Date? {
        let fm = FileManager.default
        var dates: [Date] = []
        for candidate in [path, path + "-wal"] {
            if let attrs = try? fm.attributesOfItem(atPath: candidate),
               let mdate = attrs[.modificationDate] as? Date {
                dates.append(mdate)
            }
        }
        return dates.max()
    }

    private static func openAndRunDirect<T>(
        atPath path: String,
        expectedContainmentDirectory: String?,
        body: (SQLiteReadDatabase) throws -> T
    ) throws -> T {
        let preOpenGuard: (fd: Int32, identity: FileFingerprint, resolvedPath: String)?
        if let expectedContainmentDirectory {
            do {
                preOpenGuard = try openNoFollowGuard(atPath: path, canonicalRoot: expectedContainmentDirectory)
            } catch {
                throw AttemptFailure.fatal(error)
            }
        } else {
            preOpenGuard = nil
        }
        defer {
            if let fd = preOpenGuard?.fd {
                Darwin.close(fd)
            }
        }

        let openPath = preOpenGuard?.resolvedPath ?? path
        let openFlags: Int32 = expectedContainmentDirectory != nil
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW)
            : SQLITE_OPEN_READONLY
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(openPath, &db, openFlags, nil)
        defer {
            if let db {
                sqlite3_close(db)
            }
        }
        guard rc == SQLITE_OK, let db else {
            throw classifySQLiteError(code: rc, db: db)
        }
        if let preOpenGuard {
            do {
                try verifySQLiteHandlePath(db: db, expectedResolvedPath: preOpenGuard.resolvedPath)
                try verifyPostOpenIdentity(atPath: openPath, expected: preOpenGuard.identity)
            } catch {
                throw AttemptFailure.fatal(error)
            }
        }
        sqlite3_busy_timeout(db, 1000)
        let wrapper = SQLiteReadDatabase(handle: db)
        do {
            let result = try body(wrapper)
            if let preOpenGuard {
                do {
                    try verifyPostOpenIdentity(atPath: openPath, expected: preOpenGuard.identity)
                } catch {
                    throw AttemptFailure.fatal(error)
                }
            }
            return result
        } catch let failure as AttemptFailure {
            throw failure
        } catch {
            if let primary = wrapper.lastPrimaryErrorCode {
                throw classifySQLiteError(code: primary, db: db, overrideError: error)
            }
            throw AttemptFailure.fatal(error)
        }
    }

    private static func canUseImmutableFallback(atPath path: String) -> Bool {
        var shmSt = stat()
        if lstat(path + "-shm", &shmSt) == 0 || errno != ENOENT {
            return false
        }
        var walSt = stat()
        if lstat(path + "-wal", &walSt) == 0 {
            guard (walSt.st_mode & S_IFMT) == S_IFREG else { return false }
            return walSt.st_size == 0
        }
        return errno == ENOENT
    }

    private static func openAndRunImmutable<T>(
        atPath path: String,
        expectedContainmentDirectory: String?,
        body: (SQLiteReadDatabase) throws -> T
    ) throws -> T {
        let preOpenGuard: (fd: Int32, identity: FileFingerprint, resolvedPath: String)?
        if let expectedContainmentDirectory {
            preOpenGuard = try openNoFollowGuard(atPath: path, canonicalRoot: expectedContainmentDirectory)
        } else {
            preOpenGuard = nil
        }
        defer {
            if let fd = preOpenGuard?.fd {
                Darwin.close(fd)
            }
        }

        let openPath = preOpenGuard?.resolvedPath ?? path
        guard !fileOrSymlinkExists(atPath: openPath + "-shm"),
              let beforeMain = fileFingerprint(atPath: openPath)
        else {
            throw SourceError.databaseBusy
        }
        if let expectedIdentity = preOpenGuard?.identity {
            guard beforeMain.device == expectedIdentity.device,
                  beforeMain.inode == expectedIdentity.inode else {
                throw SourceError.databaseOpenFailed(summary: "database path changed before open")
            }
        }

        let walPath = openPath + "-wal"
        let beforeWal = fileFingerprint(atPath: walPath)
        if let beforeWal, beforeWal.size > 0 {
            throw SourceError.databaseBusy
        }
        if beforeWal == nil && fileOrSymlinkExists(atPath: walPath) {
            throw SourceError.databaseBusy
        }

        let uri = URL(fileURLWithPath: openPath).absoluteString + "?mode=ro&immutable=1"
        let openFlags: Int32 = expectedContainmentDirectory != nil
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOFOLLOW)
            : (SQLITE_OPEN_READONLY | SQLITE_OPEN_URI)
        var db: OpaquePointer?
        let openRC = sqlite3_open_v2(uri, &db, openFlags, nil)
        guard openRC == SQLITE_OK, let db else {
            let err = mapSQLiteError(code: openRC, db: db)
            if let db {
                sqlite3_close(db)
            }
            throw err
        }

        if let preOpenGuard {
            do {
                try verifySQLiteHandlePath(db: db, expectedResolvedPath: preOpenGuard.resolvedPath)
                try verifyPostOpenIdentity(atPath: openPath, expected: preOpenGuard.identity)
            } catch {
                sqlite3_close(db)
                throw error
            }
        }

        sqlite3_busy_timeout(db, 1000)
        let wrapper = SQLiteReadDatabase(handle: db)

        let bodyResult: Result<T, Error>
        do {
            bodyResult = .success(try body(wrapper))
        } catch {
            bodyResult = .failure(error)
        }
        sqlite3_close(db)

        guard !fileOrSymlinkExists(atPath: openPath + "-shm"),
              let afterMain = fileFingerprint(atPath: openPath),
              afterMain == beforeMain,
              isWalStillAbsentOrUnchangedEmpty(walPath: walPath, beforeWal: beforeWal)
        else {
            throw SourceError.databaseBusy
        }

        return try bodyResult.get()
    }

    private static func validateRegularFileWithinRoot(atPath path: String, canonicalRoot: String) throws -> String {
        let guardResult = try openNoFollowGuard(atPath: path, canonicalRoot: canonicalRoot)
        Darwin.close(guardResult.fd)
        return guardResult.resolvedPath
    }

    private static func openNoFollowGuard(atPath path: String, canonicalRoot: String) throws -> (fd: Int32, identity: FileFingerprint, resolvedPath: String) {
        let cleanRoot = canonicalRoot.count > 1 && canonicalRoot.hasSuffix("/")
            ? String(canonicalRoot.dropLast())
            : canonicalRoot
        guard let rootRealPtr = realpath(cleanRoot, nil) else {
            let err = errno
            if err == ENOENT { throw SourceError.fileMissing }
            throw SourceError.databaseOpenFailed(summary: "root realpath failed (\(err))")
        }
        let rootReal = String(cString: rootRealPtr)
        free(rootRealPtr)
        guard rootReal == cleanRoot else {
            throw SourceError.databaseOpenFailed(summary: "containment root contains symlink")
        }

        var lst = stat()
        if lstat(path, &lst) != 0 {
            let err = errno
            if err == ENOENT {
                throw SourceError.fileMissing
            }
            throw SourceError.databaseOpenFailed(summary: "lstat failed (\(err))")
        }
        guard (lst.st_mode & S_IFMT) == S_IFREG else {
            throw SourceError.databaseOpenFailed(summary: "symlink or non-regular file rejected")
        }

        guard let pathRealPtr = realpath(path, nil) else {
            let err = errno
            if err == ENOENT {
                throw SourceError.fileMissing
            }
            throw SourceError.databaseOpenFailed(summary: "realpath failed (\(err))")
        }
        let pathReal = String(cString: pathRealPtr)
        free(pathRealPtr)
        let cleanPath = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        let requiredPrefix = cleanRoot == "/" ? "/" : cleanRoot + "/"
        guard pathReal == cleanPath,
              pathReal.hasPrefix(requiredPrefix),
              (pathReal as NSString).deletingLastPathComponent == cleanRoot else {
            throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
        }

        for suffix in ["-wal", "-shm"] {
            var sidecarSt = stat()
            if lstat(pathReal + suffix, &sidecarSt) == 0 {
                if (sidecarSt.st_mode & S_IFMT) == S_IFLNK {
                    throw SourceError.databaseOpenFailed(summary: "symlink sidecar rejected")
                }
            } else {
                let err = errno
                if err != ENOENT {
                    throw SourceError.databaseOpenFailed(summary: "sidecar lstat failed (\(err))")
                }
            }
        }

        let fd = Darwin.open(pathReal, O_RDONLY | O_NOFOLLOW)
        if fd < 0 {
            let err = errno
            if err == ENOENT {
                throw SourceError.fileMissing
            }
            if err == ELOOP {
                throw SourceError.databaseOpenFailed(summary: "symlink rejected")
            }
            throw SourceError.databaseOpenFailed(summary: "open guard failed (\(err))")
        }

        var fdSt = stat()
        guard fstat(fd, &fdSt) == 0, (fdSt.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(fd)
            throw SourceError.databaseOpenFailed(summary: "non-regular file rejected")
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let gotPath = pathBuffer.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return fcntl(fd, F_GETPATH, base) == 0
        }
        guard gotPath else {
            Darwin.close(fd)
            throw SourceError.databaseOpenFailed(summary: "resolved path check failed")
        }

        let resolvedPath = pathBuffer.withUnsafeBufferPointer { buf -> String in
            guard let base = buf.baseAddress else { return "" }
            return String(cString: base)
        }
        let parentDir = (resolvedPath as NSString).deletingLastPathComponent
        guard resolvedPath == pathReal,
              resolvedPath.hasPrefix(requiredPrefix),
              parentDir == cleanRoot else {
            Darwin.close(fd)
            throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
        }

        let identity = FileFingerprint(
            device: fdSt.st_dev,
            inode: fdSt.st_ino,
            size: fdSt.st_size,
            mtimeSec: fdSt.st_mtimespec.tv_sec,
            mtimeNsec: fdSt.st_mtimespec.tv_nsec
        )
        return (fd, identity, resolvedPath)
    }

    private static func verifySQLiteHandlePath(db: OpaquePointer, expectedResolvedPath: String) throws {
        guard let fnPtr = sqlite3_db_filename(db, "main") else {
            throw SourceError.databaseOpenFailed(summary: "database handle filename missing")
        }
        let handlePath = String(cString: fnPtr)
        guard handlePath == expectedResolvedPath else {
            throw SourceError.databaseOpenFailed(summary: "database handle path mismatch")
        }
    }

    private static func verifyPostOpenIdentity(atPath path: String, expected: FileFingerprint) throws {
        var lst = stat()
        guard lstat(path, &lst) == 0,
              (lst.st_mode & S_IFMT) == S_IFREG,
              lst.st_dev == expected.device,
              lst.st_ino == expected.inode else {
            throw SourceError.databaseOpenFailed(summary: "database swapped during open")
        }
    }

    private static func isWalStillAbsentOrUnchangedEmpty(walPath: String, beforeWal: FileFingerprint?) -> Bool {
        if beforeWal == nil {
            return !fileOrSymlinkExists(atPath: walPath)
        }
        if !fileOrSymlinkExists(atPath: walPath) {
            return true
        }
        guard let afterWal = fileFingerprint(atPath: walPath) else {
            return false
        }
        return afterWal == beforeWal && afterWal.size == 0
    }

    private static func fileOrSymlinkExists(atPath path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    private static func fileFingerprint(atPath path: String) -> FileFingerprint? {
        var st = stat()
        guard stat(path, &st) == 0 else {
            return nil
        }
        return FileFingerprint(
            device: st.st_dev,
            inode: st.st_ino,
            size: st.st_size,
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec
        )
    }

    private static func classifySQLiteError(code: Int32, db: OpaquePointer?, overrideError: Error? = nil) -> AttemptFailure {
        let primary = code & 0xFF
        if primary == SQLITE_BUSY || primary == SQLITE_LOCKED {
            return .busy
        }
        let mapped = (overrideError as? SourceError) ?? mapSQLiteError(code: code, db: db)
        if primary == SQLITE_CANTOPEN {
            return .cantOpen(mapped)
        }
        return .fatal(overrideError ?? mapped)
    }

    static func mapSQLiteError(code: Int32, db: OpaquePointer?) -> SourceError {
        let primary = code & 0xFF
        if primary == SQLITE_BUSY || primary == SQLITE_LOCKED {
            return .databaseBusy
        }
        let message = db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "sqlite error \(code)"
        return .databaseOpenFailed(summary: TextSanitizer.sanitizeErrorSummary(message))
    }
}

public final class SQLiteReadDatabase {
    private let db: OpaquePointer
    var lastPrimaryErrorCode: Int32?

    init(handle: OpaquePointer) {
        self.db = handle
    }

    public func queryRows<T>(
        _ sql: String,
        bind: ((OpaquePointer) -> Void)? = nil,
        mapRow: (SQLiteRow) throws -> T
    ) throws -> [T] {
        var results: [T] = []
        try forEachRow(sql, bind: bind) { row in
            results.append(try mapRow(row))
        }
        return results
    }

    public func forEachRow(
        _ sql: String,
        bind: ((OpaquePointer) -> Void)? = nil,
        handleRow: (SQLiteRow) throws -> Void
    ) throws {
        lastPrimaryErrorCode = nil
        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        defer {
            if let stmt {
                sqlite3_finalize(stmt)
            }
        }
        guard prepRC == SQLITE_OK, let stmt else {
            lastPrimaryErrorCode = prepRC & 0xFF
            throw ReadOnlySQLite.mapSQLiteError(code: prepRC, db: db)
        }

        bind?(stmt)

        while true {
            let stepRC = sqlite3_step(stmt)
            if stepRC == SQLITE_ROW {
                let row = SQLiteRow(statement: stmt)
                try handleRow(row)
            } else if stepRC == SQLITE_DONE {
                break
            } else {
                lastPrimaryErrorCode = stepRC & 0xFF
                throw ReadOnlySQLite.mapSQLiteError(code: stepRC, db: db)
            }
        }
    }

    public func queryScalarInt64(_ sql: String) throws -> Int64? {
        let rows = try queryRows(sql) { row in
            row.int64(at: 0)
        }
        return rows.first ?? nil
    }

    public func tableExists(_ tableName: String) throws -> Bool {
        let rows = try queryRows("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?1 LIMIT 1") { stmt in
            sqlite3_bind_text(stmt, 1, tableName, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        } mapRow: { row in
            row.int64(at: 0)
        }
        return !rows.isEmpty
    }

    public func tableColumns(_ tableName: String) throws -> Set<String> {
        let sanitized = tableName.filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let rows = try queryRows("PRAGMA table_info(\(sanitized))") { row in
            row.text(at: 1) ?? ""
        }
        return Set(rows.filter { !$0.isEmpty })
    }
}

public struct SQLiteRow {
    private let statement: OpaquePointer

    init(statement: OpaquePointer) {
        self.statement = statement
    }

    public func isNull(at index: Int32) -> Bool {
        sqlite3_column_type(statement, index) == SQLITE_NULL
    }

    public func int64(at index: Int32) -> Int64? {
        guard !isNull(at: index) else { return nil }
        return sqlite3_column_int64(statement, index)
    }

    public func double(at index: Int32) -> Double? {
        guard !isNull(at: index) else { return nil }
        return sqlite3_column_double(statement, index)
    }

    public func text(at index: Int32) -> String? {
        guard !isNull(at: index),
              let ptr = sqlite3_column_text(statement, index)
        else {
            return nil
        }
        return String(cString: ptr)
    }

    public func data(at index: Int32) -> Data? {
        guard !isNull(at: index) else { return nil }
        let ptr = sqlite3_column_blob(statement, index)
        let byteCount = Int(sqlite3_column_bytes(statement, index))
        guard byteCount > 0, let ptr else { return Data() }
        return Data(bytes: ptr, count: byteCount)
    }

    public func withBlobBytes<R>(at index: Int32, _ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R? {
        guard !isNull(at: index) else { return nil }
        let ptr = sqlite3_column_blob(statement, index)
        let byteCount = Int(sqlite3_column_bytes(statement, index))
        guard byteCount > 0, let ptr else {
            return try body(UnsafeRawBufferPointer(start: nil, count: 0))
        }
        return try body(UnsafeRawBufferPointer(start: ptr, count: byteCount))
    }
}

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

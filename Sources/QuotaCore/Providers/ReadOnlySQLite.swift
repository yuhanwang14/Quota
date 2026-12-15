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

    private struct VerifiedOpenContext {
        let parentFD: Int32
        let leafName: String
        let identity: FileFingerprint
        let resolvedPath: String
    }

    public static func withConnection<T>(
        atPath path: String,
        expectedContainmentDirectory: String? = nil,
        body: (SQLiteReadDatabase) throws -> T
    ) throws -> T {
        let initialContext = try openGuardContext(atPath: path, canonicalRoot: expectedContainmentDirectory)
        let resolvedTargetPath = initialContext.resolvedPath
        Darwin.close(initialContext.parentFD)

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

    public static func combinedModificationDate(
        atPath path: String,
        expectedContainmentDirectory: String? = nil
    ) -> Date? {
        let cleanRoot: String?
        let requiredPrefix: String?
        if let expectedContainmentDirectory {
            let trimmed = expectedContainmentDirectory.count > 1 && expectedContainmentDirectory.hasSuffix("/")
                ? String(expectedContainmentDirectory.dropLast())
                : expectedContainmentDirectory
            guard let rootRealPtr = realpath(trimmed, nil) else {
                return nil
            }
            let rootReal = String(cString: rootRealPtr)
            free(rootRealPtr)
            guard rootReal == trimmed else {
                return nil
            }
            cleanRoot = trimmed
            requiredPrefix = trimmed == "/" ? "/" : trimmed + "/"
        } else {
            cleanRoot = nil
            requiredPrefix = nil
        }

        var dates: [Date] = []
        for candidate in [path, path + "-wal"] {
            var st = stat()
            guard lstat(candidate, &st) == 0,
                  (st.st_mode & S_IFMT) == S_IFREG else {
                continue
            }
            if let cleanRoot, let requiredPrefix {
                guard let realPtr = realpath(candidate, nil) else {
                    continue
                }
                let resolved = String(cString: realPtr)
                free(realPtr)
                guard resolved.hasPrefix(requiredPrefix),
                      (resolved as NSString).deletingLastPathComponent == cleanRoot else {
                    continue
                }
            }
            dates.append(LocalFileGuard.modificationDate(from: st))
        }
        return dates.max()
    }

    private static func openAndRunDirect<T>(
        atPath path: String,
        expectedContainmentDirectory: String?,
        body: (SQLiteReadDatabase) throws -> T
    ) throws -> T {
        let guardContext: VerifiedOpenContext
        do {
            guardContext = try openGuardContext(atPath: path, canonicalRoot: expectedContainmentDirectory)
        } catch {
            throw AttemptFailure.fatal(error)
        }
        defer {
            Darwin.close(guardContext.parentFD)
        }

        let openPath = guardContext.resolvedPath
        let openFlags: Int32 = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW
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
        do {
            try verifySQLiteHandlePath(db: db, expectedResolvedPath: guardContext.resolvedPath)
            try verifyPostOpenIdentity(
                parentFD: guardContext.parentFD,
                leafName: guardContext.leafName,
                resolvedPath: guardContext.resolvedPath,
                expected: guardContext.identity
            )
        } catch {
            throw AttemptFailure.fatal(error)
        }
        sqlite3_busy_timeout(db, 1000)
        let wrapper = SQLiteReadDatabase(handle: db)
        do {
            let result = try body(wrapper)
            do {
                try verifyPostOpenIdentity(
                    parentFD: guardContext.parentFD,
                    leafName: guardContext.leafName,
                    resolvedPath: guardContext.resolvedPath,
                    expected: guardContext.identity
                )
            } catch {
                throw AttemptFailure.fatal(error)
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
        var journalSt = stat()
        if lstat(path + "-journal", &journalSt) == 0 {
            guard (journalSt.st_mode & S_IFMT) == S_IFREG else { return false }
        } else if errno != ENOENT {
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
        let guardContext = try openGuardContext(atPath: path, canonicalRoot: expectedContainmentDirectory)
        defer {
            Darwin.close(guardContext.parentFD)
        }

        let openPath = guardContext.resolvedPath
        let walName = guardContext.leafName + "-wal"
        let shmName = guardContext.leafName + "-shm"
        guard !fileOrSymlinkExists(parentFD: guardContext.parentFD, fileName: shmName),
              let beforeMain = fileFingerprint(parentFD: guardContext.parentFD, fileName: guardContext.leafName)
        else {
            throw SourceError.databaseBusy
        }
        guard beforeMain.device == guardContext.identity.device,
              beforeMain.inode == guardContext.identity.inode else {
            throw SourceError.databaseOpenFailed(summary: "database path changed before open")
        }

        let beforeWal = fileFingerprint(parentFD: guardContext.parentFD, fileName: walName)
        if let beforeWal, beforeWal.size > 0 {
            throw SourceError.databaseBusy
        }
        if beforeWal == nil && fileOrSymlinkExists(parentFD: guardContext.parentFD, fileName: walName) {
            throw SourceError.databaseBusy
        }

        let uri = URL(fileURLWithPath: openPath).absoluteString + "?mode=ro&immutable=1"
        let openFlags: Int32 = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOFOLLOW
        var db: OpaquePointer?
        let openRC = sqlite3_open_v2(uri, &db, openFlags, nil)
        guard openRC == SQLITE_OK, let db else {
            let err = mapSQLiteError(code: openRC, db: db)
            if let db {
                sqlite3_close(db)
            }
            throw err
        }

        do {
            try verifySQLiteHandlePath(db: db, expectedResolvedPath: guardContext.resolvedPath)
            try verifyPostOpenIdentity(
                parentFD: guardContext.parentFD,
                leafName: guardContext.leafName,
                resolvedPath: guardContext.resolvedPath,
                expected: guardContext.identity
            )
        } catch {
            sqlite3_close(db)
            throw error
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

        guard !fileOrSymlinkExists(parentFD: guardContext.parentFD, fileName: shmName),
              let afterMain = fileFingerprint(parentFD: guardContext.parentFD, fileName: guardContext.leafName),
              let afterPathMain = fileFingerprint(atPath: openPath),
              afterMain == beforeMain,
              afterPathMain == beforeMain,
              isWalStillAbsentOrUnchangedEmpty(parentFD: guardContext.parentFD, walName: walName, beforeWal: beforeWal)
        else {
            throw SourceError.databaseBusy
        }

        return try bodyResult.get()
    }

    private static func openGuardContext(atPath path: String, canonicalRoot: String?) throws -> VerifiedOpenContext {
        let cleanPath = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        guard !path.isEmpty,
              !path.hasSuffix("/"),
              !cleanPath.contains("\0"),
              !LocalFileGuard.containsDotDotSegment(cleanPath) else {
            throw SourceError.databaseOpenFailed(summary: "invalid database path")
        }

        let parentFD: Int32
        let parentPath: String
        let leafName: String
        let requiredRootPrefix: String?

        if let canonicalRoot {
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

            let rootPrefix = cleanRoot == "/" ? "/" : cleanRoot + "/"
            guard cleanPath.hasPrefix(rootPrefix) else {
                throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
            }
            let rel = String(cleanPath.dropFirst(rootPrefix.count))
            let components = rel.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard !components.isEmpty,
                  components.allSatisfy({ LocalFileGuard.isSafeSingleFilenameComponent($0) }) else {
                throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
            }

            var curFD = Darwin.open(cleanRoot, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            if curFD < 0 {
                let err = errno
                if err == ENOENT { throw SourceError.fileMissing }
                if err == ELOOP || err == ENOTDIR {
                    throw SourceError.databaseOpenFailed(summary: "containment root contains symlink")
                }
                throw SourceError.databaseOpenFailed(summary: "root open failed (\(err))")
            }
            var rootSt = stat()
            guard fstat(curFD, &rootSt) == 0,
                  (rootSt.st_mode & S_IFMT) == S_IFDIR,
                  LocalFileGuard.pathFromFD(curFD) == cleanRoot else {
                Darwin.close(curFD)
                throw SourceError.databaseOpenFailed(summary: "containment root check failed")
            }

            for component in components.dropLast() {
                var subSt = stat()
                if fstatat(curFD, component, &subSt, AT_SYMLINK_NOFOLLOW) != 0 {
                    let err = errno
                    Darwin.close(curFD)
                    if err == ENOENT || err == ENOTDIR {
                        throw SourceError.fileMissing
                    }
                    throw SourceError.databaseOpenFailed(summary: "directory fstatat failed (\(err))")
                }
                guard (subSt.st_mode & S_IFMT) == S_IFDIR else {
                    Darwin.close(curFD)
                    throw SourceError.databaseOpenFailed(summary: "symlink or non-directory component rejected")
                }
                let nextFD = Darwin.openat(curFD, component, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
                Darwin.close(curFD)
                if nextFD < 0 {
                    let err = errno
                    if err == ENOENT {
                        throw SourceError.fileMissing
                    }
                    if err == ELOOP || err == ENOTDIR {
                        throw SourceError.databaseOpenFailed(summary: "symlink or non-directory component rejected")
                    }
                    throw SourceError.databaseOpenFailed(summary: "directory openat failed (\(err))")
                }
                var openedSt = stat()
                guard fstat(nextFD, &openedSt) == 0,
                      (openedSt.st_mode & S_IFMT) == S_IFDIR,
                      openedSt.st_dev == subSt.st_dev,
                      openedSt.st_ino == subSt.st_ino else {
                    Darwin.close(nextFD)
                    throw SourceError.databaseOpenFailed(summary: "directory changed during open")
                }
                curFD = nextFD
            }

            guard let resolvedParent = LocalFileGuard.pathFromFD(curFD) else {
                Darwin.close(curFD)
                throw SourceError.databaseOpenFailed(summary: "resolved parent path check failed")
            }
            var expectedParent = cleanRoot
            for component in components.dropLast() {
                expectedParent = expectedParent == "/" ? "/\(component)" : "\(expectedParent)/\(component)"
            }
            guard resolvedParent == expectedParent else {
                Darwin.close(curFD)
                throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
            }

            parentFD = curFD
            parentPath = resolvedParent
            leafName = components[components.count - 1]
            requiredRootPrefix = rootPrefix
        } else {
            let candidateLeaf = (cleanPath as NSString).lastPathComponent
            let rawParent = (cleanPath as NSString).deletingLastPathComponent
            guard LocalFileGuard.isSafeSingleFilenameComponent(candidateLeaf), !rawParent.isEmpty else {
                throw SourceError.databaseOpenFailed(summary: "invalid database path")
            }
            var parentSt = stat()
            if stat(rawParent, &parentSt) != 0 {
                let err = errno
                if err == ENOENT || err == ENOTDIR {
                    throw SourceError.fileMissing
                }
                throw SourceError.databaseOpenFailed(summary: "parent stat failed (\(err))")
            }
            guard (parentSt.st_mode & S_IFMT) == S_IFDIR else {
                throw SourceError.databaseOpenFailed(summary: "parent is not directory")
            }
            guard let parentRealPtr = realpath(rawParent, nil) else {
                let err = errno
                if err == ENOENT || err == ENOTDIR {
                    throw SourceError.fileMissing
                }
                throw SourceError.databaseOpenFailed(summary: "parent realpath failed (\(err))")
            }
            let canonicalParent = String(cString: parentRealPtr)
            free(parentRealPtr)

            let openedParentFD = Darwin.open(canonicalParent, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            if openedParentFD < 0 {
                let err = errno
                if err == ENOENT || err == ENOTDIR {
                    throw SourceError.fileMissing
                }
                if err == ELOOP {
                    throw SourceError.databaseOpenFailed(summary: "parent symlink rejected")
                }
                throw SourceError.databaseOpenFailed(summary: "parent open failed (\(err))")
            }
            var fdParentSt = stat()
            guard fstat(openedParentFD, &fdParentSt) == 0,
                  (fdParentSt.st_mode & S_IFMT) == S_IFDIR,
                  LocalFileGuard.pathFromFD(openedParentFD) == canonicalParent else {
                Darwin.close(openedParentFD)
                throw SourceError.databaseOpenFailed(summary: "parent verification failed")
            }

            parentFD = openedParentFD
            parentPath = canonicalParent
            leafName = candidateLeaf
            requiredRootPrefix = nil
        }

        var leafSt = stat()
        if fstatat(parentFD, leafName, &leafSt, AT_SYMLINK_NOFOLLOW) != 0 {
            let err = errno
            Darwin.close(parentFD)
            if err == ENOENT || err == ENOTDIR {
                throw SourceError.fileMissing
            }
            throw SourceError.databaseOpenFailed(summary: "lstat failed (\(err))")
        }
        guard (leafSt.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(parentFD)
            throw SourceError.databaseOpenFailed(summary: "symlink or non-regular file rejected")
        }

        let resolvedPath = parentPath == "/" ? "/\(leafName)" : "\(parentPath)/\(leafName)"
        if let requiredRootPrefix {
            guard resolvedPath == cleanPath,
                  resolvedPath.hasPrefix(requiredRootPrefix) else {
                Darwin.close(parentFD)
                throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
            }
            guard let pathRealPtr = realpath(resolvedPath, nil) else {
                let err = errno
                Darwin.close(parentFD)
                if err == ENOENT {
                    throw SourceError.fileMissing
                }
                throw SourceError.databaseOpenFailed(summary: "realpath failed (\(err))")
            }
            let pathReal = String(cString: pathRealPtr)
            free(pathRealPtr)
            guard pathReal == resolvedPath,
                  pathReal.hasPrefix(requiredRootPrefix) else {
                Darwin.close(parentFD)
                throw SourceError.databaseOpenFailed(summary: "path escapes containment root")
            }
        }

        do {
            try verifySidecarsRegularOrAbsent(parentFD: parentFD, leafName: leafName)
        } catch {
            Darwin.close(parentFD)
            throw error
        }

        let identity = FileFingerprint(
            device: leafSt.st_dev,
            inode: leafSt.st_ino,
            size: leafSt.st_size,
            mtimeSec: leafSt.st_mtimespec.tv_sec,
            mtimeNsec: leafSt.st_mtimespec.tv_nsec
        )
        return VerifiedOpenContext(
            parentFD: parentFD,
            leafName: leafName,
            identity: identity,
            resolvedPath: resolvedPath
        )
    }

    private static func verifySidecarsRegularOrAbsent(parentFD: Int32, leafName: String) throws {
        for suffix in ["-wal", "-shm", "-journal"] {
            var sidecarSt = stat()
            if fstatat(parentFD, leafName + suffix, &sidecarSt, AT_SYMLINK_NOFOLLOW) == 0 {
                let kind = sidecarSt.st_mode & S_IFMT
                if kind != S_IFREG {
                    let message = kind == S_IFLNK ? "symlink sidecar rejected" : "non-regular sidecar rejected"
                    throw SourceError.databaseOpenFailed(summary: message)
                }
            } else {
                let err = errno
                if err != ENOENT {
                    throw SourceError.databaseOpenFailed(summary: "sidecar lstat failed (\(err))")
                }
            }
        }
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

    private static func verifyPostOpenIdentity(
        parentFD: Int32,
        leafName: String,
        resolvedPath: String,
        expected: FileFingerprint
    ) throws {
        var lst = stat()
        guard fstatat(parentFD, leafName, &lst, AT_SYMLINK_NOFOLLOW) == 0,
              (lst.st_mode & S_IFMT) == S_IFREG,
              lst.st_dev == expected.device,
              lst.st_ino == expected.inode else {
            throw SourceError.databaseOpenFailed(summary: "database swapped during open")
        }
        var pathLst = stat()
        guard lstat(resolvedPath, &pathLst) == 0,
              (pathLst.st_mode & S_IFMT) == S_IFREG,
              pathLst.st_dev == expected.device,
              pathLst.st_ino == expected.inode else {
            throw SourceError.databaseOpenFailed(summary: "database swapped during open")
        }
    }

    private static func isWalStillAbsentOrUnchangedEmpty(parentFD: Int32, walName: String, beforeWal: FileFingerprint?) -> Bool {
        if beforeWal == nil {
            return !fileOrSymlinkExists(parentFD: parentFD, fileName: walName)
        }
        if !fileOrSymlinkExists(parentFD: parentFD, fileName: walName) {
            return true
        }
        guard let afterWal = fileFingerprint(parentFD: parentFD, fileName: walName) else {
            return false
        }
        return afterWal == beforeWal && afterWal.size == 0
    }

    private static func fileOrSymlinkExists(parentFD: Int32, fileName: String) -> Bool {
        var st = stat()
        return fstatat(parentFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0
    }

    private static func fileFingerprint(atPath path: String) -> FileFingerprint? {
        var st = stat()
        guard lstat(path, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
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

    private static func fileFingerprint(parentFD: Int32, fileName: String) -> FileFingerprint? {
        var st = stat()
        guard fstatat(parentFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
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

import Darwin
import Foundation

enum LocalFileGuard {
    enum GuardError: Error {
        case missing
        case rejected(String)
        case failed(String)
    }

    struct VerifiedTarget: Sendable {
        let filePath: String
        let containmentDirectory: String
        let fileName: String
    }

    static func isSafeSingleFilenameComponent(_ name: String) -> Bool {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\0") else {
            return false
        }
        return (name as NSString).lastPathComponent == name
    }

    static func containsDotDotSegment(_ path: String) -> Bool {
        path.split(separator: "/").contains("..")
    }

    static func canonicalBaseDirectoryPath(atPath path: String) -> Result<String, GuardError> {
        let cleanPath = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        guard !cleanPath.isEmpty,
              !cleanPath.contains("\0"),
              !containsDotDotSegment(cleanPath) else {
            return .failure(.rejected("invalid directory path"))
        }

        var st = stat()
        if Darwin.lstat(cleanPath, &st) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            return .failure(.failed("directory lstat failed (\(err))"))
        }
        let kind = st.st_mode & S_IFMT
        if kind == S_IFLNK {
            return .failure(.rejected("symlink directory rejected"))
        }
        if kind != S_IFDIR {
            return .failure(.rejected("non-directory path rejected"))
        }

        errno = 0
        guard let realPtr = Darwin.realpath(cleanPath, nil) else {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            return .failure(.failed("directory realpath failed (\(err))"))
        }
        let realPath = String(cString: realPtr)
        Darwin.free(realPtr)

        guard realPath == cleanPath || isPrivateSystemAlias(raw: cleanPath, resolved: realPath) else {
            return .failure(.rejected("directory contains symlink"))
        }
        return .success(realPath)
    }

    static func openVerifiedDirectory(
        basePath: String,
        relativeComponents: [String]
    ) -> Result<(fd: Int32, canonicalPath: String), GuardError> {
        let canonicalBase: String
        switch canonicalBaseDirectoryPath(atPath: basePath) {
        case .success(let path):
            canonicalBase = path
        case .failure(let error):
            return .failure(error)
        }
        return openAndWalkSubdirectories(canonicalBase: canonicalBase, relativeComponents: relativeComponents)
    }

    static func openVerifiedTrustedRoot(
        rootPath: String,
        relativeComponents: [String]
    ) -> Result<(fd: Int32, canonicalPath: String), GuardError> {
        let cleanRoot = rootPath.count > 1 && rootPath.hasSuffix("/") ? String(rootPath.dropLast()) : rootPath
        guard !cleanRoot.isEmpty,
              !cleanRoot.contains("\0"),
              !containsDotDotSegment(cleanRoot) else {
            return .failure(.rejected("invalid directory path"))
        }

        var st = stat()
        if stat(cleanRoot, &st) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            if err == ELOOP {
                return .failure(.rejected("symlink loop in directory"))
            }
            return .failure(.failed("directory stat failed (\(err))"))
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            return .failure(.rejected("non-directory path rejected"))
        }

        errno = 0
        guard let realPtr = Darwin.realpath(cleanRoot, nil) else {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            if err == ELOOP {
                return .failure(.rejected("symlink loop in directory"))
            }
            return .failure(.failed("directory realpath failed (\(err))"))
        }
        let canonicalRoot = String(cString: realPtr)
        Darwin.free(realPtr)

        return openAndWalkSubdirectories(canonicalBase: canonicalRoot, relativeComponents: relativeComponents)
    }

    private static func openAndWalkSubdirectories(
        canonicalBase: String,
        relativeComponents: [String]
    ) -> Result<(fd: Int32, canonicalPath: String), GuardError> {
        var dirFD = Darwin.open(canonicalBase, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
        if dirFD < 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            if err == ELOOP {
                return .failure(.rejected("symlink directory rejected"))
            }
            return .failure(.failed("directory open failed (\(err))"))
        }

        var baseSt = stat()
        guard Darwin.fstat(dirFD, &baseSt) == 0,
              (baseSt.st_mode & S_IFMT) == S_IFDIR else {
            Darwin.close(dirFD)
            return .failure(.rejected("non-directory path rejected"))
        }

        for component in relativeComponents {
            guard isSafeSingleFilenameComponent(component) else {
                Darwin.close(dirFD)
                return .failure(.rejected("invalid path component"))
            }
            var linkSt = stat()
            if Darwin.fstatat(dirFD, component, &linkSt, AT_SYMLINK_NOFOLLOW) != 0 {
                let err = errno
                Darwin.close(dirFD)
                if err == ENOENT || err == ENOTDIR {
                    return .failure(.missing)
                }
                return .failure(.failed("directory fstatat failed (\(err))"))
            }
            guard (linkSt.st_mode & S_IFMT) == S_IFDIR else {
                Darwin.close(dirFD)
                return .failure(.rejected("symlink or non-directory component rejected"))
            }
            let nextFD = Darwin.openat(dirFD, component, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            Darwin.close(dirFD)
            if nextFD < 0 {
                let err = errno
                if err == ENOENT {
                    return .failure(.missing)
                }
                if err == ELOOP || err == ENOTDIR {
                    return .failure(.rejected("symlink or non-directory component rejected"))
                }
                return .failure(.failed("directory openat failed (\(err))"))
            }
            var openedSt = stat()
            guard Darwin.fstat(nextFD, &openedSt) == 0,
                  (openedSt.st_mode & S_IFMT) == S_IFDIR,
                  openedSt.st_dev == linkSt.st_dev,
                  openedSt.st_ino == linkSt.st_ino else {
                Darwin.close(nextFD)
                return .failure(.rejected("directory changed during open"))
            }
            dirFD = nextFD
        }

        guard let canonicalDir = pathFromFD(dirFD) else {
            Darwin.close(dirFD)
            return .failure(.failed("directory path lookup failed"))
        }

        var expectedPath = canonicalBase
        for component in relativeComponents {
            expectedPath = expectedPath == "/" ? "/\(component)" : "\(expectedPath)/\(component)"
        }
        guard canonicalDir == expectedPath else {
            Darwin.close(dirFD)
            return .failure(.rejected("directory escaped containment root"))
        }

        return .success((dirFD, canonicalDir))
    }

    static func openVerifiedParentDirectory(
        forFilePath path: String
    ) -> Result<(fd: Int32, canonicalDir: String, fileName: String), GuardError> {
        guard !path.isEmpty,
              !path.contains("\0"),
              !path.hasSuffix("/"),
              !containsDotDotSegment(path) else {
            return .failure(.rejected("invalid file path"))
        }
        let fileName = (path as NSString).lastPathComponent
        let parentDir = (path as NSString).deletingLastPathComponent
        guard isSafeSingleFilenameComponent(fileName), !parentDir.isEmpty else {
            return .failure(.rejected("invalid file path"))
        }
        switch openVerifiedDirectory(basePath: parentDir, relativeComponents: []) {
        case .success(let dir):
            return .success((dir.fd, dir.canonicalPath, fileName))
        case .failure(let error):
            return .failure(error)
        }
    }

    static func resolveCustomTarget(forFilePath path: String) -> Result<VerifiedTarget, GuardError> {
        switch openVerifiedParentDirectory(forFilePath: path) {
        case .failure(let error):
            return .failure(error)
        case .success(let dir):
            defer { Darwin.close(dir.fd) }
            return verifyLeafTarget(inDirectoryFD: dir.fd, canonicalDirectory: dir.canonicalDir, fileName: dir.fileName)
        }
    }

    static func resolveTrustedTarget(
        rootPath: String,
        relativeComponents: [String],
        fileName: String
    ) -> Result<VerifiedTarget, GuardError> {
        guard isSafeSingleFilenameComponent(fileName) else {
            return .failure(.rejected("invalid filename"))
        }
        switch openVerifiedTrustedRoot(rootPath: rootPath, relativeComponents: relativeComponents) {
        case .failure(let error):
            return .failure(error)
        case .success(let dir):
            defer { Darwin.close(dir.fd) }
            return verifyLeafTarget(inDirectoryFD: dir.fd, canonicalDirectory: dir.canonicalPath, fileName: fileName)
        }
    }

    static func verifyLeafTarget(
        inDirectoryFD dirFD: Int32,
        canonicalDirectory: String,
        fileName: String
    ) -> Result<VerifiedTarget, GuardError> {
        guard isSafeSingleFilenameComponent(fileName) else {
            return .failure(.rejected("invalid filename"))
        }
        var linkSt = stat()
        if Darwin.fstatat(dirFD, fileName, &linkSt, AT_SYMLINK_NOFOLLOW) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            return .failure(.failed("file lstat failed (\(err))"))
        }
        guard (linkSt.st_mode & S_IFMT) == S_IFREG else {
            return .failure(.rejected("symlink or non-regular file rejected"))
        }
        let cleanDir = canonicalDirectory.count > 1 && canonicalDirectory.hasSuffix("/")
            ? String(canonicalDirectory.dropLast())
            : canonicalDirectory
        let fullPath = cleanDir == "/" ? "/\(fileName)" : "\(cleanDir)/\(fileName)"
        return .success(VerifiedTarget(filePath: fullPath, containmentDirectory: cleanDir, fileName: fileName))
    }

    static func readVerifiedRegularFile(
        inDirectoryFD dirFD: Int32,
        canonicalDirectory: String,
        fileName: String,
        maxBytes: Int,
        singleLinkOnly: Bool = false
    ) -> Result<Data, GuardError> {
        guard isSafeSingleFilenameComponent(fileName) else {
            return .failure(.rejected("invalid filename"))
        }
        var linkSt = stat()
        if Darwin.fstatat(dirFD, fileName, &linkSt, AT_SYMLINK_NOFOLLOW) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR {
                return .failure(.missing)
            }
            return .failure(.failed("file lstat failed (\(err))"))
        }
        guard (linkSt.st_mode & S_IFMT) == S_IFREG else {
            return .failure(.rejected("symlink or non-regular file rejected"))
        }

        let fd = Darwin.openat(dirFD, fileName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 {
            let err = errno
            if err == ENOENT {
                return .failure(.missing)
            }
            if err == ELOOP || err == ENOTDIR || err == EISDIR {
                return .failure(.rejected("symlink or non-regular file rejected"))
            }
            return .failure(.failed("file openat failed (\(err))"))
        }
        defer { Darwin.close(fd) }

        var openedSt = stat()
        guard Darwin.fstat(fd, &openedSt) == 0,
              (openedSt.st_mode & S_IFMT) == S_IFREG,
              openedSt.st_dev == linkSt.st_dev,
              openedSt.st_ino == linkSt.st_ino,
              !singleLinkOnly || openedSt.st_nlink == 1 else {
            return .failure(.rejected("non-regular or swapped file rejected"))
        }
        guard openedSt.st_size >= 0, openedSt.st_size <= off_t(maxBytes) else {
            return .failure(.failed("file exceeds size limit"))
        }

        let cleanDir = canonicalDirectory.count > 1 && canonicalDirectory.hasSuffix("/")
            ? String(canonicalDirectory.dropLast())
            : canonicalDirectory
        let expectedPath = cleanDir == "/" ? "/\(fileName)" : "\(cleanDir)/\(fileName)"
        let requiredPrefix = cleanDir == "/" ? "/" : cleanDir + "/"
        guard let actualPath = pathFromFD(fd),
              actualPath == expectedPath,
              actualPath.hasPrefix(requiredPrefix) else {
            return .failure(.rejected("path escapes containment directory"))
        }

        var data = Data()
        if openedSt.st_size > 0 && openedSt.st_size <= off_t(maxBytes) {
            data.reserveCapacity(Int(openedSt.st_size))
        }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let bytesRead = Darwin.read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                if data.count + bytesRead > maxBytes {
                    return .failure(.failed("file exceeds size limit"))
                }
                data.append(contentsOf: buffer[0..<bytesRead])
            } else if bytesRead == 0 {
                return .success(data)
            } else {
                let err = errno
                if err == EINTR {
                    continue
                }
                return .failure(.failed("file read failed (\(err))"))
            }
        }
    }

    static func regularFileModificationDate(inDirectoryFD dirFD: Int32, fileName: String) -> Date? {
        guard isSafeSingleFilenameComponent(fileName) else {
            return nil
        }
        var st = stat()
        guard Darwin.fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }
        return modificationDate(from: st)
    }

    static func regularFileStat(atPath path: String) -> stat? {
        var st = stat()
        guard Darwin.lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }
        return st
    }

    static func modificationDate(from st: stat) -> Date {
        Date(
            timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)
                + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
        )
    }

    static func listDirectoryEntries(fd: Int32, limit: Int = .max) -> [String]? {
        let dupFD = Darwin.dup(fd)
        guard dupFD >= 0 else {
            return nil
        }
        guard let dirPtr = Darwin.fdopendir(dupFD) else {
            Darwin.close(dupFD)
            return nil
        }
        defer { Darwin.closedir(dirPtr) }

        var names: [String] = []
        while true {
            errno = 0
            guard let entryPtr = Darwin.readdir(dirPtr) else {
                return errno == 0 ? names : nil
            }
            let name = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr in
                ptr.withMemoryRebound(
                    to: CChar.self,
                    capacity: MemoryLayout.size(ofValue: entryPtr.pointee.d_name)
                ) { cStr in
                    String(cString: cStr)
                }
            }
            if name != ".", name != ".." {
                if names.count >= limit { return nil }
                names.append(name)
            }
        }
    }

    static func pathFromFD(_ fd: Int32) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let ok = pathBuffer.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return Darwin.fcntl(fd, F_GETPATH, base) == 0
        }
        guard ok else { return nil }
        return pathBuffer.withUnsafeBufferPointer { buf -> String in
            guard let base = buf.baseAddress else { return "" }
            return String(cString: base)
        }
    }

    private static func isPrivateSystemAlias(raw: String, resolved: String) -> Bool {
        let exacts = ["/var", "/tmp", "/etc"]
        let prefixes = ["/var/", "/tmp/", "/etc/"]
        let isSystemAlias = exacts.contains(raw) || prefixes.contains { raw.hasPrefix($0) }
        return isSystemAlias && resolved == "/private" + raw
    }
}

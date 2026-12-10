import Darwin
import Foundation

public struct UpdateBundleMetadata: Equatable, Sendable {
    public let bundleIdentifier: String
    public let shortVersionString: String

    public init(bundleIdentifier: String, shortVersionString: String) {
        self.bundleIdentifier = bundleIdentifier
        self.shortVersionString = shortVersionString
    }
}

public struct UpdateInstaller: Sendable {
    public typealias InvocationRunner = @Sendable (WhitelistedInvocation) async throws -> ProcessOutput
    public typealias CodeSignatureVerifier = @Sendable (URL) -> Bool
    public typealias EligibilityProvider = @Sendable () -> UpdateInstallEligibility

    private let runInvocation: InvocationRunner
    private let verifySignature: CodeSignatureVerifier
    private let eligibilityProvider: EligibilityProvider

    public init(
        commandRunner: CommandRunner = CommandRunner(),
        verifySignature: @escaping CodeSignatureVerifier = { UpdateSigningPolicy.verifyCodeSignature(at: $0) },
        eligibilityProvider: @escaping EligibilityProvider = { UpdateEligibility.current() }
    ) {
        self.runInvocation = { try await commandRunner.run($0) }
        self.verifySignature = verifySignature
        self.eligibilityProvider = eligibilityProvider
    }

    init(
        runInvocation: @escaping InvocationRunner,
        verifySignature: @escaping CodeSignatureVerifier = { UpdateSigningPolicy.verifyCodeSignature(at: $0) },
        eligibilityProvider: @escaping EligibilityProvider = { UpdateEligibility.current() }
    ) {
        self.runInvocation = runInvocation
        self.verifySignature = verifySignature
        self.eligibilityProvider = eligibilityProvider
    }

    public func install(
        from stagedDownload: StagedUpdateDownload,
        runningBundleURL: URL,
        runningVersion: AppVersion
    ) async throws {
        let eligibility = eligibilityProvider()
        guard eligibility.isEligible else {
            cleanupDownloadDirectory(stagedDownload.directoryURL)
            throw AppUpdateError.notEligible(eligibility)
        }

        let actualDigest: String
        do {
            actualDigest = try SHA256DigestHelper.sha256Hex(ofFileAt: stagedDownload.dmgURL)
        } catch {
            cleanupDownloadDirectory(stagedDownload.directoryURL)
            throw AppUpdateError.downloadFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
        }
        guard actualDigest == stagedDownload.expectedSHA256 else {
            cleanupDownloadDirectory(stagedDownload.directoryURL)
            throw AppUpdateError.checksumMismatch
        }

        let fm = FileManager.default
        let mountDir = fm.temporaryDirectory.appendingPathComponent("quota-mount-\(UUID().uuidString)", isDirectory: true)
        let parentDir = runningBundleURL.deletingLastPathComponent()
        let stagingDir = parentDir.appendingPathComponent(".Quota.update-\(UUID().uuidString)", isDirectory: true)
        let stagedAppURL = stagingDir.appendingPathComponent("Quota.app", isDirectory: true)

        var isMounted = false

        func performCleanup() async {
            if isMounted {
                isMounted = false
                let detachTask = Task {
                    await detachMount(at: mountDir.path)
                }
                await detachTask.value
            }
            _ = Darwin.rmdir(mountDir.path)
            try? fm.removeItem(at: stagingDir)
            cleanupDownloadDirectory(stagedDownload.directoryURL)
        }

        do {
            try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

            let attachOutput = try await runInvocation(
                .hdiutilAttach(mountPoint: mountDir.path, dmgPath: stagedDownload.dmgURL.path)
            )
            guard attachOutput.exitCode == 0 else {
                let errSummary = String(data: attachOutput.stderr, encoding: .utf8) ?? ""
                throw AppUpdateError.mountFailed(TextSanitizer.sanitizeErrorSummary(errSummary))
            }
            isMounted = true

            let mountedAppURL = mountDir.appendingPathComponent("Quota.app", isDirectory: true)
            guard Self.isRegularDirectory(atPath: mountedAppURL.path) else {
                throw AppUpdateError.invalidAppBundle("missing Quota.app")
            }

            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: false)
            let stagedCopyURL = stagedAppURL
            try fm.copyItem(at: mountedAppURL, to: stagedCopyURL)

            isMounted = false
            await detachMount(at: mountDir.path)
            _ = Darwin.rmdir(mountDir.path)
            cleanupDownloadDirectory(stagedDownload.directoryURL)

            guard verifySignature(stagedCopyURL) else {
                throw AppUpdateError.signatureVerificationFailed
            }

            try Self.validateStagedBundleMetadata(
                at: stagedCopyURL,
                expectedVersion: stagedDownload.release.version,
                runningVersion: runningVersion
            )

            do {
                _ = try fm.replaceItemAt(runningBundleURL, withItemAt: stagedCopyURL, backupItemName: nil, options: [])
            } catch {
                throw AppUpdateError.replaceFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
            }

            try? fm.removeItem(at: stagingDir)
        } catch let error as AppUpdateError {
            await performCleanup()
            throw error
        } catch {
            await performCleanup()
            throw AppUpdateError.replaceFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
        }
    }

    public static func readBundleMetadata(at appBundleURL: URL) -> UpdateBundleMetadata? {
        let infoPlistURL = appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        guard let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String,
              let shortVersion = plist["CFBundleShortVersionString"] as? String
        else {
            return nil
        }
        return UpdateBundleMetadata(bundleIdentifier: bundleID, shortVersionString: shortVersion)
    }

    public static func validateStagedBundleMetadata(
        at appBundleURL: URL,
        expectedVersion: AppVersion,
        runningVersion: AppVersion
    ) throws {
        guard let metadata = readBundleMetadata(at: appBundleURL),
              metadata.bundleIdentifier == UpdateSigningPolicy.bundleIdentifier
        else {
            throw AppUpdateError.invalidAppBundle("invalid CFBundleIdentifier")
        }
        guard let stagedVersion = AppVersion(string: metadata.shortVersionString),
              stagedVersion == expectedVersion,
              stagedVersion > runningVersion
        else {
            throw AppUpdateError.versionMismatch
        }
    }

    private func detachMount(at mountPath: String) async {
        let first = try? await runInvocation(.hdiutilDetach(mountPoint: mountPath, force: false))
        if let first, first.exitCode == 0 {
            return
        }
        _ = try? await runInvocation(.hdiutilDetach(mountPoint: mountPath, force: true))
    }

    private func cleanupDownloadDirectory(_ directoryURL: URL) {
        try? FileManager.default.removeItem(at: directoryURL)
    }

    private static func isRegularDirectory(atPath path: String) -> Bool {
        var st = stat()
        guard Darwin.lstat(path, &st) == 0 else {
            return false
        }
        return (st.st_mode & S_IFMT) == S_IFDIR
    }
}

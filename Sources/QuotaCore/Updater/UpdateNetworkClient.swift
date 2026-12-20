import CryptoKit
import Foundation

public enum UpdateFeedFetchResult: Equatable, Sendable {
    case release(RemoteRelease)
    case ignored(ReleaseIgnoredReason)
}

public protocol UpdateNetworking: Sendable {
    func fetchLatestRelease(currentVersion: String) async throws -> UpdateFeedFetchResult
    func downloadAndVerifyDMG(for release: RemoteRelease, currentVersion: String) async throws -> StagedUpdateDownload
}

private final class UpdateRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard task.state == .running, let targetURL = request.url, UpdateURLPolicy.isAllowedRedirectURL(targetURL) else {
            completionHandler(nil)
            return
        }
        var redirectedRequest = URLRequest(url: targetURL)
        redirectedRequest.httpMethod = "GET"
        redirectedRequest.timeoutInterval = request.timeoutInterval > 0 ? request.timeoutInterval : 30
        redirectedRequest.cachePolicy = .reloadIgnoringLocalCacheData
        redirectedRequest.httpShouldHandleCookies = false
        if let accept = request.value(forHTTPHeaderField: "Accept") {
            redirectedRequest.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let userAgent = request.value(forHTTPHeaderField: "User-Agent") {
            redirectedRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        completionHandler(redirectedRequest)
    }
}

public final class UpdateNetworkClient: UpdateNetworking, Sendable {
    private static let maximumFeedBytes = 1024 * 1024

    public init() {}

    public func fetchLatestRelease(currentVersion: String) async throws -> UpdateFeedFetchResult {
        let session = makeEphemeralSession()
        defer { session.finishTasksAndInvalidate() }

        var request = makeBaseRequest(url: UpdateURLPolicy.latestReleaseURL, currentVersion: currentVersion)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        try Task.checkCancellation()
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw mapNetworkError(error)
        }

        try validateHTTPResponse(response)
        guard data.count <= Self.maximumFeedBytes else {
            throw AppUpdateError.invalidRelease(.invalidJSON)
        }

        switch ReleaseFeedParser.parse(jsonData: data) {
        case .release(let release):
            return .release(release)
        case .ignored(let reason):
            return .ignored(reason)
        case .invalid(let reason):
            throw AppUpdateError.invalidRelease(reason)
        }
    }

    public func downloadAndVerifyDMG(for release: RemoteRelease, currentVersion: String) async throws -> StagedUpdateDownload {
        guard UpdateURLPolicy.isValidAssetURL(release.sha256URL),
              UpdateURLPolicy.isValidAssetURL(release.dmgURL)
        else {
            throw AppUpdateError.invalidRelease(.invalidAssetURL)
        }

        let session = makeEphemeralSession()
        defer { session.finishTasksAndInvalidate() }

        let shaRequest = makeBaseRequest(url: release.sha256URL, currentVersion: currentVersion)
        let shaData: Data
        let shaResponse: URLResponse
        try Task.checkCancellation()
        do {
            (shaData, shaResponse) = try await session.data(for: shaRequest)
        } catch {
            throw mapNetworkError(error)
        }
        try validateHTTPResponse(shaResponse)

        guard let expectedDigest = SHA256FileParser.parse(shaData, expectedAssetName: release.dmgAssetName) else {
            throw AppUpdateError.invalidSHA256File
        }

        let dmgRequest = makeBaseRequest(url: release.dmgURL, currentVersion: currentVersion)
        let downloadedTempURL: URL
        let dmgResponse: URLResponse
        try Task.checkCancellation()
        do {
            (downloadedTempURL, dmgResponse) = try await session.download(for: dmgRequest)
        } catch {
            throw mapNetworkError(error)
        }
        let fm = FileManager.default
        defer { try? fm.removeItem(at: downloadedTempURL) }
        try Task.checkCancellation()
        try validateHTTPResponse(dmgResponse)
        let stagingTempDir = fm.temporaryDirectory.appendingPathComponent("quota-update-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: stagingTempDir, withIntermediateDirectories: true)
            let localDMGURL = stagingTempDir.appendingPathComponent(release.dmgAssetName, isDirectory: false)
            if fm.fileExists(atPath: localDMGURL.path) {
                try fm.removeItem(at: localDMGURL)
            }
            try fm.moveItem(at: downloadedTempURL, to: localDMGURL)

            let actualDigest = try SHA256DigestHelper.sha256Hex(ofFileAt: localDMGURL)
            guard actualDigest == expectedDigest else {
                try? fm.removeItem(at: stagingTempDir)
                throw AppUpdateError.checksumMismatch
            }
            return StagedUpdateDownload(
                release: release,
                directoryURL: stagingTempDir,
                dmgURL: localDMGURL,
                expectedSHA256: expectedDigest
            )
        } catch let error as AppUpdateError {
            try? fm.removeItem(at: stagingTempDir)
            throw error
        } catch {
            try? fm.removeItem(at: stagingTempDir)
            throw AppUpdateError.downloadFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
        }
    }

    private func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: UpdateRedirectDelegate(), delegateQueue: nil)
    }

    private func makeBaseRequest(url: URL, currentVersion: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        let sanitizedVersion = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let uaVersion = sanitizedVersion.isEmpty ? "0.0.0" : sanitizedVersion
        request.setValue("Quota/\(uaVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AppUpdateError.httpError(statusCode: http.statusCode)
        }
    }

    private func mapNetworkError(_ error: Error) -> AppUpdateError {
        if let updateError = error as? AppUpdateError {
            return updateError
        }
        return AppUpdateError.downloadFailed(TextSanitizer.sanitizeErrorSummary(error.localizedDescription))
    }
}

public enum SHA256DigestHelper {
    public static func sha256Hex(ofFileAt fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty {
                break
            }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

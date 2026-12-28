import Foundation
import Testing
@testable import QuotaCore

@Suite("In-App Updater")
struct UpdaterTests {
    @Test("Version parsing and numeric per-component comparison")
    func versionParsingAndComparison() throws {
        let v1_9 = try #require(AppVersion(string: "1.9.0"))
        let v1_10 = try #require(AppVersion(string: "1.10.0"))
        #expect(v1_10 > v1_9)
        #expect(v1_9 < v1_10)

        let v2 = try #require(AppVersion(tagName: "v2.0.0"))
        let v1_99 = try #require(AppVersion(tagName: "1.99.99"))
        #expect(v2 > v1_99)

        let shortOne = try #require(AppVersion(tagName: "v1.2"))
        let paddedOne = try #require(AppVersion(string: "1.2.0"))
        #expect(shortOne == paddedOne)
        #expect(shortOne.rawString == "1.2")

        let invalidTags = ["", "v", "V1.2.0", "1..0", ".1.0", "1.0.", "1.2.0-beta.1", "+1.0.0", "-1.0.0", "latest", "v1.0.a"]
        for raw in invalidTags {
            #expect(AppVersion(tagName: raw) == nil, "\(raw)")
        }
        #expect(AppVersion(string: "v1.2.0") == nil)
    }

    @Test("Release feed parsing handles tags, assets, drafts, prereleases, and lenient fields")
    func releaseFeedParsing() throws {
        let validData = try FixtureLoader.loadData("github-release-valid.json")
        guard case .release(let release) = ReleaseFeedParser.parse(jsonData: validData) else {
            Issue.record("Expected valid release")
            return
        }
        #expect(release.version == AppVersion(string: "1.2.0"))
        #expect(release.tagName == "v1.2.0")
        #expect(release.dmgAssetName == "Quota-1.2.0.dmg")
        #expect(release.sha256AssetName == "Quota-1.2.0.dmg.sha256")
        #expect(release.dmgURL.absoluteString == "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg")
        #expect(release.sha256URL.absoluteString == "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256")

        let noVData = try FixtureLoader.loadData("github-release-no-v-tag.json")
        guard case .release(let noVRelease) = ReleaseFeedParser.parse(jsonData: noVData) else {
            Issue.record("Expected valid release without v prefix")
            return
        }
        #expect(noVRelease.version == AppVersion(string: "1.10.0"))
        #expect(noVRelease.version > release.version)

        let draftData = try FixtureLoader.loadData("github-release-draft.json")
        #expect(ReleaseFeedParser.parse(jsonData: draftData) == .ignored(.draft))

        let prereleaseData = try FixtureLoader.loadData("github-release-prerelease.json")
        #expect(ReleaseFeedParser.parse(jsonData: prereleaseData) == .ignored(.prerelease))

        let missingDMG = Data(#"{"tag_name":"v1.2.0","draft":false,"prerelease":false,"assets":[{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#.utf8)
        #expect(ReleaseFeedParser.parse(jsonData: missingDMG) == .invalid(.missingDMGAsset))

        let missingSHA = Data(#"{"tag_name":"v1.2.0","draft":false,"prerelease":false,"assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"}]}"#.utf8)
        #expect(ReleaseFeedParser.parse(jsonData: missingSHA) == .invalid(.missingSHA256Asset))

        let duplicateAsset = Data(#"{"tag_name":"v1.2.0","draft":false,"prerelease":false,"assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#.utf8)
        #expect(ReleaseFeedParser.parse(jsonData: duplicateAsset) == .invalid(.duplicateAsset))

        let badURLPayloads = [
            #"{"tag_name":"v1.2.0","assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"https://github.com/other/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#,
            #"{"tag_name":"v1.2.0","assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"https://github.com/yuhanwang14/OtherRepo/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#,
            #"{"tag_name":"v1.2.0","assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"http://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#,
            #"{"tag_name":"v1.2.0","assets":[{"name":"Quota-1.2.0.dmg","browser_download_url":"https://objects.githubusercontent.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg"},{"name":"Quota-1.2.0.dmg.sha256","browser_download_url":"https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"}]}"#
        ]
        for json in badURLPayloads {
            #expect(ReleaseFeedParser.parse(jsonData: Data(json.utf8)) == .invalid(.invalidAssetURL), "\(json)")
        }
    }

    @Test("Asset URL validation pins scheme, host, owner, repo, and download path")
    func assetURLValidation() throws {
        let validURLs = [
            "https://github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/yuhanwang14/Quota/releases/download/1.10.0/Quota-1.10.0.dmg.sha256"
        ]
        for raw in validURLs {
            let url = try #require(URL(string: raw))
            #expect(UpdateURLPolicy.isValidAssetURL(url), "\(raw)")
        }

        let rejectedURLs = [
            "http://github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/otherowner/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/yuhanwang14/Other/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/yuhanwang14/QuotaFork/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/YuhanWang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://api.github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://objects.githubusercontent.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com.attacker.example/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://user@github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com:443/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg?token=1",
            "https://github.com/yuhanwang14/Quota/releases/download/v1.1.0/../Quota-1.1.0.dmg",
            "https://github.com/yuhanwang14/Quota/releases/download/v1.1.0",
            "https://github.com/yuhanwang14/Quota/archive/refs/tags/v1.1.0.zip"
        ]
        for raw in rejectedURLs {
            let url = try #require(URL(string: raw))
            #expect(!UpdateURLPolicy.isValidAssetURL(url), "\(raw)")
        }
    }

    @Test("Redirect URL validation allows only HTTPS to GitHub release download hosts")
    func redirectHostChecks() throws {
        let allowed = [
            "https://github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "https://objects.githubusercontent.com/github-production-release-asset-123/Quota-1.1.0.dmg?X-Amz-Algorithm=AWS4",
            "https://release-assets.githubusercontent.com/github-production-release-asset-123/Quota-1.1.0.dmg?sig=abc"
        ]
        for raw in allowed {
            let url = try #require(URL(string: raw))
            #expect(UpdateURLPolicy.isAllowedRedirectURL(url), "\(raw)")
        }

        let rejected = [
            "http://github.com/yuhanwang14/Quota/releases/download/v1.1.0/Quota-1.1.0.dmg",
            "http://objects.githubusercontent.com/file.dmg",
            "http://release-assets.githubusercontent.com/file.dmg",
            "https://api.github.com/repos/yuhanwang14/Quota/releases/latest",
            "https://raw.githubusercontent.com/yuhanwang14/Quota/main/VERSION",
            "https://objects.githubusercontent.com.evil.example/file.dmg",
            "https://evil.example/file.dmg",
            "https://user@objects.githubusercontent.com/file.dmg",
            "https://objects.githubusercontent.com:8443/file.dmg"
        ]
        for raw in rejected {
            let url = try #require(URL(string: raw))
            #expect(!UpdateURLPolicy.isAllowedRedirectURL(url), "\(raw)")
        }
    }

    @Test("SHA-256 file parsing validates digest format, length, and exact DMG asset name")
    func sha256FileParsing() throws {
        let fixtureData = try FixtureLoader.loadData("quota-release-valid.sha256")
        let expected = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        #expect(SHA256FileParser.parse(fixtureData, expectedAssetName: "Quota-1.2.0.dmg") == expected)
        #expect(SHA256FileParser.parse(fixtureData, expectedAssetName: "Quota-1.1.0.dmg") == nil)

        let upper = Data("\(expected.uppercased())  Quota-1.2.0.dmg\r\n".utf8)
        #expect(SHA256FileParser.parse(upper, expectedAssetName: "Quota-1.2.0.dmg") == expected)

        let invalidInputs = [
            "",
            "\(expected)",
            "\(String(expected.dropLast()))  Quota-1.2.0.dmg",
            "\(expected)a  Quota-1.2.0.dmg",
            "\(String(expected.dropLast()))g  Quota-1.2.0.dmg",
            "\(expected)  *Quota-1.2.0.dmg",
            "\(expected)  Quota-1.2.0.dmg\n\(expected)  Quota-1.2.0.dmg"
        ]
        for raw in invalidInputs {
            #expect(SHA256FileParser.parse(Data(raw.utf8), expectedAssetName: "Quota-1.2.0.dmg") == nil, "\(raw)")
        }

        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("quota-sha-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempFile) }
        try Data().write(to: tempFile)
        #expect(try SHA256DigestHelper.sha256Hex(ofFileAt: tempFile) == expected)
    }

    @Test("Install eligibility decisions enforce signing, writable parent, and non-translocated non-Volumes path")
    func eligibilityDecisions() throws {
        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/Applications/Quota.app",
                resolvedBundlePath: "/Applications/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: true,
                isParentWritable: true
            ) == .eligible
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/tmp/Quota",
                resolvedBundlePath: "/tmp/Quota",
                isAppBundle: false,
                satisfiesSigningRequirement: true,
                isParentWritable: true
            ) == .notAppBundle
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/Volumes/Quota/Quota.app",
                resolvedBundlePath: "/Volumes/Quota/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: true,
                isParentWritable: true
            ) == .runningFromVolumes
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/tmp/link/Quota.app",
                resolvedBundlePath: "/Volumes/Quota/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: true,
                isParentWritable: true
            ) == .runningFromVolumes
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/private/var/folders/aa/bb/T/AppTranslocation/1234/d/Quota.app",
                resolvedBundlePath: "/private/var/folders/aa/bb/T/AppTranslocation/1234/d/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: true,
                isParentWritable: true
            ) == .appTranslocated
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/Applications/Quota.app",
                resolvedBundlePath: "/Applications/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: false,
                isParentWritable: true
            ) == .localBuild
        )

        #expect(
            UpdateEligibility.evaluate(
                bundlePath: "/Applications/Quota.app",
                resolvedBundlePath: "/Applications/Quota.app",
                isAppBundle: true,
                satisfiesSigningRequirement: true,
                isParentWritable: false
            ) == .parentNotWritable
        )

        let tempBundle = FileManager.default.temporaryDirectory.appendingPathComponent("quota-unsigned-\(UUID().uuidString).app", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempBundle) }
        try FileManager.default.createDirectory(at: tempBundle, withIntermediateDirectories: true)
        #expect(!UpdateSigningPolicy.verifyCodeSignature(at: tempBundle))
    }

    @Test("Update schedule decisions enforce initial delay, 6 hour interval, 30 minute floor, and window deferral")
    func scheduleDecisions() {
        let launch = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: false,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: nil,
                now: launch.addingTimeInterval(3600)
            )
        )
        #expect(
            UpdateSchedulePolicy.nextAutomaticCheckDate(
                automaticallyChecksForUpdates: false,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: nil,
                now: launch
            ) == nil
        )

        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: nil,
                now: launch.addingTimeInterval(59)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: nil,
                now: launch.addingTimeInterval(60)
            )
        )

        let firstCheck = launch.addingTimeInterval(60)
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: firstCheck,
                lastPersistedCheckAt: firstCheck,
                now: firstCheck.addingTimeInterval(6 * 3600 - 1)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: firstCheck,
                lastPersistedCheckAt: firstCheck,
                now: firstCheck.addingTimeInterval(6 * 3600)
            )
        )

        let manualCheck = launch.addingTimeInterval(10)
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: manualCheck,
                lastPersistedCheckAt: manualCheck,
                now: launch.addingTimeInterval(60)
            )
        )

        let recentPreviousSessionCheck = launch.addingTimeInterval(-600)
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: recentPreviousSessionCheck,
                now: launch.addingTimeInterval(60)
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: recentPreviousSessionCheck,
                now: recentPreviousSessionCheck.addingTimeInterval(1799)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: recentPreviousSessionCheck,
                now: recentPreviousSessionCheck.addingTimeInterval(1800)
            )
        )

        let stalePreviousSessionCheck = launch.addingTimeInterval(-7200)
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: stalePreviousSessionCheck,
                now: launch.addingTimeInterval(59)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: stalePreviousSessionCheck,
                now: launch.addingTimeInterval(60)
            )
        )

        #expect(
            UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: true,
                automaticallyInstallsUpdates: true,
                eligibility: .eligible,
                hasVerifiedUpdate: true,
                isPanelVisible: false,
                isDetailWindowVisible: false
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: true,
                automaticallyInstallsUpdates: true,
                eligibility: .eligible,
                hasVerifiedUpdate: true,
                isPanelVisible: true,
                isDetailWindowVisible: false
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: true,
                automaticallyInstallsUpdates: true,
                eligibility: .eligible,
                hasVerifiedUpdate: true,
                isPanelVisible: false,
                isDetailWindowVisible: true
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: true,
                automaticallyInstallsUpdates: false,
                eligibility: .eligible,
                hasVerifiedUpdate: true,
                isPanelVisible: false,
                isDetailWindowVisible: false
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: false,
                automaticallyInstallsUpdates: true,
                eligibility: .eligible,
                hasVerifiedUpdate: true,
                isPanelVisible: false,
                isDetailWindowVisible: false
            )
        )
        #expect(
            !UpdateSchedulePolicy.shouldInstallAutomatically(
                automaticallyChecksForUpdates: true,
                automaticallyInstallsUpdates: true,
                eligibility: .localBuild,
                hasVerifiedUpdate: true,
                isPanelVisible: false,
                isDetailWindowVisible: false
            )
        )
    }

    @Test("Failed check attempts retry after 30 minute floor while 6 hour interval waits for a succeeded check")
    func failedCheckRetrySchedule() {
        let launch = Date(timeIntervalSince1970: 1_800_000_000)

        let initialFailedAttempt = launch.addingTimeInterval(60)
        let afterLaunchDelay = initialFailedAttempt.addingTimeInterval(10)
        #expect(
            UpdateSchedulePolicy.nextAutomaticCheckDate(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: initialFailedAttempt,
                now: afterLaunchDelay
            ) == initialFailedAttempt.addingTimeInterval(30 * 60)
        )
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: initialFailedAttempt,
                now: initialFailedAttempt.addingTimeInterval(30 * 60 - 1)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: nil,
                lastPersistedCheckAt: initialFailedAttempt,
                now: initialFailedAttempt.addingTimeInterval(30 * 60)
            )
        )

        let succeededAt = launch.addingTimeInterval(60)
        let earlyFailedAttempt = succeededAt.addingTimeInterval(10 * 60)
        #expect(
            UpdateSchedulePolicy.nextAutomaticCheckDate(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: succeededAt,
                lastPersistedCheckAt: earlyFailedAttempt,
                now: earlyFailedAttempt.addingTimeInterval(10)
            ) == succeededAt.addingTimeInterval(6 * 3600)
        )

        let laterFailedAttempt = succeededAt.addingTimeInterval(6 * 3600)
        #expect(
            UpdateSchedulePolicy.nextAutomaticCheckDate(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: succeededAt,
                lastPersistedCheckAt: laterFailedAttempt,
                now: laterFailedAttempt.addingTimeInterval(10)
            ) == laterFailedAttempt.addingTimeInterval(30 * 60)
        )
        #expect(
            !UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: succeededAt,
                lastPersistedCheckAt: laterFailedAttempt,
                now: laterFailedAttempt.addingTimeInterval(30 * 60 - 1)
            )
        )
        #expect(
            UpdateSchedulePolicy.shouldCheckAutomatically(
                automaticallyChecksForUpdates: true,
                launchedAt: launch,
                lastInSessionCheckAt: succeededAt,
                lastPersistedCheckAt: laterFailedAttempt,
                now: laterFailedAttempt.addingTimeInterval(30 * 60)
            )
        )
    }

    @Test("Update preferences decode leniently with true defaults")
    func preferencesDecoding() throws {
        let defaultPrefs = UserPreferences()
        #expect(defaultPrefs.automaticallyChecksForUpdates == true)
        #expect(defaultPrefs.automaticallyInstallsUpdates == true)

        let emptyDecoded = try JSONDecoder().decode(UserPreferences.self, from: Data("{}".utf8))
        #expect(emptyDecoded.automaticallyChecksForUpdates == true)
        #expect(emptyDecoded.automaticallyInstallsUpdates == true)

        let malformedDecoded = try JSONDecoder().decode(
            UserPreferences.self,
            from: Data(#"{"automaticallyChecksForUpdates":"yes","automaticallyInstallsUpdates":1}"#.utf8)
        )
        #expect(malformedDecoded.automaticallyChecksForUpdates == true)
        #expect(malformedDecoded.automaticallyInstallsUpdates == true)

        let disabled = UserPreferences(automaticallyChecksForUpdates: false, automaticallyInstallsUpdates: false)
        let roundTripped = try JSONDecoder().decode(UserPreferences.self, from: JSONEncoder().encode(disabled))
        #expect(roundTripped.automaticallyChecksForUpdates == false)
        #expect(roundTripped.automaticallyInstallsUpdates == false)
    }

    @Test("CommandRunner whitelisted hdiutil invocations have fixed binary and arguments")
    func hdiutilCommandRunnerInvocations() async throws {
        let attach = WhitelistedInvocation.hdiutilAttach(mountPoint: "/tmp/m", dmgPath: "/tmp/Quota-1.2.0.dmg")
        #expect(attach.tool == nil)
        #expect(attach.fixedExecutablePath == "/usr/bin/hdiutil")
        #expect(attach.arguments == ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", "/tmp/m", "/tmp/Quota-1.2.0.dmg"])
        #expect(attach.environmentOverrides.isEmpty)

        let detach = WhitelistedInvocation.hdiutilDetach(mountPoint: "/tmp/m", force: false)
        #expect(detach.tool == nil)
        #expect(detach.fixedExecutablePath == "/usr/bin/hdiutil")
        #expect(detach.arguments == ["detach", "/tmp/m"])
        #expect(detach.environmentOverrides.isEmpty)

        let forceDetach = WhitelistedInvocation.hdiutilDetach(mountPoint: "/tmp/m", force: true)
        #expect(forceDetach.arguments == ["detach", "/tmp/m", "-force"])

        let runner = CommandRunner()
        do {
            _ = try await runner.run(.hdiutilAttach(mountPoint: "-bad", dmgPath: "/tmp/a.dmg"))
            Issue.record("Expected non-absolute mountPoint rejection")
        } catch let error as SourceError {
            if case .nonZeroExit = error {
            } else {
                Issue.record("Unexpected error \(error)")
            }
        }
    }

    @Test("UpdateInstaller validates staged bundle metadata, retries detach with -force, and cleans up on failure")
    func installerValidatesMetadataAndInstalls() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("quota-installer-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let targetDir = root.appendingPathComponent("Apps", isDirectory: true)
        let runningBundleURL = targetDir.appendingPathComponent("Quota.app", isDirectory: true)
        try createMinimalAppBundle(at: runningBundleURL, bundleID: "com.yuhanwang.quota", version: "1.1.0", marker: "old")

        let sourceDir = root.appendingPathComponent("DmgSource", isDirectory: true)
        let newBundleInSource = sourceDir.appendingPathComponent("Quota.app", isDirectory: true)
        try createMinimalAppBundle(at: newBundleInSource, bundleID: "com.yuhanwang.quota", version: "1.2.0", marker: "new")

        let wrongIDBundle = root.appendingPathComponent("WrongID.app", isDirectory: true)
        try createMinimalAppBundle(at: wrongIDBundle, bundleID: "com.example.other", version: "1.2.0", marker: "bad")
        do {
            try UpdateInstaller.validateStagedBundleMetadata(
                at: wrongIDBundle,
                expectedVersion: try #require(AppVersion(string: "1.2.0")),
                runningVersion: try #require(AppVersion(string: "1.1.0"))
            )
            Issue.record("Expected invalid bundle identifier error")
        } catch let error as AppUpdateError {
            #expect(error == .invalidAppBundle("invalid CFBundleIdentifier"))
        }

        let downgradeBundle = root.appendingPathComponent("Downgrade.app", isDirectory: true)
        try createMinimalAppBundle(at: downgradeBundle, bundleID: "com.yuhanwang.quota", version: "1.1.0", marker: "same")
        do {
            try UpdateInstaller.validateStagedBundleMetadata(
                at: downgradeBundle,
                expectedVersion: try #require(AppVersion(string: "1.1.0")),
                runningVersion: try #require(AppVersion(string: "1.1.0"))
            )
            Issue.record("Expected version mismatch error")
        } catch let error as AppUpdateError {
            #expect(error == .versionMismatch)
        }

        let downloadDir = root.appendingPathComponent("Download", isDirectory: true)
        try fm.createDirectory(at: downloadDir, withIntermediateDirectories: true)
        let dmgURL = downloadDir.appendingPathComponent("Quota-1.2.0.dmg", isDirectory: false)
        try Data("synthetic-dmg-bytes".utf8).write(to: dmgURL)
        let digest = try SHA256DigestHelper.sha256Hex(ofFileAt: dmgURL)

        let release = RemoteRelease(
            version: try #require(AppVersion(string: "1.2.0")),
            tagName: "v1.2.0",
            dmgAssetName: "Quota-1.2.0.dmg",
            sha256AssetName: "Quota-1.2.0.dmg.sha256",
            dmgURL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg")),
            sha256URL: try #require(URL(string: "https://github.com/yuhanwang14/Quota/releases/download/v1.2.0/Quota-1.2.0.dmg.sha256"))
        )
        let staged = StagedUpdateDownload(
            release: release,
            directoryURL: downloadDir,
            dmgURL: dmgURL,
            expectedSHA256: digest
        )

        let recorder = InvocationRecorder()
        let failSignatureInstaller = UpdateInstaller(
            runInvocation: { invocation in
                await recorder.record(invocation)
                if case .hdiutilAttach(let mountPoint, _) = invocation {
                    let mountedApp = URL(fileURLWithPath: mountPoint).appendingPathComponent("Quota.app", isDirectory: true)
                    try FileManager.default.copyItem(at: newBundleInSource, to: mountedApp)
                }
                if case .hdiutilDetach(let mountPoint, let force) = invocation {
                    if !force {
                        return ProcessOutput(exitCode: 1, stdout: Data(), stderr: Data(), durationMs: 1)
                    }
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: mountPoint).appendingPathComponent("Quota.app", isDirectory: true))
                }
                return ProcessOutput(exitCode: 0, stdout: Data(), stderr: Data(), durationMs: 1)
            },
            verifySignature: { _ in false },
            eligibilityProvider: { .eligible }
        )

        do {
            try await failSignatureInstaller.install(
                from: staged,
                runningBundleURL: runningBundleURL,
                runningVersion: try #require(AppVersion(string: "1.1.0"))
            )
            Issue.record("Expected signature verification failure")
        } catch let error as AppUpdateError {
            #expect(error == .signatureVerificationFailed)
        }

        let failedEvents = await recorder.events
        #expect(failedEvents == ["attach", "detach", "detach-force"])
        let markerAfterFail = try String(contentsOf: runningBundleURL.appendingPathComponent("Contents/Resources/marker.txt"), encoding: .utf8)
        #expect(markerAfterFail == "old")
        #expect(!fm.fileExists(atPath: downloadDir.path))
        #expect(try fm.contentsOfDirectory(atPath: targetDir.path) == ["Quota.app"])

        try fm.createDirectory(at: downloadDir, withIntermediateDirectories: true)
        try Data("synthetic-dmg-bytes".utf8).write(to: dmgURL)
        let successRecorder = InvocationRecorder()
        let installer = UpdateInstaller(
            runInvocation: { invocation in
                await successRecorder.record(invocation)
                if case .hdiutilAttach(let mountPoint, _) = invocation {
                    let mountedApp = URL(fileURLWithPath: mountPoint).appendingPathComponent("Quota.app", isDirectory: true)
                    try FileManager.default.copyItem(at: newBundleInSource, to: mountedApp)
                }
                if case .hdiutilDetach(let mountPoint, let force) = invocation {
                    if !force {
                        return ProcessOutput(exitCode: 1, stdout: Data(), stderr: Data(), durationMs: 1)
                    }
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: mountPoint).appendingPathComponent("Quota.app", isDirectory: true))
                }
                return ProcessOutput(exitCode: 0, stdout: Data(), stderr: Data(), durationMs: 1)
            },
            verifySignature: { _ in true },
            eligibilityProvider: { .eligible }
        )

        try await installer.install(
            from: staged,
            runningBundleURL: runningBundleURL,
            runningVersion: try #require(AppVersion(string: "1.1.0"))
        )

        let successEvents = await successRecorder.events
        #expect(successEvents == ["attach", "detach", "detach-force"])
        let installedMarker = try String(contentsOf: runningBundleURL.appendingPathComponent("Contents/Resources/marker.txt"), encoding: .utf8)
        #expect(installedMarker == "new")
        let installedMeta = try #require(UpdateInstaller.readBundleMetadata(at: runningBundleURL))
        #expect(installedMeta.shortVersionString == "1.2.0")
        #expect(!fm.fileExists(atPath: downloadDir.path))
        #expect(try fm.contentsOfDirectory(atPath: targetDir.path) == ["Quota.app"])
    }

    private func createMinimalAppBundle(at bundleURL: URL, bundleID: String, version: String, marker: String) throws {
        let fm = FileManager.default
        let contents = bundleURL.appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleShortVersionString": version,
            "CFBundleVersion": version
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        try marker.write(to: resources.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
    }
}

private actor InvocationRecorder {
    var events: [String] = []

    func record(_ invocation: WhitelistedInvocation) {
        switch invocation {
        case .hdiutilAttach:
            events.append("attach")
        case .hdiutilDetach(_, let force):
            events.append(force ? "detach-force" : "detach")
        case .ocxAccountList, .ocxUsage, .ocxCalendarUsage, .agyUsage, .agyAccountUsage:
            events.append("other")
        }
    }
}

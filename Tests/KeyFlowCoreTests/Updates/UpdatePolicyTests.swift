import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Update policy")
struct UpdatePolicyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3_600

    @Test("System versions parse one to three numeric parts and compare numerically")
    func systemVersionParsing() throws {
        #expect(SystemVersion("15") == SystemVersion(major: 15))
        #expect(SystemVersion("15.4") == SystemVersion(major: 15, minor: 4))
        #expect(SystemVersion("15.4.1") == SystemVersion(major: 15, minor: 4, patch: 1))
        for invalid in ["", "15.", ".4", "15.4.1.2", "15.x", "-1", "１５"] {
            #expect(SystemVersion(invalid) == nil)
        }
        #expect(try #require(SystemVersion("15.10")) > #require(SystemVersion("15.9")))
        #expect(SystemVersion(major: 26) > SystemVersion(major: 15, minor: 99, patch: 99))
        #expect(SystemVersion(major: 15).description == "15.0")
        #expect(SystemVersion(major: 15, minor: 4, patch: 1).description == "15.4.1")
        let current = SystemVersion(OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1))
        #expect(current == SystemVersion(major: 27, minor: 2, patch: 1))
    }

    @Test("Asking first is the default, and only Manual skips scheduled checks")
    func modes() {
        #expect(UpdateMode.default == .notify)
        #expect(UpdateMode.allCases.filter(\.checksAutomatically) == [.notify, .downloadAndAsk, .automatic])
        for mode in UpdateMode.allCases {
            #expect(!mode.displayName.isEmpty)
            #expect(!mode.detail.isEmpty)
            #expect(mode.id == mode.rawValue)
        }
    }

    @Test("Only a strictly newer build is an update, so nothing can downgrade")
    func evaluatorComparesBuilds() {
        let evaluator = UpdateEvaluator(currentBuild: 10, systemVersion: SystemVersion(major: 15))
        let older = UpdateManifestTests.manifest(build: 9)
        let same = UpdateManifestTests.manifest(build: 10)
        let newer = UpdateManifestTests.manifest(build: 11)
        #expect(evaluator.evaluate(older, skippedBuild: nil, userInitiated: true) == .upToDate)
        #expect(evaluator.evaluate(same, skippedBuild: nil, userInitiated: true) == .upToDate)
        #expect(evaluator.evaluate(newer, skippedBuild: nil, userInitiated: false) == .available(newer))
    }

    @Test("A skipped version stays hidden from scheduled checks only")
    func skippedVersion() {
        let evaluator = UpdateEvaluator(currentBuild: 10, systemVersion: SystemVersion(major: 15))
        let newer = UpdateManifestTests.manifest(build: 11)
        #expect(evaluator.evaluate(newer, skippedBuild: 11, userInitiated: false) == .skipped(newer))
        #expect(evaluator.evaluate(newer, skippedBuild: 11, userInitiated: true) == .available(newer))
        let newest = UpdateManifestTests.manifest(build: 12)
        #expect(evaluator.evaluate(newest, skippedBuild: 11, userInitiated: false) == .available(newest))
    }

    @Test("A release for a newer macOS is reported, not offered")
    func systemRequirement() {
        var manifest = UpdateManifestTests.manifest(build: 11)
        manifest.minimumSystemVersion = "26.1"
        let older = UpdateEvaluator(currentBuild: 10, systemVersion: SystemVersion(major: 26))
        let current = UpdateEvaluator(currentBuild: 10, systemVersion: SystemVersion(major: 26, minor: 1))
        #expect(older.evaluate(manifest, skippedBuild: nil, userInitiated: true) == .requiresNewerSystem(manifest))
        #expect(current.evaluate(manifest, skippedBuild: nil, userInitiated: true) == .available(manifest))
    }

    @Test("Checks are due a day after success and an hour after a failure")
    func schedule() {
        let schedule = UpdateCheckSchedule.standard
        #expect(schedule.isDue(lastSuccess: nil, lastAttempt: nil, now: now))
        #expect(!schedule.isDue(lastSuccess: now - 23 * hour, lastAttempt: now - 23 * hour, now: now))
        #expect(schedule.isDue(lastSuccess: now - 24 * hour, lastAttempt: now - 24 * hour, now: now))
        #expect(schedule.nextCheck(lastSuccess: now - 2 * hour, lastAttempt: nil, now: now) == now + 22 * hour)

        // A failure after an overdue success retries an hour after the failure.
        let failedAt = now - 0.5 * hour
        #expect(schedule.nextCheck(lastSuccess: now - 30 * hour, lastAttempt: failedAt, now: now) == failedAt + hour)
        #expect(!schedule.isDue(lastSuccess: now - 30 * hour, lastAttempt: failedAt, now: now))
        #expect(schedule.isDue(lastSuccess: nil, lastAttempt: now - 2 * hour, now: now))
        // A failed manual check does not pull a recent success's schedule forward.
        #expect(
            schedule.nextCheck(lastSuccess: now - 2 * hour, lastAttempt: now - hour, now: now) == now + 22 * hour
        )
    }

    @Test("Timestamps in the future (a clock moved back) never postpone a check")
    func clockMovedBack() {
        let schedule = UpdateCheckSchedule.standard
        #expect(schedule.isDue(lastSuccess: now + 48 * hour, lastAttempt: now + 48 * hour, now: now))
    }
}

import Testing

@testable import KeyFlowCore

@Suite("What's New policy")
struct WhatsNewPolicyTests {
    private func shows(
        previous: Int?, current: Int, unseen: Int? = nil, isNewInstallation: Bool = false
    ) -> Bool {
        WhatsNewPolicy.showsNotes(
            previousBuild: previous, currentBuild: current, unseenBuild: unseen, isNewInstallation: isNewInstallation)
    }

    @Test("Only a build newer than the last one is news, including the next beta of a version")
    func newerBuild() {
        #expect(shows(previous: 13, current: 14))
        #expect(shows(previous: 14, current: 15))
        #expect(!shows(previous: 14, current: 14))
        #expect(!shows(previous: 14, current: 13))
    }

    @Test("Without a recorded build, an existing setup was upgraded and a new one was not")
    func firstRecordedLaunch() {
        #expect(shows(previous: nil, current: 14))
        #expect(!shows(previous: nil, current: 14, isNewInstallation: true))
    }

    @Test("The welcome guide wins over a newer build and over unseen notes")
    func newInstallationWins() {
        #expect(!shows(previous: 13, current: 14, isNewInstallation: true))
        #expect(!shows(previous: 14, current: 14, unseen: 14, isNewInstallation: true))
    }

    @Test("Unseen notes stay available for their own build only")
    func unseenNotes() {
        #expect(shows(previous: 14, current: 14, unseen: 14))
        #expect(!shows(previous: 14, current: 13, unseen: 14))
        #expect(shows(previous: 14, current: 15, unseen: 14))
    }

    @Test("A copy without a build number never shows notes")
    func missingBuildNumber() {
        #expect(!shows(previous: nil, current: 0))
        #expect(!shows(previous: 14, current: 0, unseen: 0))
    }
}

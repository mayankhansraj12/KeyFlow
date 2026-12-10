import Testing

@testable import KeyFlowApp

@Suite("Release notes and alert text")
struct ReleaseNotesAndAlertTextTests {
    @Test("Headings become bold lines and list items become bullets")
    func releaseNotes() {
        let formatted = ReleaseNotesFormatter.format(
            "# KeyFlow 0.3.0\n\n## Highlights\n- New sidebar\n* Overview page\nPlain text #1")
        #expect(formatted == "**KeyFlow 0.3.0**\n\n**Highlights**\n•  New sidebar\n•  Overview page\nPlain text #1")
        #expect(ReleaseNotesFormatter.format("#Not a heading") == "#Not a heading")
        #expect(ReleaseNotesFormatter.format("  \n") == "")
    }

    @Test("An alert's first sentence becomes its title")
    func alertSplit() {
        let split = AlertTextLayout.split("KeyFlow could not save. The disk is full. Free some space.")
        #expect(split.title == "KeyFlow could not save.")
        #expect(split.detail == "The disk is full. Free some space.")
        let single = AlertTextLayout.split("Settings saved")
        #expect(single.title == "Settings saved")
        #expect(single.detail.isEmpty)
    }
}

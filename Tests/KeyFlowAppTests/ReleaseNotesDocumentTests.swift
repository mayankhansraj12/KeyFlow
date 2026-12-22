import Foundation
import Testing

@testable import KeyFlowApp

/// The repository's own release notes, found from this file's location.
enum RepositoryReleaseNotes {
    static let documentation = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "docs")

    static func markdown(_ version: String) throws -> String {
        try String(contentsOf: documentation.appending(path: "RELEASE_NOTES_\(version).md"), encoding: .utf8)
    }
}

@Suite("Release notes document")
struct ReleaseNotesDocumentTests {
    @Test("Wrapped lines join their paragraph or bullet, and headings stand alone")
    func joinsWrappedLines() throws {
        let document = try #require(
            ReleaseNotesDocument(
                markdown: """
                    # KeyFlow 1.0

                    An introduction
                    over two lines.

                    ## Highlights
                    - **First.** Wrapped
                      onto a second line.
                    * Second
                    Text after a bullet joins it.

                    Another paragraph.
                    ### Details
                    #Not a heading
                    """))
        #expect(
            document.blocks == [
                .paragraph("An introduction over two lines."),
                .heading("Highlights"),
                .bullet("**First.** Wrapped onto a second line."),
                .bullet("Second Text after a bullet joins it."),
                .paragraph("Another paragraph."),
                .heading("Details"),
                .paragraph("#Not a heading"),
            ])
    }

    @Test("The title, callouts, and GitHub-only sections are left out")
    func omitsWhatOnlyMakesSenseOnGitHub() throws {
        let document = try #require(
            ReleaseNotesDocument(
                markdown: """
                    # KeyFlow 1.0 — Unreleased draft

                    > [!WARNING]
                    > This is a draft.
                    >
                    > It has two paragraphs
                    and an unmarked line.

                    > A plain quotation.

                    ## Installation and updates
                    Download it.
                    ### From the DMG
                    - Open it.
                    ## Fixes
                    - One fix.
                    ## Known Limitations
                    See [status](STATUS.md).
                    """))
        #expect(document.blocks == [.paragraph("A plain quotation."), .heading("Fixes"), .bullet("One fix.")])
    }

    @Test("Notes with nothing to show are no document")
    func emptyNotes() {
        #expect(ReleaseNotesDocument(markdown: "") == nil)
        #expect(
            ReleaseNotesDocument(markdown: "# KeyFlow 1.0\n\n> [!NOTE]\n> Draft.\n\n## Known limitations\nNone.") == nil
        )
    }

    @Test("Windows line endings read the same as Unix ones")
    func windowsLineEndings() {
        let unix = "## Highlights\n\n- One\n  bullet.\n- Two."
        let windows = unix.replacing("\n", with: "\r\n")
        #expect(ReleaseNotesDocument(markdown: windows) == ReleaseNotesDocument(markdown: unix))
    }

    @Test("Bold and code are styled, https links stay, and every other link becomes plain text")
    func inlineMarkdown() {
        let text = ReleaseNotesDocument.inlineText(
            "**Bold**, `code`, [site](https://example.com), [notes](RELEASE_NOTES_0.5.0.md), "
                + "[plain](http://example.com), and [run](keyflow://run/x).")
        #expect(String(text.characters) == "Bold, code, site, notes, plain, and run.")
        #expect(text.runs.compactMap(\.link) == [URL(string: "https://example.com")].compactMap(\.self))
        let intents = text.runs.compactMap { run in
            run.inlinePresentationIntent.map { (String(text[run.range].characters), $0) }
        }
        #expect(intents.map(\.0) == ["Bold", "code"])
        #expect(intents.map(\.1) == [.stronglyEmphasized, .code])
    }

    @Test("The 0.6.0 notes become an introduction, highlights, and changes")
    func releasedNotes() throws {
        let document = try #require(ReleaseNotesDocument(markdown: RepositoryReleaseNotes.markdown("0.6.0")))
        #expect(document.blocks.count == 8)
        #expect(
            document.blocks.first
                == .paragraph(
                    "Released 2026-12-11. KeyFlow 0.6.0 adds sequences, Insert Text, and opt-in keyflow:// links. "
                        + "The previous release is [KeyFlow 0.5.0](RELEASE_NOTES_0.5.0.md)."))
        #expect(document.blocks[1] == .heading("Highlights"))
        #expect(
            document.blocks[3]
                == .bullet("**Insert Text.** Type a saved phrase anywhere, without touching the clipboard."))
        #expect(document.blocks[5] == .heading("Changes worth knowing"))
        #expect(
            document.blocks.last
                == .bullet(
                    "KeyFlow now registers the keyflow:// link type with macOS. Links do nothing until you turn them on."
                ))
    }

    @Test("The 0.7.0 notes, a draft while betas ship, never mention that they are one")
    func betaNotes() throws {
        let document = try #require(ReleaseNotesDocument(markdown: RepositoryReleaseNotes.markdown("0.7.0")))
        #expect(document.blocks.contains(.heading("Highlights")))
        #expect(
            document.blocks.contains(
                .bullet(
                    "**A beta channel.** Choose **Beta** under Updates to try new features before everyone else. "
                        + "You still get every stable release, and switching back to Stable never installs an older "
                        + "version.")))
        for block in document.blocks {
            let text = Self.renderedText(block)
            #expect(!text.localizedCaseInsensitiveContains("draft"))
            #expect(!text.localizedCaseInsensitiveContains("unreleased"))
        }
    }

    @Test(
        "Every version's notes render without leftover Markdown",
        arguments: ["0.2.0", "0.3.0", "0.4.0", "0.5.0", "0.6.0", "0.7.0"])
    func everyVersion(_ version: String) throws {
        let document = try #require(ReleaseNotesDocument(markdown: RepositoryReleaseNotes.markdown(version)))
        #expect(document.blocks.contains(.heading("Highlights")))
        for omitted in ["Installation and updates", "Known limitations"] {
            #expect(!document.blocks.contains(.heading(omitted)))
        }
        for text in document.blocks.map(Self.renderedText) {
            #expect(!text.isEmpty)
            #expect(!text.contains("**") && !text.contains("](") && !text.contains("[!"), "\(text)")
            #expect(!text.hasPrefix("- ") && !text.hasPrefix("#") && !text.hasPrefix(">"), "\(text)")
        }
    }

    @Test("The bundled notes are read from the app's resources, and a bundle without them has no document")
    func bundledNotes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "KeyFlow-Notes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let development = try makeBundle(in: directory.appending(path: "Development"), notes: nil)
        #expect(ReleaseNotesDocument.bundled(in: development) == nil)
        let packaged = try makeBundle(in: directory.appending(path: "Packaged"), notes: "# Title\n\nBundled.")
        #expect(ReleaseNotesDocument.bundled(in: packaged)?.blocks == [.paragraph("Bundled.")])
    }

    private func makeBundle(in directory: URL, notes: String?) throws -> Bundle {
        let resources = directory.appending(path: "Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try notes.map { try Data($0.utf8).write(to: resources.appending(path: "ReleaseNotes.md")) }
        return try #require(Bundle(url: directory))
    }

    private static func renderedText(_ block: ReleaseNotesDocument.Block) -> String {
        switch block {
        case let .heading(text), let .paragraph(text), let .bullet(text):
            String(ReleaseNotesDocument.inlineText(text).characters)
        }
    }
}

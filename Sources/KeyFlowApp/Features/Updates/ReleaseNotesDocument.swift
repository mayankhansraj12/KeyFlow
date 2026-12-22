import Foundation

/// KeyFlow's release notes as blocks the What's New window can lay out.
///
/// Reads the Markdown the notes use: headings, paragraphs and bullets that wrap
/// over several lines, and inline bold, links, and code. It leaves out what
/// only makes sense on GitHub: the title, callouts such as a beta's
/// "unreleased draft" warning, and the sections about installing KeyFlow and
/// known limitations.
struct ReleaseNotesDocument: Equatable, Sendable {
    enum Block: Equatable, Sendable {
        case heading(String)
        case paragraph(String)
        case bullet(String)
    }

    static let omittedSections: Set<String> = ["installation and updates", "known limitations"]

    /// Blocks in order; their text still contains inline Markdown.
    let blocks: [Block]

    /// Nil when the notes contain nothing to show.
    init?(markdown: String) {
        var parser = Parser()
        for line in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            parser.read(ReleaseNotesLine(line))
        }
        guard !parser.blocks.isEmpty else { return nil }
        blocks = parser.blocks
    }

    /// Styles a block's inline Markdown. Only https links stay clickable: the
    /// notes' relative links point into the repository, not the app.
    static func inlineText(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let text = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        return text.transformingAttributes(\.link) { link in
            if link.value?.scheme?.lowercased() != "https" { link.value = nil }
        }
    }
}

extension ReleaseNotesDocument {
    /// The notes `Scripts/build-app.sh` puts in the app, or nil in a copy
    /// without them, such as a development build.
    static func bundled(in bundle: Bundle = .main) -> ReleaseNotesDocument? {
        guard let url = bundle.url(forResource: "ReleaseNotes", withExtension: "md"),
            let markdown = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        return ReleaseNotesDocument(markdown: markdown)
    }
}

private struct Parser {
    private(set) var blocks: [ReleaseNotesDocument.Block] = []
    private var hasSkippedTitle = false
    /// The heading level of the section being left out, if any.
    private var omittedLevel: Int?
    private var isInCallout = false
    /// Whether the next line of text belongs to the last block.
    private var isBlockOpen = false

    mutating func read(_ line: ReleaseNotesLine) {
        switch line {
        case let .heading(level, title):
            endBlock()
            startSection(level: level, title: title)
        case let .bullet(text):
            endBlock()
            append(.bullet(text.trimmingCharacters(in: .whitespaces)))
        case let .text(line):
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                endBlock()
            } else if text.hasPrefix(">") {
                readQuote(text.drop(while: { $0 == ">" || $0 == " " }))
            } else {
                readText(text)
            }
        }
    }

    private mutating func startSection(level: Int, title: String) {
        if level == 1, !hasSkippedTitle, blocks.isEmpty {
            hasSkippedTitle = true
            return
        }
        // A subsection of an omitted section is omitted with it.
        if let omittedLevel, level > omittedLevel { return }
        omittedLevel = ReleaseNotesDocument.omittedSections.contains(title.lowercased()) ? level : nil
        if !title.isEmpty { append(.heading(title)) }
        isBlockOpen = false
    }

    private mutating func readQuote(_ text: Substring) {
        if text.hasPrefix("[!") {
            endBlock()
            isInCallout = true
        } else {
            readText(String(text))
        }
    }

    /// Adds a line to the open block, or starts a paragraph. A callout ends at
    /// the first empty line, as on GitHub.
    private mutating func readText(_ text: String) {
        guard !isInCallout, omittedLevel == nil, !text.isEmpty else { return }
        guard isBlockOpen, let last = blocks.last else {
            append(.paragraph(text))
            return
        }
        switch last {
        case let .paragraph(existing): blocks[blocks.count - 1] = .paragraph(existing + " " + text)
        case let .bullet(existing): blocks[blocks.count - 1] = .bullet(existing + " " + text)
        case .heading: append(.paragraph(text))
        }
    }

    private mutating func append(_ block: ReleaseNotesDocument.Block) {
        guard omittedLevel == nil else { return }
        blocks.append(block)
        isBlockOpen = true
    }

    private mutating func endBlock() {
        isBlockOpen = false
        isInCallout = false
    }
}

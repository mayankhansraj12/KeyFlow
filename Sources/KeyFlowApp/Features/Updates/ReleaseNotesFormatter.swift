import Foundation

/// Prepares Markdown release notes for an inline-Markdown text view: leading
/// `#` headings become bold lines and `- ` / `* ` items become bullets.
enum ReleaseNotesFormatter {
    static func format(_ notes: String) -> String {
        notes
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(formatLine)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func formatLine(_ line: Substring) -> String {
        switch ReleaseNotesLine(line) {
        case let .heading(_, title): title.isEmpty ? "" : "**\(title)**"
        case let .bullet(text): "•  " + text
        case let .text(text): text
        }
    }
}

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
        let trimmed = line.drop(while: { $0 == " " })
        let level = trimmed.prefix(while: { $0 == "#" }).count
        if (1...6).contains(level), trimmed.dropFirst(level).first == " " {
            let title = trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? "" : "**\(title)**"
        }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            return "•  " + trimmed.dropFirst(2)
        }
        return String(line)
    }
}

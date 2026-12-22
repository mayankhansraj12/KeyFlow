import Foundation

/// One line of Markdown release notes, classified the same way for the update
/// prompt and the What's New window.
enum ReleaseNotesLine: Equatable {
    case heading(level: Int, title: String)
    case bullet(String)
    /// Anything else, unchanged, including an empty line.
    case text(String)

    init(_ line: Substring) {
        let trimmed = line.drop(while: { $0 == " " })
        let level = trimmed.prefix(while: { $0 == "#" }).count
        if (1...6).contains(level), trimmed.dropFirst(level).first == " " {
            self = .heading(level: level, title: trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces))
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            self = .bullet(String(trimmed.dropFirst(2)))
        } else {
            self = .text(String(line))
        }
    }
}

import Foundation

/// Splits an alert message into a short title (its first sentence) and the
/// explanation that follows, the way macOS alerts read best.
enum AlertTextLayout {
    static func split(_ message: String) -> (title: String, detail: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = text.firstRange(of: ". ")?.lowerBound else { return (text, "") }
        let title = String(text[...end])
        let detail = text[text.index(after: end)...].trimmingCharacters(in: .whitespaces)
        return (title, detail)
    }
}

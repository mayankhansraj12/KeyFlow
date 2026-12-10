import AppKit
import SwiftUI

/// Resolves a stored application value once per value and keeps the result, so
/// list rows do not touch the file system on every render.
@MainActor
final class ApplicationSelectionCache {
    static let shared = ApplicationSelectionCache()

    private var entries: [String: ApplicationSelection?] = [:]

    func selection(for storedValue: String) -> ApplicationSelection? {
        guard !storedValue.isEmpty else { return nil }
        if let cached = entries[storedValue] { return cached }
        let resolved = ApplicationSelection.resolve(storedValue: storedValue)
        entries[storedValue] = resolved
        return resolved
    }
}

/// An application's icon, or a dashed placeholder before one is chosen.
struct ApplicationIconView: View {
    let selection: ApplicationSelection?
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let selection {
                Image(nsImage: selection.icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.18)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

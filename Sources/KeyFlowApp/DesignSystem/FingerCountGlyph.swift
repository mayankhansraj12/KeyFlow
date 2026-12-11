import SwiftUI

/// A row of dots showing how many fingers a gesture uses. Decorative: the text
/// beside it always states the count.
struct FingerCountGlyph: View {
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<max(0, min(count, 5)), id: \.self) { _ in
                Circle().frame(width: 5, height: 5)
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

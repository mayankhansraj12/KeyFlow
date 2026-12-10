import SwiftUI

/// A keyboard shortcut shown as a key cap. A placeholder chip has a dashed
/// border and reads "Not Set".
struct KeyChip: View {
    private let text: String
    private let isPlaceholder: Bool
    private let spokenLabel: String?

    init(_ text: String, isPlaceholder: Bool = false, accessibilityLabel: String? = nil) {
        self.text = text
        self.isPlaceholder = isPlaceholder
        spokenLabel = accessibilityLabel
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KFRadius.chip, style: .continuous)
        Text(isPlaceholder ? "Not Set" : text)
            .font(.kfKey)
            .foregroundStyle(isPlaceholder ? Color.secondary : Color.primary)
            .padding(.horizontal, KFSpacing.s)
            .padding(.vertical, KFSpacing.xxs + 1)
            .background(isPlaceholder ? Color.clear : KFSurface.card, in: shape)
            .overlay(
                shape.strokeBorder(
                    KFSurface.cardStroke,
                    style: StrokeStyle(lineWidth: 1, dash: isPlaceholder ? [3, 2] : [])
                )
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel ?? (isPlaceholder ? "Shortcut not set" : text))
    }
}

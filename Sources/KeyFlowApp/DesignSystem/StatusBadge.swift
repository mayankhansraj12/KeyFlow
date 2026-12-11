import SwiftUI

/// A small capsule stating a status in words, coloured by its tone.
struct StatusBadge: View {
    @Environment(\.colorSchemeContrast) private var contrast
    private let text: String
    private let tone: KFStatusTone
    private let systemImage: String?

    init(_ text: String, tone: KFStatusTone, systemImage: String? = nil) {
        self.text = text
        self.tone = tone
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: KFSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage).accessibilityHidden(true)
            }
            Text(text)
        }
        .font(.kfBadge)
        .foregroundStyle(contrast == .increased ? Color.primary : tone.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(KFSurface.tint(tone, contrast: contrast), in: Capsule())
        .overlay {
            if contrast == .increased {
                Capsule().strokeBorder(tone.color, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A coloured dot followed by a status in words.
struct StatusLabel: View {
    private let text: String
    private let tone: KFStatusTone

    init(_ text: String, tone: KFStatusTone) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        HStack(spacing: KFSpacing.s - 2) {
            Circle()
                .fill(tone.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }
}

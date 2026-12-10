import SwiftUI

/// Progress through a fixed sequence of named steps, such as onboarding or the
/// gesture creator. VoiceOver reads it as "Step 2 of 4, Teach".
struct StepIndicator: View {
    let steps: [String]
    let current: Int

    var body: some View {
        HStack(spacing: KFSpacing.s) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Capsule()
                        .fill(index <= current ? Color.accentColor : KFSurface.cardStroke)
                        .frame(width: KFSpacing.xl, height: 2)
                }
                HStack(spacing: KFSpacing.xs) {
                    ZStack {
                        Circle().fill(index <= current ? Color.accentColor : KFSurface.card)
                        Circle().strokeBorder(index <= current ? Color.accentColor : KFSurface.cardStroke)
                        if index < current {
                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                        } else {
                            Text("\(index + 1)")
                                .font(.kfBadge)
                                .foregroundStyle(index == current ? Color.white : Color.secondary)
                        }
                    }
                    .frame(width: 20, height: 20)
                    Text(step)
                        .font(.kfRowDetail.weight(index == current ? .semibold : .regular))
                        .foregroundStyle(index == current ? Color.primary : Color.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(steps: steps, current: current))
    }

    static func accessibilityText(steps: [String], current: Int) -> String {
        guard steps.indices.contains(current) else { return "" }
        return "Step \(current + 1) of \(steps.count), \(steps[current])"
    }
}

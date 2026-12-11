import SwiftUI

struct CalibrationContactView: View {
    let expectedCount: Int
    let detectedCount: Int
    let phase: GestureCalibrationRecognitionPhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(borderColor, lineWidth: 2)

                HStack(spacing: 18) {
                    ForEach(0..<expectedCount, id: \.self) { index in
                        Circle()
                            .fill(index < detectedCount ? Color.accentColor : Color.secondary.opacity(0.18))
                            .frame(width: 34, height: 34)
                            .overlay {
                                Circle()
                                    .stroke(Color.white.opacity(index < detectedCount ? 0.7 : 0), lineWidth: 2)
                            }
                            .scaleEffect(index < detectedCount && !reduceMotion ? 1.04 : 1)
                    }
                }
            }
            .frame(height: 150)

            HStack(spacing: 8) {
                Image(systemName: phase.icon)
                    .foregroundStyle(phase.color)
                Text(phase.label)
                    .font(.callout.weight(.medium))
                Text("•")
                    .foregroundStyle(.tertiary)
                Text("\(detectedCount) of \(expectedCount) contacts")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(detectedCount) of \(expectedCount) contacts. \(phase.label)")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: detectedCount)
    }

    private var borderColor: Color {
        detectedCount == expectedCount ? .accentColor.opacity(0.65) : Color.secondary.opacity(0.2)
    }
}

private extension GestureCalibrationRecognitionPhase {
    var label: String {
        switch self {
        case .waiting: "Waiting for contact"
        case .undecided: "Contacts detected"
        case .vertical: "Vertical movement recognized"
        case .horizontal: "Horizontal movement recognized"
        case .tap: "Tap recognized"
        case .physicalClick: "Physical click recognized"
        case .released: "Released"
        case .cancelled: "Gesture cancelled"
        }
    }

    var icon: String {
        switch self {
        case .waiting: "hand.raised"
        case .undecided: "circle.dotted"
        case .vertical: "arrow.up.and.down"
        case .horizontal: "arrow.left.and.right"
        case .tap: "hand.tap"
        case .physicalClick: "cursorarrow.click"
        case .released: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .released, .tap, .physicalClick: .green
        case .cancelled: .orange
        case .waiting, .undecided, .vertical, .horizontal: .accentColor
        }
    }
}

import KeyFlowCore
import SwiftUI

/// The one rendering of gesture conflicts, used by the Library inspector, the
/// editor sheet, and the creator. Blocking items come first.
struct GestureConflictList: View {
    let conflicts: [GestureConflict]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sorted.enumerated()), id: \.offset) { index, conflict in
                if index > 0 {
                    Divider().padding(.leading, KFLayout.rowPaddingH + KFLayout.rowIconWidth + KFSpacing.s)
                }
                row(conflict)
            }
        }
    }

    private var sorted: [GestureConflict] {
        conflicts.enumerated()
            .sorted { lhs, rhs in
                lhs.element.severity == rhs.element.severity
                    ? lhs.offset < rhs.offset : lhs.element.severity > rhs.element.severity
            }
            .map(\.element)
    }

    private func row(_ conflict: GestureConflict) -> some View {
        let tone = conflict.severity.tone
        return HStack(alignment: .firstTextBaseline, spacing: KFSpacing.s) {
            Image(systemName: conflict.severity == .allowedWithWarning ? "info.circle.fill" : tone.symbol)
                .foregroundStyle(tone.color)
                .frame(width: KFLayout.rowIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(conflict.title).font(.kfRowTitle.weight(.medium))
                Text(conflict.explanation)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(conflict.suggestion)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
        .accessibilityElement(children: .combine)
    }
}

extension GestureConflictSeverity {
    var tone: KFStatusTone {
        switch self {
        case .qualified: .positive
        case .allowedWithWarning: .neutral
        case .needsChange, .blocked: .caution
        }
    }
}

extension GestureConflictReport {
    var isBlocking: Bool { outcome >= .needsChange }
}

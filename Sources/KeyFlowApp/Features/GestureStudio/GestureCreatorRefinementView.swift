import SwiftUI

struct GestureCreatorRefinementView: View {
    @ObservedObject var creator: GestureCreatorModel

    var body: some View {
        if let conflict = creator.blockingConflict {
            if creator.didPassAllRecordedExamples {
                StatusLabel("All examples passed", tone: .positive)
            }
            VStack(alignment: .leading, spacing: KFSpacing.xs) {
                StatusLabel(conflict.title, tone: .caution)
                    .font(.kfRowTitle.weight(.semibold))
                Text(conflict.explanation)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(conflict.suggestion)
                    .font(.kfRowDetail.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Change Gesture Setup") { creator.reset() }
                .buttonStyle(.borderedProminent)
        } else {
            StatusLabel("Needs refinement", tone: .caution)
            if creator.canReviseTeachingExamples {
                Button("Replace Last Teaching Example") { creator.reviseTeachingExamples() }
            }
        }
    }
}

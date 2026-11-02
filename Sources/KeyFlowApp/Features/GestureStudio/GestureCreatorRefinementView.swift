import SwiftUI

struct GestureCreatorRefinementView: View {
    @ObservedObject var creator: GestureCreatorModel

    var body: some View {
        if let conflict = creator.blockingConflict {
            if creator.didPassAllRecordedExamples {
                Label("All examples passed", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(Color.green)
            }
            VStack(alignment: .leading, spacing: 5) {
                Label(conflict.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.orange)
                Text(conflict.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(conflict.suggestion)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.orange)
            }
            Button("Change Gesture Setup") { creator.reset() }
                .buttonStyle(.borderedProminent)
        } else {
            Label("Needs refinement", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(Color.orange)
            if creator.canReviseTeachingExamples {
                Button("Replace Last Teaching Example") { creator.reviseTeachingExamples() }
            }
        }
    }
}

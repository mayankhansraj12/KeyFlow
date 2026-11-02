import KeyFlowCore
import SwiftUI

struct GestureActionAssignmentView: View {
    @ObservedObject var creator: GestureCreatorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if creator.stage == .saved {
                savedContent
            } else {
                assignmentControls
                conflictNotice
                errorNotice
                saveControls
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var header: some View {
        HStack {
            Label(
                creator.stage == .saved
                    ? (creator.isEditingExistingGesture ? "Gesture Updated" : "Saved to Library")
                    : (creator.isEditingExistingGesture ? "Action & Update" : "Action & Save"),
                systemImage: creator.stage == .saved ? "checkmark.circle.fill" : "bolt.badge.checkmark"
            )
            .font(.headline)
            Spacer()
            if creator.isSaving { ProgressView().controlSize(.small) }
        }
    }

    private var savedContent: some View {
        Group {
            Text("The processed gesture definition is stored. Raw recording examples have been destroyed.")
                .foregroundStyle(.secondary)
            Button("Create Another Gesture") { creator.prepareForCreation() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var assignmentControls: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text("Action")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker(
                    "Action",
                    selection: Binding<ActionKind?>(
                        get: { creator.selectedActionKind },
                        set: { creator.selectActionKind($0) }
                    )
                ) {
                    Text("Unassigned").tag(nil as ActionKind?)
                    ForEach(creator.compatibleActionKinds) { kind in
                        Text(kind.displayName).tag(kind as ActionKind?)
                    }
                }
                .labelsHidden()
                .frame(width: 250)
            }
            if creator.selectedActionKind == .launchApplication {
                applicationControl
            }
            Spacer(minLength: 0)
        }
    }

    private var applicationControl: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Application")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if let application = ApplicationSelection.resolve(
                    storedValue: creator.selectedActionValue
                ) {
                    Image(nsImage: application.icon)
                        .resizable()
                        .frame(width: 28, height: 28)
                    Text(application.name).lineLimit(1)
                } else {
                    Text("No application selected")
                        .foregroundStyle(.secondary)
                }
                Button("Choose…") { creator.chooseApplication() }
            }
        }
    }

    @ViewBuilder
    private var conflictNotice: some View {
        if let conflict = creator.enableConflictReport?.conflicts.first {
            Label(conflict.explanation, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(conflict.severity >= .needsChange ? Color.orange : Color.secondary)
        }
    }

    @ViewBuilder
    private var errorNotice: some View {
        if let saveError = creator.saveError {
            Label(saveError, systemImage: "xmark.octagon.fill")
                .font(.footnote)
                .foregroundStyle(Color.red)
        }
    }

    private var saveControls: some View {
        HStack {
            Button(creator.isEditingExistingGesture ? "Update Disabled" : "Save Disabled") {
                Task { await creator.saveQualifiedDefinition(enabled: false) }
            }
            .disabled(creator.isSaving)
            Button(creator.isEditingExistingGesture ? "Enable & Update" : "Enable & Save") {
                Task { await creator.saveQualifiedDefinition(enabled: true) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                !creator.canSaveEnabled
                    || (creator.enableConflictReport?.outcome ?? .qualified) >= .needsChange
            )
            Spacer()
            Text("Saving disabled is allowed without an assigned action.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

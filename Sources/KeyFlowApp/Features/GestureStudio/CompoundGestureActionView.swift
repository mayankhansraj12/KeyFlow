import AppKit
import KeyFlowCore
import SwiftUI

struct CompoundGestureActionView: View {
    @ObservedObject var builder: CompoundGestureBuilderModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(
                    builder.stage == .saved ? "Saved to Library" : "Action & Save",
                    systemImage: builder.stage == .saved ? "checkmark.circle.fill" : "bolt.badge.checkmark"
                )
                .font(.headline)
                Spacer()
                if builder.isSaving { ProgressView().controlSize(.small) }
            }
            if builder.stage == .saved {
                Text("The sequence is stored. Qualification evidence has been destroyed.")
                    .foregroundStyle(.secondary)
                Button("Create Another Sequence") { builder.reset() }
                    .buttonStyle(.borderedProminent)
            } else {
                controls
                conflictNotice
                errorNotice
                saveControls
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text("Action")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker(
                    "Action",
                    selection: Binding<ActionKind?>(
                        get: { builder.selectedActionKind },
                        set: { builder.selectActionKind($0) }
                    )
                ) {
                    Text("Unassigned").tag(nil as ActionKind?)
                    ForEach(builder.compatibleActionKinds) { kind in
                        Text(kind.displayName).tag(kind as ActionKind?)
                    }
                }
                .labelsHidden()
                .frame(width: 250)
            }
            if builder.selectedActionKind == .launchApplication {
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
                if let application = ApplicationSelection.resolve(storedValue: builder.selectedActionValue) {
                    Image(nsImage: application.icon)
                        .resizable()
                        .frame(width: 28, height: 28)
                    Text(application.name).lineLimit(1)
                } else {
                    Text("No application selected").foregroundStyle(.secondary)
                }
                Button("Choose…") { builder.chooseApplication() }
            }
        }
    }

    @ViewBuilder
    private var conflictNotice: some View {
        if let conflict = builder.enableConflictReport?.conflicts.first {
            Label(conflict.explanation, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(conflict.severity >= .needsChange ? Color.orange : Color.secondary)
        }
    }

    @ViewBuilder
    private var errorNotice: some View {
        if let saveError = builder.saveError {
            Label(saveError, systemImage: "xmark.octagon.fill")
                .font(.footnote)
                .foregroundStyle(Color.red)
        }
    }

    private var saveControls: some View {
        HStack {
            Button("Save Disabled") {
                Task { await builder.saveQualifiedDefinition(enabled: false) }
            }
            .disabled(builder.isSaving)
            Button("Enable & Save") {
                Task { await builder.saveQualifiedDefinition(enabled: true) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!builder.canSaveEnabled)
            Spacer()
            Text("Saving disabled is allowed without an assigned action.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

import KeyFlowCore
import SwiftUI

struct GestureDefinitionEditorView: View {
    @StateObject private var editor: GestureDefinitionEditorModel
    @ObservedObject var library: GestureLibraryModel
    let onReteach: (CustomGestureDefinition) -> Void
    @Environment(\.dismiss) private var dismiss

    init(
        definition: CustomGestureDefinition,
        library: GestureLibraryModel,
        onReteach: @escaping (CustomGestureDefinition) -> Void
    ) {
        _editor = StateObject(wrappedValue: GestureDefinitionEditorModel(definition: definition))
        self.library = library
        self.onReteach = onReteach
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    identitySection
                    if editor.hasShape {
                        shapeSection
                        matchRequirementSection
                    }
                    coexistenceSection
                    retestNotice
                    conflictSection
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 580, idealHeight: 680)
        .background(Color(nsColor: .windowBackgroundColor))
        .textSelection(.disabled)
        .onAppear { library.clearOperationMessages() }
        .onChange(of: editor.displayName) { _, _ in clearTransientError() }
        .onChange(of: editor.fingerCount) { _, _ in clearTransientError() }
        .onChange(of: editor.shapeMatchThresholdPercentage) { _, _ in clearTransientError() }
        .onChange(of: editor.coexistence) { _, _ in clearTransientError() }
        .onChange(of: editor.initialZone) { _, _ in clearTransientError() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: editor.original.gestureSymbolName)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 42, height: 42)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text("Edit Gesture").font(.title3.weight(.semibold))
                Text("Adjust the saved recognizer directly. Recognition changes need a new Test Lab pass.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
    }

    private var identitySection: some View {
        editorSection("Gesture", icon: "hand.draw") {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Gesture name", text: $editor.displayName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Text(
                        "\(editor.trimmedDisplayName.count) / \(CustomGestureValidator.maximumNameLength)"
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(editor.isDisplayNameValid ? Color.secondary : Color.red)
                }
                LabeledContent("Learned behavior", value: editor.original.conciseBehavior)
                HStack {
                    Text("Fingers")
                    Spacer()
                    Picker(
                        "Fingers",
                        selection: Binding(
                            get: { editor.fingerCount },
                            set: { editor.updateFingerCount($0) }
                        )
                    ) {
                        ForEach(editor.availableFingerCounts, id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 260)
                }
            }
        }
    }

    private var shapeSection: some View {
        editorSection("Path Flexibility", icon: "scribble.variable") {
            VStack(alignment: .leading, spacing: 12) {
                Label("The shape already works anywhere on the trackpad.", systemImage: "location.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                GestureShapeFlexibilityPicker(
                    selection: Binding(
                        get: { editor.shapeFlexibility },
                        set: { editor.chooseShapeFlexibility($0) }
                    ),
                    unavailable: editor.unavailableShapeFlexibilities,
                    onUnavailableSelection: editor.chooseShapeFlexibility
                )
                if !editor.unavailableShapeFlexibilities.isEmpty {
                    Label(
                        "A stricter taught-size or taught-angle setting needs new examples because that information is not present in the saved normalized template.",
                        systemImage: "info.circle"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var matchRequirementSection: some View {
        editorSection("Match Requirement", icon: "scope") {
            GestureMatchThresholdControl(percentage: $editor.shapeMatchThresholdPercentage)
        }
    }

    private var coexistenceSection: some View {
        editorSection("macOS Coexistence", icon: "hand.raised") {
            if editor.canChangeCoexistence {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Policy", selection: $editor.coexistence) {
                        Text("Preserve macOS Until Match").tag(CustomGestureCoexistence.lateSuppression)
                        if editor.fingerCount >= 3, editor.shapeFlexibility != .freeTransform {
                            Text("Reserve From Contact Start").tag(CustomGestureCoexistence.earlyReservation)
                        }
                    }
                    .pickerStyle(.segmented)
                    if editor.coexistence == .earlyReservation {
                        Picker("Required start area", selection: $editor.initialZone) {
                            ForEach(GestureSurfaceZone.allCases, id: \.self) { zone in
                                Text(zone.displayLabel).tag(zone)
                            }
                        }
                    }
                    Text(
                        editor.coexistence == .lateSuppression
                            ? "Recommended. Native gestures remain available until KeyFlow has a match."
                            : "The selected finger count and start area are reserved immediately."
                    )
                    .font(.footnote)
                    .foregroundStyle(editor.coexistence == .lateSuppression ? Color.secondary : Color.orange)
                }
            } else {
                Text("This sequence has a learned start condition and keeps its existing coexistence policy.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var retestNotice: some View {
        if editor.requiresRetest {
            Label(
                "These changes alter recognition. The gesture stays saved but will not run until it passes Test Lab again.",
                systemImage: "arrow.triangle.2.circlepath"
            )
            .font(.footnote)
            .foregroundStyle(Color.orange)
        }
    }

    @ViewBuilder
    private var conflictSection: some View {
        if let error = editor.errorMessage {
            Label(error, systemImage: "xmark.octagon.fill")
                .font(.callout)
                .foregroundStyle(Color.red)
        } else if let report = candidateConflictReport, let conflict = report.conflicts.first {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(conflict.title).font(.callout.weight(.semibold))
                    Text(conflict.explanation).font(.footnote)
                    Text(conflict.suggestion).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .foregroundStyle(report.outcome >= .needsChange ? Color.orange : Color.secondary)
        }
    }

    private var footer: some View {
        HStack {
            if editor.canReteach {
                Button("Re-teach from Examples…") {
                    let definition = editor.original
                    dismiss()
                    onReteach(definition)
                }
                .help("Use this only to replace the learned gesture family or recover discarded shape information.")
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
            Button("Save Changes") { save() }
                .buttonStyle(.borderedProminent)
                .disabled(library.isSaving || !editor.isDisplayNameValid || isSaveBlockedByConflict)
        }
        .padding(16)
    }

    private var candidateConflictReport: GestureConflictReport? {
        guard let candidate = try? editor.preparedDefinition() else { return nil }
        return library.introducedConflictReport(for: candidate, comparedTo: editor.original)
    }

    /// An enabled gesture is never saved with a new blocking conflict, and a
    /// candidate that cannot be analyzed counts as blocked.
    private var isSaveBlockedByConflict: Bool {
        guard let candidate = try? editor.preparedDefinition(), candidate.isEnabled else { return false }
        guard let report = candidateConflictReport else { return true }
        return report.outcome >= .needsChange
    }

    private func save() {
        do {
            let definition = try editor.preparedDefinition()
            Task {
                if await library.saveDefinition(definition) {
                    dismiss()
                } else {
                    editor.errorMessage =
                        library.errorMessage ?? "KeyFlow could not save the gesture settings."
                }
            }
        } catch {
            editor.errorMessage = error.localizedDescription
        }
    }

    private func clearTransientError() {
        editor.errorMessage = nil
        library.clearOperationMessages()
    }

    private func editorSection<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    }
}

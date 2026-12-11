import AppKit
import KeyFlowCore
import SwiftUI

/// Sequences: named lists of actions any shortcut or gesture can run.
struct SequencesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: ActionSequence?
    @State private var pendingDeletion: ActionSequence?

    var body: some View {
        SettingsPage("Sequences") {
            SettingsSection(
                "Sequences",
                footer: "A shortcut or custom gesture runs a sequence with the Run Sequence action."
            ) {
                if model.automation.sequences.isEmpty {
                    SettingsRow("No sequences yet", detail: "A sequence runs several actions in order, with waits.")
                } else {
                    ForEach(model.automation.sequences) { sequence in
                        row(for: sequence)
                    }
                }
            } accessory: {
                Button("New Sequence") {
                    if let created = model.addSequence() { editing = created }
                }
                .controlSize(.small)
                .disabled(!model.isConfigurationEditable)
            }
            externalTriggers
        }
        .sheet(item: $editing) { sequence in
            SequenceEditorView(sequence: sequence) { model.updateSequence($0) }
                .environment(\.availableSequences, model.automation.sequences)
        }
        .confirmationDialog(
            "Delete \(pendingDeletion?.name ?? "Sequence")?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { sequence in
            Button("Delete", role: .destructive) { model.deleteSequence(id: sequence.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Shortcuts and gestures that run it will show it as missing and do nothing.")
        }
    }

    private func row(for sequence: ActionSequence) -> some View {
        let issues = ActionSequenceValidator.validate(sequence)
        return SettingsRow(
            sequence.name,
            detail: issues.first?.message
                ?? "\(sequence.steps.count) step\(sequence.steps.count == 1 ? "" : "s")"
                + (sequence.allowsExternalTrigger ? " · runs from keyflow:// links" : "")
        ) {
            HStack(spacing: KFSpacing.s) {
                Button("Run Now") { Task { await model.runSequence(id: sequence.id) } }
                    .disabled(!issues.isEmpty || model.isPaused)
                Button("Edit…") { editing = sequence }
                Button {
                    pendingDeletion = sequence
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(sequence.name)")
            }
            .controlSize(.small)
        }
    }

    private var externalTriggers: some View {
        SettingsSection(
            "Links from Other Apps",
            footer: "When on, apps, scripts, and web pages can open keyflow://run/… to run a sequence you allowed, "
                + "or keyflow://pause and keyflow://resume. A link can't send text, links, or keys."
        ) {
            SettingsToggleRow(
                title: "Allow keyflow:// links",
                detail: "Off by default. Only sequences marked “Allow links” run.",
                isOn: Binding(
                    get: { model.automation.externalTriggersEnabled },
                    set: { model.setExternalTriggersEnabled($0) }
                )
            )
        }
        .disabled(!model.isConfigurationEditable)
    }
}

/// Edits one sequence: name, steps with waits, and how repeats behave.
struct SequenceEditorView: View {
    @State private var draft: ActionSequence
    let onSave: (ActionSequence) -> Void
    @Environment(\.dismiss) private var dismiss

    init(sequence: ActionSequence, onSave: @escaping (ActionSequence) -> Void) {
        _draft = State(initialValue: sequence)
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                    Text("Edit Sequence").font(.kfCardTitle)
                    SettingsSection {
                        SettingsRow("Name") {
                            TextField("Name", text: $draft.name)
                                .textFieldStyle(.roundedBorder)
                                .labelsHidden()
                                .frame(width: KFLayout.menuControlWidth)
                        }
                        SettingsPickerRow(title: "If triggered while running", selection: $draft.concurrency) {
                            ForEach(SequenceConcurrency.allCases) { Text($0.displayName).tag($0) }
                        }
                        SettingsToggleRow(
                            title: "Allow links",
                            detail: draft.allowsExternalTrigger
                                ? ExternalTriggerCommand.runURL(for: draft.id) : "keyflow:// links can't run it.",
                            isOn: $draft.allowsExternalTrigger
                        )
                    }
                    if draft.allowsExternalTrigger, containsTyping {
                        InlineBanner(
                            tone: .caution,
                            title: "This sequence types",
                            message: "Any app that can open links could run it. Allow links only if that's safe."
                        )
                    }
                    ForEach(Array(draft.steps.enumerated()), id: \.offset) { index, _ in
                        stepSection(index)
                    }
                    Button("Add Step") {
                        draft.steps.append(ActionStep(action: ActionDefinition(kind: .playPause, value: "")))
                    }
                    .disabled(draft.steps.count >= ActionSequence.maximumSteps)
                    if let issue = ActionSequenceValidator.validate(draft).first {
                        InlineBanner(tone: .caution, title: issue.message)
                    }
                }
                .padding(KFSpacing.xl)
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!ActionSequenceValidator.validate(draft).isEmpty)
            }
            .padding(KFSpacing.l)
        }
        .frame(minWidth: 560, idealWidth: 600, minHeight: 480, idealHeight: 640)
    }

    private var containsTyping: Bool {
        draft.steps.contains { $0.action.kind == .insertText || $0.action.kind == .sendKeystroke }
    }

    private func stepSection(_ index: Int) -> some View {
        SettingsSection("Step \(index + 1)") {
            SettingsSliderRow(
                title: "Wait before",
                value: Binding(
                    get: { Double(draft.steps[index].delayBeforeMilliseconds) / 1_000 },
                    set: { draft.steps[index].delayBeforeMilliseconds = Int(($0 * 10).rounded()) * 100 }
                ),
                range: 0...10,
                step: 0.1,
                valueLabel: { $0 == 0 ? "None" : String(format: "%.1f s", $0) }
            )
            ActionEditorRows(
                action: draft.steps[index].action,
                family: .sequenceStep,
                onChange: { action in
                    if let action { draft.steps[index].action = action }
                }
            )
        } accessory: {
            HStack(spacing: KFSpacing.xs) {
                Button {
                    draft.steps.swapAt(index, index - 1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .disabled(index == 0)
                .accessibilityLabel("Move step \(index + 1) up")
                Button {
                    draft.steps.swapAt(index, index + 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(index == draft.steps.count - 1)
                .accessibilityLabel("Move step \(index + 1) down")
                Button {
                    draft.steps.remove(at: index)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .accessibilityLabel("Remove step \(index + 1)")
            }
            .buttonStyle(.borderless)
        }
    }
}

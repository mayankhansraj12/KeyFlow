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
                VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                    identitySection
                    if editor.hasShape {
                        shapeSection
                        matchRequirementSection
                    }
                    coexistenceSection
                    retestNotice
                    conflictSection
                }
                .padding(KFSpacing.xl)
            }
            Divider()
            footer
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 600)
        .textSelection(.disabled)
        .onAppear { library.clearOperationMessages() }
        .onChange(of: editor.displayName) { _, _ in clearTransientError() }
        .onChange(of: editor.fingerCount) { _, _ in clearTransientError() }
        .onChange(of: editor.shapeMatchThresholdPercentage) { _, _ in clearTransientError() }
        .onChange(of: editor.coexistence) { _, _ in clearTransientError() }
        .onChange(of: editor.initialZone) { _, _ in clearTransientError() }
    }

    private var header: some View {
        HStack(spacing: KFSpacing.m) {
            IconTile(systemImage: editor.original.gestureSymbolName, size: .medium)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text("Edit Gesture").font(.kfCardTitle)
                Text("Changes to how the gesture is recognized need a new pass in Test Lab.")
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(KFSpacing.xl)
    }

    private var identitySection: some View {
        SettingsSection("Gesture") {
            SettingsRow(
                "Name",
                detail: editor.isDisplayNameValid
                    ? "\(editor.trimmedDisplayName.count) of \(CustomGestureValidator.maximumNameLength) characters"
                    : "Use 1 to \(CustomGestureValidator.maximumNameLength) characters."
            ) {
                TextField("Gesture name", text: $editor.displayName)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(width: KFLayout.menuControlWidth)
            }
            SettingsValueRow(title: "Movement", value: editor.original.conciseBehavior)
            SettingsRow("Fingers") {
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
                .frame(maxWidth: KFLayout.segmentedMaxWidth)
            }
        }
    }

    private var shapeSection: some View {
        SettingsSection(
            "Path Flexibility",
            footer: editor.unavailableShapeFlexibilities.isEmpty
                ? editor.shapeFlexibility.summary
                : "Keeping the taught size or angle needs new examples, because the saved shape no longer records them."
        ) {
            GestureShapeFlexibilityPicker(
                selection: Binding(
                    get: { editor.shapeFlexibility },
                    set: { editor.chooseShapeFlexibility($0) }
                ),
                unavailable: editor.unavailableShapeFlexibilities,
                onUnavailableSelection: editor.chooseShapeFlexibility
            )
        }
    }

    private var matchRequirementSection: some View {
        SettingsSection("Match Requirement") {
            GestureMatchThresholdControl(percentage: $editor.shapeMatchThresholdPercentage)
                .padding(.horizontal, KFLayout.rowPaddingH)
                .padding(.vertical, KFSpacing.m)
        }
    }

    private var coexistenceSection: some View {
        SettingsSection("macOS Gestures", footer: coexistenceFooter) {
            if editor.canChangeCoexistence {
                SettingsRow("When KeyFlow takes over") {
                    Picker("When KeyFlow takes over", selection: $editor.coexistence) {
                        Text("After a Match").tag(CustomGestureCoexistence.lateSuppression)
                        if editor.fingerCount >= 3, editor.shapeFlexibility != .freeTransform {
                            Text("From First Touch").tag(CustomGestureCoexistence.earlyReservation)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: KFLayout.segmentedMaxWidth)
                }
                if editor.coexistence == .earlyReservation {
                    SettingsPickerRow(title: "Start area", selection: $editor.initialZone) {
                        ForEach(GestureSurfaceZone.allCases, id: \.self) { zone in
                            Text(zone.displayLabel).tag(zone)
                        }
                    }
                }
            } else {
                SettingsRow(
                    "Kept as recorded",
                    detail: "This sequence has a learned start condition, so it keeps its existing setting."
                )
            }
        }
    }

    private var coexistenceFooter: String? {
        guard editor.canChangeCoexistence else { return nil }
        return editor.coexistence == .lateSuppression
            ? "Recommended. macOS gestures keep working until KeyFlow recognizes yours."
            : "macOS gestures with this finger count are blocked in the start area from the first touch."
    }

    @ViewBuilder
    private var retestNotice: some View {
        if editor.requiresRetest {
            InlineBanner(
                tone: .caution,
                title: "Needs a new Test Lab pass",
                message: "The gesture stays saved but won't run until it passes Test Lab again."
            )
        }
    }

    @ViewBuilder
    private var conflictSection: some View {
        if let error = editor.errorMessage {
            InlineBanner(tone: .critical, title: "Couldn't save the gesture", message: error)
        } else if let report = candidateConflictReport, !report.conflicts.isEmpty {
            SettingsSection(report.isBlocking ? "Conflicts" : "Notes") {
                GestureConflictList(conflicts: report.conflicts)
            }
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
                .help("Record new examples to replace the learned movement or restore discarded shape details.")
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Save") { save() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(library.isSaving || !editor.isDisplayNameValid || isSaveBlockedByConflict)
        }
        .padding(KFSpacing.l)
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
}

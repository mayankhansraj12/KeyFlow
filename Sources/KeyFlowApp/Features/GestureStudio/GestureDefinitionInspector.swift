import KeyFlowCore
import SwiftUI

/// The Library detail pane: status, name and action, recognition summary, and
/// conflicts for one saved gesture.
struct GestureDefinitionInspector: View {
    @ObservedObject var library: GestureLibraryModel
    let definitionID: UUID
    @State private var name: String
    @State private var action: ActionDefinition?
    @State private var presentsEditor = false
    let onTest: (UUID) -> Void
    let onReteach: (CustomGestureDefinition) -> Void

    init(
        definition: CustomGestureDefinition,
        library: GestureLibraryModel,
        onTest: @escaping (UUID) -> Void,
        onReteach: @escaping (CustomGestureDefinition) -> Void
    ) {
        self.library = library
        definitionID = definition.id
        self.onTest = onTest
        self.onReteach = onReteach
        _name = State(initialValue: definition.displayName)
        _action = State(initialValue: definition.savedAction)
    }

    private var definition: CustomGestureDefinition? {
        library.definitions.first { $0.id == definitionID }
    }

    var body: some View {
        if let definition {
            ScrollView {
                VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                    header(definition)
                    runtimeBanner(definition)
                    nameAndAction(definition)
                    recognition(definition)
                    conflicts(definition)
                    operationStatus
                }
                .frame(maxWidth: KFLayout.pageMaxWidth, alignment: .leading)
                .padding(.horizontal, KFLayout.pagePaddingH)
                .padding(.top, KFLayout.pagePaddingTop)
                .padding(.bottom, KFLayout.pagePaddingBottom)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .sheet(isPresented: $presentsEditor) {
                GestureDefinitionEditorView(definition: definition, library: library, onReteach: onReteach)
            }
        }
    }

    private func header(_ definition: CustomGestureDefinition) -> some View {
        let status = library.runtimeStatus(for: definition)
        return HStack(alignment: .center, spacing: KFSpacing.m) {
            IconTile(
                systemImage: definition.gestureSymbolName,
                size: .large,
                tone: definition.isEnabled ? .info : .neutral
            )
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(definition.displayName).font(.kfHero).lineLimit(2)
                Text(definition.librarySummary).foregroundStyle(.secondary)
            }
            Spacer(minLength: KFSpacing.m)
            StatusBadge(status.badgeText(for: definition), tone: status.tone)
            Toggle(
                "Gesture enabled",
                isOn: Binding(
                    get: { definition.isEnabled },
                    set: { enabled in Task { await library.setEnabled(enabled, id: definition.id) } }
                )
            )
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(library.isSaving)
            .help(definition.isEnabled ? "Turn this gesture off" : "Turn this gesture on")
        }
    }

    @ViewBuilder
    private func runtimeBanner(_ definition: CustomGestureDefinition) -> some View {
        let status = library.runtimeStatus(for: definition)
        if let explanation = status.explanation {
            InlineBanner(tone: .caution, title: status.label ?? "Not Running", message: explanation) {
                if status == .needsRetest {
                    Button("Open Test Lab") { onTest(definition.id) }
                        .disabled(!definition.canOpenInTestLab)
                }
            }
        }
    }

    private func nameAndAction(_ definition: CustomGestureDefinition) -> some View {
        SettingsSection("Name and Action") {
            SettingsRow("Name") {
                TextField("Gesture name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .frame(width: KFLayout.menuControlWidth)
            }
            ActionEditorRows(
                action: action,
                family: definition.activation.actionFamily,
                allowsUnassigned: true,
                recording: library.appModel.keyRecordingControl,
                onChange: { action = $0 }
            )
            SettingsRow("Changes", detail: hasEdits(definition) ? "Not saved yet." : "Saved.") {
                HStack(spacing: KFSpacing.s) {
                    Button("Revert") { revert(to: definition) }
                        .disabled(!hasEdits(definition) || library.isSaving)
                    Button("Save") {
                        Task { await library.saveMetadata(id: definition.id, name: name, action: action) }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasEdits(definition) || library.isSaving || trimmedName.isEmpty)
                }
            }
        }
    }

    private func recognition(_ definition: CustomGestureDefinition) -> some View {
        SettingsSection("Recognition") {
            SettingsValueRow(title: "Fingers", value: definition.fingerCountLabel)
            SettingsValueRow(title: "Movement", value: definition.conciseBehavior)
            SettingsValueRow(title: "Runs", value: definition.activation.creatorLabel)
            SettingsValueRow(title: "macOS gestures", value: definition.coexistence.displayLabel)
            if let zone = definition.stages.first?.initialZone {
                SettingsValueRow(title: "Starts in", value: zone.displayLabel)
            }
            if let template = definition.stages.compactMap(\.primitive.shapeTemplate).first {
                SettingsValueRow(title: "Size", value: template.isScaleInvariant ? "Any size" : "As taught")
                SettingsValueRow(
                    title: "Angle",
                    value: template.isRotationInvariant ? "Any angle" : "As taught"
                )
                SettingsValueRow(
                    title: "Minimum match",
                    value: "\(Int((template.requiredSimilarity * 100).rounded()))%"
                )
            }
            SettingsValueRow(title: "Qualification", value: definition.qualificationLabel)
        } accessory: {
            HStack(spacing: KFSpacing.s) {
                Button(definition.needsRequalification ? "Retest…" : "Test…") { onTest(definition.id) }
                    .disabled(!definition.canOpenInTestLab)
                Button("Edit…") { presentsEditor = true }
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func conflicts(_ definition: CustomGestureDefinition) -> some View {
        let report = library.conflictReport(for: definition)
        if report == nil, definition.qualification.state != .unsupported {
            InlineBanner(
                tone: .caution,
                title: "Recognizer unavailable",
                message:
                    "KeyFlow cannot build a recognizer for this gesture, so it cannot run or be checked for conflicts."
            )
        } else if let report, !report.conflicts.isEmpty {
            SettingsSection(
                report.isBlocking ? "Conflicts" : "Notes",
                footer: report.isBlocking
                    ? "The gesture stays saved. Resolve these before turning it on."
                    : "These notes don't block saving or turning the gesture on. Use Test Lab if two gestures feel similar."
            ) {
                GestureConflictList(conflicts: report.conflicts)
            }
        }
    }

    @ViewBuilder
    private var operationStatus: some View {
        if let error = library.errorMessage {
            InlineBanner(tone: .critical, title: "Couldn't save the gesture", message: error)
        } else if let status = library.statusMessage {
            StatusLabel(status, tone: library.isSaving ? .neutral : .positive)
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func hasEdits(_ definition: CustomGestureDefinition) -> Bool {
        trimmedName != definition.displayName || action != definition.savedAction
    }

    private func revert(to definition: CustomGestureDefinition) {
        name = definition.displayName
        action = definition.savedAction
    }
}

extension CustomGestureDefinition {
    /// The supported action saved on the gesture, if any.
    var savedAction: ActionDefinition? {
        guard case let .supported(action)? = action else { return nil }
        return action
    }

    /// "4 fingers, Swipe Right" for list rows and the inspector header.
    var librarySummary: String { "\(fingerCountLabel), \(conciseBehavior)" }
}

extension GestureRuntimeStatus {
    var tone: KFStatusTone {
        switch self {
        case .off: .neutral
        case .running: .positive
        case .needsRetest, .notRunning: .caution
        }
    }

    func badgeText(for definition: CustomGestureDefinition) -> String {
        label ?? (definition.qualification.state == .draft ? "Draft" : "Off")
    }
}

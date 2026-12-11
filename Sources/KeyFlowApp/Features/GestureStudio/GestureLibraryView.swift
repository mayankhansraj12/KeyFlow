import AppKit
import KeyFlowCore
import SwiftUI
import UniformTypeIdentifiers

struct GestureLibraryView: View {
    @ObservedObject var library: GestureLibraryModel
    let onCreate: () -> Void
    let onTest: (UUID) -> Void
    let onReteach: (CustomGestureDefinition) -> Void

    // A SwiftUI split, not HSplitView: HSplitView hosts each pane in its own
    // AppKit hosting view, whose text field and pop-up button enqueue state
    // updates outside any SwiftUI update when rendered offscreen.
    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(minWidth: 250, idealWidth: 280, maxWidth: 330)
            Divider()
            detail
                .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { library.reload() }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("My Gestures").font(.headline)
                    Text("\(library.definitions.count) of \(CompiledGestureSnapshot.maximumGestureCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onCreate) { Image(systemName: "plus") }
                    .buttonStyle(.bordered)
                    .help("Create gesture")
            }
            .padding(14)
            Divider()
            if library.definitions.isEmpty {
                ContentUnavailableView {
                    Label("No Custom Gestures", systemImage: "hand.draw")
                } description: {
                    Text("Record and qualify a gesture before it appears here.")
                } actions: {
                    Button("Create Gesture", action: onCreate)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(library.definitions, selection: $library.selectedDefinitionID) { definition in
                    GestureLibraryRow(
                        definition: definition,
                        status: library.runtimeStatus(for: definition)
                    )
                    .tag(definition.id)
                }
                .listStyle(.sidebar)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var detail: some View {
        if let definition = library.selectedDefinition {
            GestureDefinitionInspector(
                definition: definition,
                library: library,
                onTest: onTest,
                onReteach: onReteach
            )
            .id(definition.id.uuidString + "-\(definition.revision)")
        } else {
            ContentUnavailableView {
                Label("Select a Gesture", systemImage: "sidebar.left")
            } description: {
                Text("Choose a gesture to review its action, conflicts, and status.")
            }
        }
    }
}

private struct GestureLibraryRow: View {
    let definition: CustomGestureDefinition
    let status: GestureRuntimeStatus

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: definition.gestureSymbolName)
                .font(.title3)
                .foregroundStyle(definition.isEnabled ? Color.accentColor : Color.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(definition.displayName)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("\(definition.fingerCountLabel) • \(definition.conciseBehavior)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(status.label ?? definition.qualificationLabel)
                .font(.caption2.weight(.medium))
                .foregroundStyle(status.color)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
}

private struct GestureDefinitionInspector: View {
    @ObservedObject var library: GestureLibraryModel
    let definitionID: UUID
    @State private var name: String
    @State private var actionKind: ActionKind?
    @State private var actionValue: String
    @State private var confirmsDeletion = false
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
        if case let .supported(action)? = definition.action {
            _actionKind = State(initialValue: action.kind)
            _actionValue = State(initialValue: action.value)
        } else {
            _actionKind = State(initialValue: nil)
            _actionValue = State(initialValue: "")
        }
    }

    private var definition: CustomGestureDefinition? {
        library.definitions.first { $0.id == definitionID }
    }

    var body: some View {
        if let definition {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(definition)
                    overview(definition)
                    actionEditor(definition)
                    conflictSection(definition)
                    operationStatus
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .confirmationDialog(
                "Delete \(definition.displayName)?",
                isPresented: $confirmsDeletion,
                titleVisibility: .visible
            ) {
                Button("Delete Gesture", role: .destructive) {
                    Task { await library.delete(id: definition.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "The current configuration will remove this gesture. Rolling backups remain the recovery boundary.")
            }
            .sheet(isPresented: $presentsEditor) {
                GestureDefinitionEditorView(
                    definition: definition,
                    library: library,
                    onReteach: onReteach
                )
            }
        }
    }

    private func header(_ definition: CustomGestureDefinition) -> some View {
        HStack(spacing: 14) {
            Image(systemName: definition.gestureSymbolName)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 48, height: 48)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(definition.displayName).font(.title2.weight(.semibold))
                Text("\(definition.qualificationLabel) • \(definition.fingerCountLabel)")
                    .foregroundStyle(.secondary)
                if let explanation = library.runtimeStatus(for: definition).explanation {
                    Label(explanation, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.orange)
                }
            }
            Spacer()
            Button(definition.isEnabled ? "Disable" : "Enable") {
                Task { await library.setEnabled(!definition.isEnabled, id: definition.id) }
            }
            .buttonStyle(.bordered)
            .disabled(library.isSaving)
        }
    }

    private func overview(_ definition: CustomGestureDefinition) -> some View {
        section("Definition", icon: "list.bullet.rectangle") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Behavior", value: definition.conciseBehavior)
                LabeledContent("Activation", value: definition.activation.rawValue)
                LabeledContent("Coexistence", value: definition.coexistence.displayLabel)
                if let zone = definition.stages.first?.initialZone {
                    LabeledContent("Required start zone", value: zone.displayLabel)
                }
                ForEach(Array(definition.stages.enumerated()), id: \.offset) { index, stage in
                    HStack {
                        Text("Stage \(index + 1)")
                        Spacer()
                        Text(stage.primitive.conciseLabel)
                            .foregroundStyle(.secondary)
                    }
                }
                if let template = definition.stages.compactMap(\.primitive.shapeTemplate).first {
                    Divider()
                    LabeledContent(
                        "Position",
                        value: definition.stages.first?.initialZone == nil
                            ? "Anywhere on the trackpad"
                            : "Path independent · constrained start zone"
                    )
                    LabeledContent("Size", value: template.isScaleInvariant ? "Any size" : "Taught size")
                    LabeledContent(
                        "Orientation",
                        value: template.isRotationInvariant ? "Any angle (360°)" : "Taught angle"
                    )
                    LabeledContent(
                        "Minimum match score",
                        value: "\(Int((template.requiredSimilarity * 100).rounded()))%"
                    )
                }
            }
        }
    }

    private func actionEditor(_ definition: CustomGestureDefinition) -> some View {
        section("Name & Action", icon: "bolt.badge.checkmark") {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Gesture name", text: $name)
                    .textFieldStyle(.roundedBorder)
                Picker("Action", selection: $actionKind) {
                    Text("Unassigned").tag(nil as ActionKind?)
                    ForEach(CustomGestureActionCatalog.compatibleActions(for: definition.activation)) { kind in
                        Text(kind.displayName).tag(kind as ActionKind?)
                    }
                }
                .onChange(of: actionKind) { _, kind in
                    if kind != .launchApplication { actionValue = "" }
                }
                if actionKind == .launchApplication {
                    HStack {
                        Text(ApplicationSelection.resolve(storedValue: actionValue)?.name ?? "No application selected")
                            .foregroundStyle(actionValue.isEmpty ? .secondary : .primary)
                        Spacer()
                        Button("Choose Application…", action: chooseApplication)
                    }
                }
                HStack {
                    Button("Edit Gesture…") { presentsEditor = true }
                        .buttonStyle(.borderedProminent)
                    Button(definition.needsRequalification ? "Retest in Test Lab" : "Open in Test Lab") {
                        onTest(definition.id)
                    }
                    .disabled(!definition.canOpenInTestLab)
                    Button("Save Changes") {
                        Task {
                            await library.saveMetadata(
                                id: definition.id,
                                name: name,
                                action: selectedAction
                            )
                        }
                    }
                    .disabled(library.isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    Button("Duplicate") { Task { await library.duplicate(id: definition.id) } }
                        .disabled(library.isSaving)
                    Button("Delete", role: .destructive) { confirmsDeletion = true }
                        .disabled(library.isSaving)
                }
            }
        }
    }

    @ViewBuilder
    private func conflictSection(_ definition: CustomGestureDefinition) -> some View {
        let report = library.conflictReport(for: definition)
        if report == nil, definition.qualification.state != .unsupported {
            Label(
                "KeyFlow cannot compile this gesture's recognizer, so it cannot run or be checked for conflicts.",
                systemImage: "exclamationmark.octagon.fill"
            )
            .font(.callout)
            .foregroundStyle(Color.orange)
        } else if let report, !report.conflicts.isEmpty {
            section(
                report.outcome >= .needsChange ? "Blocking Conflicts" : "Compatibility Notes",
                icon: report.outcome >= .needsChange ? "exclamationmark.triangle" : "info.circle"
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(report.conflicts.enumerated()), id: \.offset) { _, conflict in
                        HStack(alignment: .top, spacing: 10) {
                            Image(
                                systemName: conflict.severity >= .needsChange
                                    ? "exclamationmark.octagon.fill" : "info.circle.fill"
                            )
                            .foregroundStyle(
                                conflict.severity >= .needsChange ? Color.orange : Color.secondary
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(conflict.title).font(.callout.weight(.semibold))
                                Text(conflict.explanation).foregroundStyle(.secondary)
                                Text(conflict.suggestion).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text(
                        report.outcome >= .needsChange
                            ? "The gesture remains saved. Resolve these items before enabling it."
                            : "These notes do not block saving or enabling. Use Test Lab if the gestures feel similar."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var operationStatus: some View {
        if let error = library.errorMessage {
            Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(Color.red)
        } else if let status = library.statusMessage {
            Label(status, systemImage: "checkmark.circle.fill").foregroundStyle(Color.green)
        }
    }

    private var selectedAction: ActionDefinition? {
        actionKind.map {
            ActionDefinition(kind: $0, value: $0 == .launchApplication ? actionValue : "")
        }
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Choose Application"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
            let selection = ApplicationSelection.selection(for: url)
        else { return }
        actionValue = selection.bundleIdentifier ?? selection.url.path
    }

    private func section<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
    }
}

private extension GestureRuntimeStatus {
    var color: Color {
        switch self {
        case .off: Color.secondary
        case .running: Color.green
        case .needsRetest, .notRunning: Color.orange
        }
    }
}

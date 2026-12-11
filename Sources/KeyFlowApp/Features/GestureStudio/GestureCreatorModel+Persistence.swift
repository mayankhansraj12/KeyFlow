import AppKit
import KeyFlowCore
import UniformTypeIdentifiers

extension GestureCreatorModel {
    var compatibleActionKinds: [ActionKind] {
        guard let qualifiedDefinition else { return [] }
        return CustomGestureActionCatalog.compatibleActions(
            for: qualifiedDefinition.activation
        )
    }

    var assignedAction: ActionDefinition? {
        guard let selectedActionKind else { return nil }
        return ActionDefinition(
            kind: selectedActionKind,
            value: ActionCatalog.descriptor(for: selectedActionKind).argument == .none ? "" : selectedActionValue,
            keyStroke: selectedActionKind == .sendKeystroke ? selectedKeyStroke : nil
        )
    }

    var canSaveEnabled: Bool {
        guard stage == .qualified, !isSaving, let action = assignedAction,
            let definition = qualifiedDefinition
        else { return false }
        return CustomGestureActionCatalog.validate(
            action,
            activation: definition.activation
        ) == nil
    }

    /// Nil without an assigned action. A draft that cannot be compiled also
    /// reports nil, and saving it enabled is then refused.
    var enableConflictReport: GestureConflictReport? {
        guard var definition = qualifiedDefinition, let action = assignedAction else { return nil }
        definition.action = .supported(action)
        definition.isEnabled = true
        let report = appModel.gestureConflictReport(for: definition)
        guard let editingOriginalDefinition else { return report }
        return report?.introduced(
            comparedTo: appModel.gestureConflictReport(for: editingOriginalDefinition)
        )
    }

    func selectActionKind(_ kind: ActionKind?) {
        setAssignedAction(kind.map(ActionPresentation.initialAction(for:)))
    }

    /// Replaces the whole assigned action, argument and keys included.
    func setAssignedAction(_ action: ActionDefinition?) {
        selectedActionKind = action?.kind
        selectedActionValue = action?.value ?? ""
        selectedKeyStroke = action?.keyStroke
        saveError = nil
    }

    func chooseApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Choose Application"
        panel.message = "Select the application this gesture should open."
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
            let selection = ApplicationSelection.selection(for: url)
        else { return }
        selectedActionValue = selection.bundleIdentifier ?? selection.url.path
        saveError = nil
    }

    func saveQualifiedDefinition(enabled: Bool) async {
        guard stage == .qualified, !isSaving, var definition = qualifiedDefinition else { return }
        let isReplacingExistingGesture = editingDefinitionID == definition.id
        let action = assignedAction
        if enabled, action == nil {
            saveError = "Choose an action before enabling this gesture."
            return
        }
        if let staleMessage = staleEditMessage() {
            saveError = staleMessage
            return
        }
        definition.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        definition.action = action.map(CustomGestureAction.supported)
        definition.isEnabled = enabled
        definition.revision += 1
        let issues = CustomGestureValidator.validate(definition)
        guard issues.isEmpty else {
            saveError =
                "Review the gesture and action before saving (\(issues.count) issue\(issues.count == 1 ? "" : "s"))."
            return
        }
        let saveConflictReport: GestureConflictReport? = {
            let report = appModel.gestureConflictReport(for: definition)
            guard let editingOriginalDefinition else { return report }
            return report?.introduced(
                comparedTo: appModel.gestureConflictReport(for: editingOriginalDefinition)
            )
        }()
        if enabled {
            guard let report = saveConflictReport else {
                saveError = "KeyFlow could not compile this gesture safely, so it cannot be enabled."
                return
            }
            if report.outcome >= .needsChange {
                saveError = report.conflicts.first?.explanation ?? "Resolve the gesture conflict before enabling."
                return
            }
        }

        isSaving = true
        saveError = nil
        let expectedRevision = appModel.revision
        var definitions = appModel.gestureSettings.customGestures
        if let index = definitions.firstIndex(where: { $0.id == definition.id }) {
            definitions[index] = definition
        } else {
            definitions.append(definition)
        }
        do {
            try await appModel.persistCustomGestures(
                definitions,
                expectedRevision: expectedRevision
            )
            qualifiedDefinition = definition
            if isReplacingExistingGesture {
                editingOriginalDefinition = definition
            }
            savedDefinitionID = definition.id
            clearRecordingEvidenceAfterSave()
            stage = .saved
            statusMessage =
                if isReplacingExistingGesture {
                    enabled ? "Gesture updated and enabled." : "Gesture updated and disabled."
                } else {
                    enabled ? "Gesture saved and enabled." : "Gesture saved to the Library."
                }
        } catch {
            saveError = error.localizedDescription
        }
        isSaving = false
    }

    /// Re-teaching replaces the stored gesture by compare-and-swap on the
    /// revision it was started from. A rename, action change or deletion made
    /// meanwhile in My Gestures refuses the save instead of being overwritten.
    private func staleEditMessage() -> String? {
        guard let editingOriginalDefinition else { return nil }
        guard
            let stored = appModel.gestureSettings.customGestures.first(where: {
                $0.id == editingOriginalDefinition.id
            })
        else {
            return "This gesture was deleted while you were re-teaching it. Choose Start Over to create it again."
        }
        guard stored.revision == editingOriginalDefinition.revision else {
            return
                "This gesture changed in My Gestures while you were re-teaching it. Choose Start Over to re-teach the latest version."
        }
        return nil
    }
}

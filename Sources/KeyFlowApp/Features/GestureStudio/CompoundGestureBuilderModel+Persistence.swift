import AppKit
import KeyFlowCore
import UniformTypeIdentifiers

extension CompoundGestureBuilderModel {
    var compatibleActionKinds: [ActionKind] {
        CustomGestureActionCatalog.compatibleActions(for: .staged)
    }

    var assignedAction: ActionDefinition? {
        guard let selectedActionKind else { return nil }
        return ActionDefinition(
            kind: selectedActionKind,
            value: ActionCatalog.descriptor(for: selectedActionKind).argument == .none ? "" : selectedActionValue,
            keyStroke: selectedActionKind == .sendKeystroke ? selectedKeyStroke : nil
        )
    }

    var enableConflictReport: GestureConflictReport? {
        guard var definition = qualifiedDefinition, let action = assignedAction else { return nil }
        definition.action = .supported(action)
        definition.isEnabled = true
        return appModel.gestureConflictReport(for: definition)
    }

    /// A sequence whose recognizer cannot be analyzed is never enabled.
    var canSaveEnabled: Bool {
        guard stage == .qualified, !isSaving, let action = assignedAction,
            let report = enableConflictReport
        else { return false }
        return CustomGestureActionCatalog.validate(action, activation: .staged) == nil
            && report.outcome < .needsChange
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
        panel.message = "Select the application this gesture sequence should open."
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
        let action = assignedAction
        if enabled, action == nil {
            saveError = "Choose an action before enabling this sequence."
            return
        }
        definition.action = action.map(CustomGestureAction.supported)
        definition.isEnabled = enabled
        definition.revision += 1
        let issues = CustomGestureValidator.validate(definition)
        guard issues.isEmpty else {
            saveError = "Review the sequence and action before saving."
            return
        }
        if enabled {
            guard let report = appModel.gestureConflictReport(for: definition) else {
                saveError = "KeyFlow could not compile this sequence safely, so it cannot be enabled."
                return
            }
            if report.outcome >= .needsChange {
                saveError =
                    report.conflicts.first?.explanation
                    ?? "Resolve the gesture conflict before enabling."
                return
            }
        }

        isSaving = true
        saveError = nil
        do {
            var definitions = appModel.gestureSettings.customGestures
            definitions.append(definition)
            try await appModel.persistCustomGestures(
                definitions,
                expectedRevision: appModel.revision
            )
            finishSave(definition)
        } catch {
            saveError = error.localizedDescription
        }
        isSaving = false
    }
}

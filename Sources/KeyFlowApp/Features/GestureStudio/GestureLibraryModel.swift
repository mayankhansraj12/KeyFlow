import Foundation
import KeyFlowCore

@MainActor
final class GestureLibraryModel: ObservableObject {
    @Published private(set) var definitions: [CustomGestureDefinition] {
        didSet { refreshRuntimeRejections() }
    }
    @Published private(set) var runtimeRejections: [UUID: CustomGestureCompilationRejection] = [:]
    @Published var selectedDefinitionID: UUID?
    @Published private(set) var isSaving = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?

    let appModel: AppModel

    init(appModel: AppModel) {
        self.appModel = appModel
        definitions = appModel.gestureSettings.customGestures
        selectedDefinitionID = definitions.first?.id
        refreshRuntimeRejections()
    }

    func runtimeStatus(for definition: CustomGestureDefinition) -> GestureRuntimeStatus {
        GestureRuntimeStatus(definition: definition, rejection: runtimeRejections[definition.id])
    }

    var selectedDefinition: CustomGestureDefinition? {
        guard let selectedDefinitionID else { return nil }
        return definitions.first { $0.id == selectedDefinitionID }
    }

    func clearOperationMessages() {
        errorMessage = nil
        statusMessage = nil
    }

    func reload() {
        definitions = appModel.gestureSettings.customGestures
        if let selectedDefinitionID,
            definitions.contains(where: { $0.id == selectedDefinitionID })
        {
            return
        }
        selectedDefinitionID = definitions.first?.id
    }

    func saveMetadata(
        id: UUID,
        name: String,
        action: ActionDefinition?
    ) async {
        guard let index = definitions.firstIndex(where: { $0.id == id }) else { return }
        var updated = definitions
        updated[index].displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated[index].action = action.map(CustomGestureAction.supported)
        updated[index].revision += 1
        _ = await persist(updated, selection: id, success: "Gesture updated.")
    }

    func saveDefinition(_ definition: CustomGestureDefinition) async -> Bool {
        guard let index = definitions.firstIndex(where: { $0.id == definition.id }) else {
            errorMessage = "The gesture is no longer in the Library. Reload and try again."
            return false
        }
        let original = definitions[index]
        var candidate = definition
        candidate.id = original.id
        candidate.definitionVersion = original.definitionVersion
        candidate.userOrder = original.userOrder
        candidate.revision = original.revision + 1
        // A recognition edit is never carried by the old qualification: it
        // stays saved but does not run until Test Lab qualifies it again.
        if !candidate.hasSameRecognition(as: original) {
            candidate.qualification = .needsRetest
        }
        let issues = CustomGestureValidator.validate(candidate)
        guard issues.isEmpty else {
            errorMessage =
                "The edited gesture is not safe to save (\(issues.count) validation issue\(issues.count == 1 ? "" : "s"))."
            return false
        }
        if candidate.isEnabled {
            guard let report = introducedConflictReport(for: candidate, comparedTo: original) else {
                errorMessage = "KeyFlow could not compile the edited gesture safely."
                return false
            }
            if report.outcome >= .needsChange {
                errorMessage = report.conflicts.first?.explanation ?? "Resolve the new gesture conflict before saving."
                return false
            }
        }
        var updated = definitions
        updated[index] = candidate
        let success =
            candidate.needsRequalification && !original.needsRequalification
            ? "Gesture saved. It needs a Test Lab retest before it runs again."
            : "Gesture settings updated."
        return await persist(updated, selection: candidate.id, success: success)
    }

    func setEnabled(_ enabled: Bool, id: UUID) async {
        guard let index = definitions.firstIndex(where: { $0.id == id }) else { return }
        var updated = definitions
        updated[index].isEnabled = enabled
        updated[index].revision += 1
        if enabled, let refusal = enableRefusal(for: updated, at: index) {
            errorMessage = refusal
            return
        }
        _ = await persist(
            updated,
            selection: id,
            success: enabled ? "Gesture enabled." : "Gesture disabled."
        )
    }

    func duplicate(id: UUID) async {
        guard var copy = definitions.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        copy.displayName += " Copy"
        copy.isEnabled = false
        copy.revision = 0
        copy.userOrder = min((definitions.map(\.userOrder).max() ?? 0) + 1, 10_000)
        var updated = definitions
        updated.append(copy)
        _ = await persist(updated, selection: copy.id, success: "Gesture duplicated as disabled.")
    }

    func delete(id: UUID) async {
        guard !isSaving, definitions.contains(where: { $0.id == id }) else { return }
        isSaving = true
        errorMessage = nil
        statusMessage = "Deleting gesture…"
        let expectedRevision = appModel.revision
        do {
            try await appModel.deleteCustomGesture(
                id: id,
                expectedRevision: expectedRevision
            )
            definitions.removeAll { $0.id == id }
            if selectedDefinitionID == id {
                selectedDefinitionID = definitions.first?.id
            }
            statusMessage = "Gesture deleted."
        } catch {
            reload()
            errorMessage = error.localizedDescription
            statusMessage = nil
        }
        isSaving = false
    }

    /// Nil when the gesture's recognizer cannot be compiled at all.
    func conflictReport(for definition: CustomGestureDefinition) -> GestureConflictReport? {
        appModel.gestureConflictReport(for: definition)
    }

    func introducedConflictReport(
        for definition: CustomGestureDefinition,
        comparedTo original: CustomGestureDefinition
    ) -> GestureConflictReport? {
        appModel.gestureConflictReport(for: definition)?.introduced(
            comparedTo: appModel.gestureConflictReport(for: original)
        )
    }

    @discardableResult
    private func persist(
        _ updated: [CustomGestureDefinition],
        selection: UUID?,
        success: String
    ) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        statusMessage = nil
        let expectedRevision = appModel.revision
        do {
            try await appModel.persistCustomGestures(
                updated,
                expectedRevision: expectedRevision
            )
            definitions = updated
            selectedDefinitionID = selection
            statusMessage = success
            isSaving = false
            return true
        } catch {
            reload()
            errorMessage = error.localizedDescription
        }
        isSaving = false
        return false
    }

    /// Why `definitions[index]` must not be enabled, or nil when it can run.
    /// The candidate collection is compiled exactly as the runtime would, so
    /// a gesture is never shown as enabled while the compiler rejects it.
    private func enableRefusal(
        for definitions: [CustomGestureDefinition],
        at index: Int
    ) -> String? {
        let candidate = definitions[index]
        guard candidate.isQualifiedForCurrentRecognizer else {
            return candidate.qualification.state == .qualified
                ? "KeyFlow's recognizer changed since this gesture was qualified. Run Test Lab again before enabling it."
                : "Run Test Lab again before enabling this gesture."
        }
        guard candidate.action != nil else { return "Assign an action before enabling this gesture." }
        let compilation = CustomGestureCompiler.compile(definitions, generation: 0)
        if compilation.rejections[candidate.id] != nil {
            return GestureRuntimeStatus(definition: candidate, rejection: compilation.rejections[candidate.id])
                .explanation ?? "KeyFlow cannot run this gesture."
        }
        guard let report = appModel.gestureConflictReport(for: candidate) else {
            return "KeyFlow could not compile this gesture safely, so it cannot be enabled."
        }
        guard report.outcome < .needsChange else {
            return report.conflicts.first?.explanation ?? "Resolve the gesture conflict before enabling."
        }
        return nil
    }

    private func refreshRuntimeRejections() {
        runtimeRejections = CustomGestureCompiler.compile(definitions, generation: 0).rejections
    }
}

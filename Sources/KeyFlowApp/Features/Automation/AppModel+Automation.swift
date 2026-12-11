import Combine
import Foundation
import KeyFlowCore

@MainActor
extension AppModel {
    var automation: AutomationSettings { applicationPreferences.automation }

    /// Lets Run Sequence actions find sequences, and stops running sequences
    /// whenever KeyFlow pauses.
    func installAutomation() {
        guard let executor = actionExecutor as? ActionExecutor else { return }
        executor.sequenceLookup = { [weak self] id in self?.automation.sequence(id: id) }
        executor.pauseObservation = $isPaused.removeDuplicates().sink { [weak executor] paused in
            if paused { executor?.cancelRunningSequences() }
        }
    }

    @discardableResult
    func addSequence(named name: String = "New Sequence") -> ActionSequence? {
        guard automation.sequences.count < AutomationSettings.maximumSequences else { return nil }
        let sequence = ActionSequence(
            name: name, steps: [ActionStep(action: ActionDefinition(kind: .playPause, value: ""))])
        applicationPreferences.automation.sequences.append(sequence)
        commitChanges()
        return sequence
    }

    func updateSequence(_ sequence: ActionSequence) {
        guard let index = automation.sequences.firstIndex(where: { $0.id == sequence.id }),
            automation.sequences[index] != sequence
        else { return }
        applicationPreferences.automation.sequences[index] = sequence
        commitChanges()
    }

    /// Shortcuts that run a deleted sequence show it as missing and do nothing.
    func deleteSequence(id: UUID) {
        applicationPreferences.automation.sequences.removeAll { $0.id == id }
        commitChanges()
    }

    func setExternalTriggersEnabled(_ enabled: Bool) {
        guard automation.externalTriggersEnabled != enabled else { return }
        applicationPreferences.automation.externalTriggersEnabled = enabled
        commitChanges()
    }

    /// Runs a sequence now and records the result in Activity.
    func runSequence(id: UUID, triggeredExternally: Bool = false) async {
        guard let sequence = automation.sequence(id: id) else { return }
        let action = ActionDefinition(kind: .runSequence, value: id.uuidString)
        let outcome: ActivityRecord.Outcome
        do {
            try await actionExecutor.execute(action)
            outcome = .succeeded
        } catch {
            outcome = .failed(error.localizedDescription)
        }
        appendActivity(
            ActivityRecord(
                timestamp: .now,
                mappingName: sequence.name,
                trigger: triggeredExternally ? "Triggered externally" : "Run Now",
                action: ActionKind.runSequence.displayName,
                outcome: outcome
            )
        )
    }
}

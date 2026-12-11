import Foundation
import KeyFlowCore

enum GestureLibraryPersistenceError: LocalizedError, Equatable {
    case configurationChanged
    case collectionLimitExceeded(maximum: Int)
    case duplicateIdentifier
    case invalidDefinition(id: UUID, issues: [CustomGestureValidationIssue])

    var errorDescription: String? {
        switch self {
        case .configurationChanged:
            "Gesture settings changed while this edit was being saved. Review the latest Library and try again."
        case let .collectionLimitExceeded(maximum):
            "Gesture Library supports at most \(maximum) custom gestures."
        case .duplicateIdentifier:
            "Two gesture definitions have the same identifier. Reload the Library and try again."
        case let .invalidDefinition(_, issues):
            "The gesture definition is not safe to save (\(issues.count) validation issue\(issues.count == 1 ? "" : "s"))."
        }
    }
}

extension AppModel {
    func beginGestureInspection(
        sessionID: UUID,
        maximumFramesPerSecond: Int
    ) throws -> any GestureInspectionSessionControlling {
        try runtime.beginGestureInspection(
            sessionID: sessionID,
            maximumFramesPerSecond: maximumFramesPerSecond
        )
    }

    /// Delivers the snapshots of one inspection session to `handler`. Each
    /// Studio screen owns its own session, so removing one screen's handler
    /// never detaches another screen's. The entry lasts at most as long as
    /// `owner`.
    func setGestureLiveTouchSnapshotHandler(
        sessionID: UUID,
        owner: AnyObject,
        _ handler: @escaping (GestureLiveTouchSnapshot) -> Void
    ) {
        GestureLiveTouchSnapshotRouter.register(sessionID: sessionID, owner: owner, handler: handler)
        runtime.onLiveTouchSnapshot = { snapshot in
            GestureLiveTouchSnapshotRouter.route(snapshot)
        }
    }

    func removeGestureLiveTouchSnapshotHandler(sessionID: UUID) {
        GestureLiveTouchSnapshotRouter.unregister(sessionID: sessionID)
    }

    func persistCustomGestures(
        _ definitions: [CustomGestureDefinition],
        expectedRevision: Int
    ) async throws {
        guard revision == expectedRevision else {
            throw GestureLibraryPersistenceError.configurationChanged
        }
        guard definitions.count <= CompiledGestureSnapshot.maximumGestureCount else {
            throw GestureLibraryPersistenceError.collectionLimitExceeded(
                maximum: CompiledGestureSnapshot.maximumGestureCount
            )
        }
        guard Set(definitions.map(\.id)).count == definitions.count else {
            throw GestureLibraryPersistenceError.duplicateIdentifier
        }
        // Only new or edited definitions are validated. Stored entries that are
        // unchanged — including unsupported ones kept for recovery — pass
        // through untouched; the compiler still decides what may run.
        let storedDefinitions = Dictionary(
            gestureSettings.customGestures.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for definition in definitions where storedDefinitions[definition.id] != definition {
            let issues = CustomGestureValidator.validate(definition)
            guard issues.isEmpty else {
                throw GestureLibraryPersistenceError.invalidDefinition(
                    id: definition.id,
                    issues: issues
                )
            }
        }

        let baselineRevision = revision
        var updatedSettings = gestureSettings
        updatedSettings.customGestures = definitions
        var configuration = currentConfiguration()
        configuration.revision = baselineRevision + 1
        configuration.gestureSettings = updatedSettings
        try await repository.save(configuration)

        guard revision == baselineRevision else {
            var reconciliation = currentConfiguration()
            reconciliation.revision = max(revision, configuration.revision) + 1
            try await repository.save(reconciliation)
            installPersistedGestureSettings(
                gestureSettings,
                revision: reconciliation.revision
            )
            throw GestureLibraryPersistenceError.configurationChanged
        }
        installPersistedGestureSettings(
            updatedSettings,
            revision: configuration.revision
        )
    }

    /// Removes one stored gesture without revalidating unrelated legacy entries.
    /// Deletion can only reduce the executable gesture set, so it remains a safe
    /// recovery operation even when another saved definition no longer passes a
    /// newer validator.
    func deleteCustomGesture(
        id: UUID,
        expectedRevision: Int
    ) async throws {
        guard revision == expectedRevision else {
            throw GestureLibraryPersistenceError.configurationChanged
        }

        let baselineRevision = revision
        var updatedSettings = gestureSettings
        updatedSettings.customGestures.removeAll { $0.id == id }
        guard updatedSettings.customGestures.count != gestureSettings.customGestures.count else {
            return
        }

        var configuration = currentConfiguration()
        configuration.revision = baselineRevision + 1
        configuration.gestureSettings = updatedSettings
        try await repository.save(configuration)

        guard revision == baselineRevision else {
            var reconciliation = currentConfiguration()
            reconciliation.revision = max(revision, configuration.revision) + 1
            try await repository.save(reconciliation)
            installPersistedGestureSettings(
                gestureSettings,
                revision: reconciliation.revision
            )
            throw GestureLibraryPersistenceError.configurationChanged
        }
        installPersistedGestureSettings(
            updatedSettings,
            revision: configuration.revision
        )
    }

    /// Analyzes how `definition` would compete once it runs, whatever its
    /// current qualification or action. Returns nil only when its recognizer
    /// cannot be compiled at all; callers must treat that as blocking.
    func gestureConflictReport(
        for definition: CustomGestureDefinition
    ) -> GestureConflictReport? {
        guard
            let compiledCandidate = CustomGestureCompiler.compileRecognition(
                of: definition,
                generation: UInt64(max(revision, 0))
            )
        else { return nil }
        let existing = CustomGestureCompiler.compile(
            gestureSettings.customGestures.filter { $0.id != definition.id },
            generation: UInt64(max(revision, 0))
        ).snapshot.gestures
        let baseReport = GestureConflictAnalyzer.analyze(
            compiledCandidate,
            customGestures: existing,
            reservations: gestureStudioReservations
        )
        guard definition.coexistence == .earlyReservation,
            let fingerCount = definition.fingerRange.closedRange?.first,
            definition.fingerRange.minimum == definition.fingerRange.maximum,
            let initialZone = definition.stages.first?.initialZone,
            let owner = gestureSettings.customGestures.first(where: {
                $0.id != definition.id && $0.isEnabled
                    && $0.coexistence == .earlyReservation
                    && $0.fingerRange.minimum == fingerCount
                    && $0.fingerRange.maximum == fingerCount
                    && $0.stages.first?.initialZone == initialZone
            })
        else { return baseReport }
        let ownershipConflict = GestureConflict(
            identity: "reservation:\(owner.id.uuidString)",
            severity: .blocked,
            otherGestureID: owner.id,
            title: "Start zone already reserved",
            explanation:
                "\(owner.displayName) already reserves \(fingerCount) contacts in the \(initialZone.displayLabel.lowercased()) zone.",
            suggestion: "Choose another start zone or use Preserve macOS Until Match."
        )
        return GestureConflictReport(conflicts: [ownershipConflict] + baseReport.conflicts)
    }
}

import Combine
import Foundation
import KeyFlowCore

@MainActor
final class GestureCreatorModel: ObservableObject {
    enum Stage: Equatable {
        case configure
        case positiveExamples
        case qualified
        case needsRefinement
        case saved
    }

    @Published var displayName = "Custom Gesture"
    @Published var fingerCount = 4
    @Published var activation: CustomGestureActivation = .discrete
    @Published var shapeIsScaleInvariant = true
    @Published var shapeIsRotationInvariant = false
    @Published var shapeMatchThresholdPercentage = 85.0
    @Published var coexistence: CustomGestureCoexistence = .lateSuppression
    @Published var earlyReservationZone: GestureSurfaceZone = .center
    @Published var stage: Stage = .configure
    @Published var snapshot: GestureLiveTouchSnapshot?
    @Published var trails: [Int: [NormalizedPoint]] = [:]
    @Published var statusMessage = "Configure a gesture, then record guided examples."
    @Published var positiveExamples: [GestureRecordingExample] = []
    @Published var inferredPattern: GestureIntentInferenceResult? {
        didSet { syncPhysicalClickCapture() }
    }
    @Published var derivedGesture: DerivedCustomGesture?
    @Published var testReport: GestureTestLabReport?
    @Published var attemptResults: [GestureCreatorAttemptResult] = []
    @Published var qualifiedDefinition: CustomGestureDefinition?
    @Published var isInspecting = false
    @Published var isArmed = false {
        didSet { syncPhysicalClickCapture() }
    }
    @Published var selectedActionKind: ActionKind?
    @Published var selectedActionValue = ""
    @Published var selectedKeyStroke: KeyStroke?
    @Published var isSaving = false
    @Published var saveError: String?
    @Published var savedDefinitionID: UUID?
    @Published private(set) var editingDefinitionID: UUID?
    @Published private(set) var observedMultitouchStatus: MultitouchProviderStatus
    @Published private(set) var observedPaused: Bool

    let appModel: AppModel
    let inspection: GestureStudioInspectionController
    var recorder: GestureExampleRecorder?
    var trailAccumulator = GestureLiveTouchTrailAccumulator()
    var requiresReleaseBeforeRecording = false {
        didSet { syncPhysicalClickCapture() }
    }
    var nextAttemptSequenceNumber = 1
    var editingOriginalDefinition: CustomGestureDefinition?
    var preferredEditingActivation: CustomGestureActivation?

    init(appModel: AppModel) {
        self.appModel = appModel
        inspection = GestureStudioInspectionController(appModel: appModel)
        observedMultitouchStatus = appModel.multitouchStatus
        observedPaused = appModel.isPaused
        inspection.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        inspection.onInterrupted = { [weak self] in self?.handleInspectionInterruption() }
        inspection.onResumeOpportunity = { [weak self] in self?.startInspectionIfAvailable() }
        inspection.onAvailabilityChanged = { [weak self] in
            guard let self else { return }
            observedMultitouchStatus = inspection.multitouchStatus
            observedPaused = inspection.isPaused
            refreshInspectionAvailability()
        }
    }

    var canEditSetup: Bool { positiveExamples.isEmpty && recorder == nil && !isArmed }

    var isEditingExistingGesture: Bool { editingDefinitionID != nil }

    var usesFreeTransform: Bool {
        get { shapeIsScaleInvariant && shapeIsRotationInvariant }
        set {
            shapeIsScaleInvariant = newValue
            shapeIsRotationInvariant = newValue
            if newValue { coexistence = .lateSuppression }
        }
    }

    var canEditLearnedPatternSettings: Bool {
        inferredPattern != nil && stage == .positiveExamples && recorder == nil && !isArmed
    }

    var currentExampleCount: Int { positiveExamples.count }

    var currentExampleTarget: Int {
        guard let selectedIntent else { return GestureDefinitionDeriver.requiredSimpleExampleCount }
        return GestureDefinitionDeriver.requiredExampleCount(for: selectedIntent)
    }

    var exampleProgressTitle: String { "Positive examples" }

    var canReviseTeachingExamples: Bool {
        stage == .needsRefinement && !positiveExamples.isEmpty
    }

    var currentInstruction: String {
        let instruction =
            selectedIntent?.creatorInstruction
            ?? "Perform the gesture you want KeyFlow to learn, then lift every finger."
        guard stage == .positiveExamples, coexistence == .earlyReservation else { return instruction }
        return "Begin in the \(earlyReservationZone.displayLabel.lowercased()) zone. \(instruction)"
    }

    var latestAttemptResult: GestureCreatorAttemptResult? { attemptResults.last }

    var blockingConflict: GestureConflict? {
        testReport?.conflictReport.conflicts.first { $0.severity >= .needsChange }
    }

    var didPassAllRecordedExamples: Bool {
        guard let testReport, !testReport.attempts.isEmpty else { return false }
        return testReport.attempts.allSatisfy(\.passed)
    }

    var isShapeSelected: Bool {
        guard case .shape = selectedIntent else { return false }
        return true
    }

    var supportedActivations: [CustomGestureActivation] {
        guard fingerCount >= 4, let selectedIntent else { return [.discrete] }
        return selectedIntent.supportedActivations
    }

    var selectedIntent: GestureRecordingIntent? {
        guard let inferred = inferredPattern?.intent else { return nil }
        guard case .shape = inferred else { return inferred }
        return .shape(
            isScaleInvariant: shapeIsScaleInvariant,
            isRotationInvariant: shapeIsRotationInvariant
        )
    }

    var accessibilityDescription: String {
        guard let snapshot, snapshot.phase == .active else { return statusMessage }
        return "\(snapshot.contacts.count) contacts. \(statusMessage)"
    }

    var touchInputStatusTitle: String {
        if isInspecting { return "Touch input ready" }
        if inspection.isRequested, !inspection.isWindowActive { return "Touch input paused" }
        if observedPaused { return "Touch input paused" }
        return switch observedMultitouchStatus {
        case .starting: "Touch input starting…"
        case .running: "Touch input not connected"
        case .unavailable: "Touch input unavailable"
        case .failed: "Touch input could not start"
        }
    }

    var touchInputStatusDetail: String? {
        if isInspecting { return nil }
        if inspection.isRequested, !inspection.isWindowActive {
            return "Released while Gesture Studio is in the background, so KeyFlow keeps working."
        }
        if observedPaused { return "Resume KeyFlow to record a gesture." }
        return switch observedMultitouchStatus {
        case .starting:
            "Waiting for the trackpad provider. Recording will enable automatically."
        case .running:
            statusMessage
        case let .unavailable(issue), let .failed(issue):
            issue.userFacingDescription
        }
    }

    var touchInputStatusSystemImage: String {
        if isInspecting { return "checkmark.shield" }
        return switch observedMultitouchStatus {
        case .starting: "clock.arrow.circlepath"
        case .running: "exclamationmark.triangle"
        case .unavailable, .failed: "exclamationmark.triangle"
        }
    }

    var canRetryInspection: Bool {
        inspection.isRequested
            && inspection.isWindowActive
            && observedMultitouchStatus == .running
            && !observedPaused
            && !isInspecting
    }

    func updateFingerCount(_ count: Int) {
        guard canEditSetup, GestureFrame.supportedContactCounts.contains(count) else { return }
        fingerCount = count
        activation = supportedActivations.contains(activation) ? activation : .discrete
        if fingerCount < 3 { coexistence = .lateSuppression }
    }

    func prepareForCreation() {
        editingOriginalDefinition = nil
        editingDefinitionID = nil
        preferredEditingActivation = nil
        displayName = "Custom Gesture"
        fingerCount = 4
        activation = .discrete
        shapeIsScaleInvariant = true
        shapeIsRotationInvariant = false
        shapeMatchThresholdPercentage = 85
        coexistence = .lateSuppression
        earlyReservationZone = .center
        selectedActionKind = nil
        selectedActionValue = ""
        selectedKeyStroke = nil
        clearDraftState()
        statusMessage = "Configure a gesture, then record guided examples."
    }

    /// Re-teaching records one single-stage gesture, so a sequence cannot be
    /// re-taught: saving would replace all of its stages with one.
    @discardableResult
    func prepareForEditing(_ definition: CustomGestureDefinition) -> Bool {
        guard definition.stages.count == 1 else {
            statusMessage = "Sequences cannot be re-taught. Edit their building blocks or create a new sequence."
            return false
        }
        editingOriginalDefinition = definition
        editingDefinitionID = definition.id
        preferredEditingActivation = definition.activation
        displayName = definition.displayName
        fingerCount =
            GestureFrame.supportedContactCounts.contains(definition.fingerRange.minimum)
            ? definition.fingerRange.minimum
            : 4
        activation = .discrete
        coexistence = definition.coexistence
        earlyReservationZone = definition.stages.first?.initialZone ?? .center
        if let template = definition.stages.compactMap(\.primitive.shapeTemplate).first {
            shapeIsScaleInvariant = template.isScaleInvariant
            shapeIsRotationInvariant = template.isRotationInvariant
            shapeMatchThresholdPercentage = template.requiredSimilarity * 100
        } else {
            shapeIsScaleInvariant = true
            shapeIsRotationInvariant = false
            shapeMatchThresholdPercentage = 85
        }
        if usesFreeTransform {
            coexistence = .lateSuppression
        }
        if case let .supported(action)? = definition.action {
            selectedActionKind = action.kind
            selectedActionValue = action.value
            selectedKeyStroke = action.keyStroke
        } else {
            selectedActionKind = nil
            selectedActionValue = ""
            selectedKeyStroke = nil
        }
        clearDraftState(preservingAction: true)
        statusMessage =
            "Record replacement examples. The saved gesture stays active and unchanged until this edit is verified and saved."
        return true
    }

    func begin() {
        guard stage == .configure, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            statusMessage = "Enter a gesture name before recording."
            return
        }
        stage = .positiveExamples
        armNextExample()
    }

    func armNextExample() {
        guard inspection.isActive, recorder == nil, !isArmed,
            stage == .positiveExamples
        else { return }
        requiresReleaseBeforeRecording = snapshot?.phase == .active
        isArmed = true
        statusMessage =
            requiresReleaseBeforeRecording
            ? "Lift every finger. Recording starts with the next contact."
            : "Ready — \(currentInstruction)"
    }

    func discardLastExample() {
        guard recorder == nil, !isArmed else { return }
        if !positiveExamples.isEmpty {
            positiveExamples.removeLast()
            removeLastSuccessfulAttempt(expectation: .shouldMatch)
            if positiveExamples.isEmpty {
                inferredPattern = nil
                activation = .discrete
            }
            derivedGesture = nil
            testReport = nil
            qualifiedDefinition = nil
            stage = .positiveExamples
        }
        statusMessage = "The last example was discarded."
    }

    func reviseTeachingExamples() {
        guard canReviseTeachingExamples else { return }
        positiveExamples.removeLast()
        removeLastSuccessfulAttempt(expectation: .shouldMatch)
        derivedGesture = nil
        testReport = nil
        qualifiedDefinition = nil
        stage = .positiveExamples
        statusMessage = "The last teaching example was removed. Record a clearer replacement."
    }

    /// Starts over from the latest stored version of the gesture being
    /// re-taught, so a rename made meanwhile in My Gestures is not lost.
    func reset() {
        if let editingOriginalDefinition {
            let latest = appModel.gestureSettings.customGestures.first { $0.id == editingOriginalDefinition.id }
            prepareForEditing(latest ?? editingOriginalDefinition)
            return
        }
        prepareForCreation()
    }

    private func clearDraftState(preservingAction: Bool = false) {
        recorder?.destroy()
        recorder = nil
        positiveExamples.removeAll(keepingCapacity: false)
        inferredPattern = nil
        attemptResults.removeAll(keepingCapacity: false)
        nextAttemptSequenceNumber = 1
        derivedGesture = nil
        testReport = nil
        qualifiedDefinition = nil
        if !preservingAction {
            selectedActionKind = nil
            selectedActionValue = ""
            selectedKeyStroke = nil
        }
        isSaving = false
        saveError = nil
        savedDefinitionID = nil
        isArmed = false
        requiresReleaseBeforeRecording = false
        stage = .configure
    }

    func clearRecordingEvidenceAfterSave() {
        recorder?.destroy()
        recorder = nil
        positiveExamples.removeAll(keepingCapacity: false)
        inferredPattern = nil
        derivedGesture = nil
        testReport = nil
        isArmed = false
        requiresReleaseBeforeRecording = false
    }

    /// Closes the Creator: releases touch input and destroys every recorded
    /// example. Switching tabs uses `suspendInspection()` instead.
    func stop() {
        suspendInspection()
        reset()
    }
}

import Foundation
import KeyFlowCore

@MainActor
final class CompoundGestureBuilderModel: ObservableObject {
    static let unavailableMessage = "Trackpad inspection is unavailable. Check Permissions and resume KeyFlow."
    static let backgroundMessage = "Paused while Gesture Studio is in the background."
    static let busyMessage = "Close the other gesture tool, then try again."

    enum Stage: Equatable {
        case configure
        case qualifying
        case needsRefinement
        case qualified
        case saved
    }

    @Published var displayName = "My Sequence"
    @Published private(set) var stage: Stage = .configure
    @Published private(set) var stageCount = 2
    @Published private(set) var selectedSourceIDs: [UUID?] = [nil, nil, nil]
    @Published private(set) var sources: [CustomGestureDefinition] = []
    @Published private(set) var draft: CustomGestureDefinition?
    @Published private(set) var qualifiedDefinition: CustomGestureDefinition?
    @Published private(set) var attempts: [CompoundGestureQualificationAttempt] = []
    @Published private(set) var snapshot: GestureLiveTouchSnapshot?
    @Published private(set) var trails: [Int: [NormalizedPoint]] = [:]
    @Published private(set) var isInspecting = false
    @Published private(set) var isArmed = false {
        didSet { syncPhysicalClickCapture() }
    }
    @Published private(set) var liveState = "Idle"
    @Published private(set) var liveProgress = 0.0
    @Published var statusMessage = "Choose two or three qualified building blocks."
    @Published var selectedActionKind: ActionKind?
    @Published var selectedActionValue = ""
    @Published var selectedKeyStroke: KeyStroke?
    @Published var isSaving = false
    @Published var saveError: String?

    let appModel: AppModel
    let inspection: GestureStudioInspectionController
    private var evaluator: GestureLiveAttemptEvaluator?
    private var trailAccumulator = GestureLiveTouchTrailAccumulator()
    private var requiresReleaseBeforeAttempt = false {
        didSet { syncPhysicalClickCapture() }
    }

    init(appModel: AppModel) {
        self.appModel = appModel
        inspection = GestureStudioInspectionController(appModel: appModel)
        inspection.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        inspection.onInterrupted = { [weak self] in self?.handleInterruption() }
        inspection.onResumeOpportunity = { [weak self] in self?.startIfAvailable() }
        reloadSources()
    }

    func reloadSources() {
        sources = appModel.gestureSettings.customGestures.filter {
            $0.stages.count == 1 && $0.isQualifiedForCurrentRecognizer
        }
        sanitizeSelections()
    }

    func setStageCount(_ count: Int) {
        guard stage == .configure else { return }
        stageCount = min(max(count, 2), CustomGestureDefinition.maximumStageCount)
        sanitizeSelections()
    }

    func sourceOptions(for index: Int) -> [CustomGestureDefinition] {
        guard (0..<stageCount).contains(index) else { return [] }
        let otherIDs = Set(
            selectedSourceIDs.prefix(stageCount).enumerated().compactMap { offset, id in
                offset == index ? nil : id
            }
        )
        let ranges: [CustomGestureFingerRange] = selectedSourceIDs.prefix(stageCount).enumerated().compactMap {
            offset, id in
            guard offset != index, let id else { return nil }
            return sources.first { $0.id == id }?.fingerRange
        }
        let anchorRange = ranges.first
        return sources.filter { source in
            guard let primitive = source.stages.first?.primitive,
                primitive.supportsCompoundStage(at: index, isFinal: index == stageCount - 1),
                !otherIDs.contains(source.id)
            else { return false }
            return anchorRange == nil || source.fingerRange == anchorRange
        }
    }

    func selectSource(_ id: UUID?, at index: Int) {
        guard stage == .configure, (0..<stageCount).contains(index) else { return }
        selectedSourceIDs[index] = id
        sanitizeSelections(preferredIndex: index)
    }

    func compose() {
        guard stage == .configure, canCompose else {
            statusMessage = "Choose a compatible gesture for every stage."
            return
        }
        do {
            let definition = try CompoundGestureComposer.compose(
                displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                sources: selectedSources,
                userOrder: nextUserOrder
            )
            // Conflicts are known before any physical attempt, so a sequence
            // that can never qualify is rejected before eight attempts.
            if let blockingMessage = blockingConflictMessage(for: definition) {
                statusMessage = blockingMessage
                return
            }
            draft = definition
            qualifiedDefinition = nil
            attempts.removeAll(keepingCapacity: true)
            stage = .qualifying
            statusMessage = "Prove the complete sequence five times, then test three near misses."
        } catch {
            statusMessage = compositionMessage(for: error)
        }
    }

    func retryQualification() {
        guard draft != nil else { return }
        attempts.removeAll(keepingCapacity: true)
        qualifiedDefinition = nil
        evaluator = nil
        isArmed = false
        stage = .qualifying
        statusMessage = "Qualification reset. Perform the complete sequence five times."
    }

    func reset() {
        draft = nil
        qualifiedDefinition = nil
        attempts.removeAll(keepingCapacity: false)
        selectedActionKind = nil
        selectedActionValue = ""
        selectedKeyStroke = nil
        saveError = nil
        isSaving = false
        isArmed = false
        evaluator = nil
        liveState = "Idle"
        liveProgress = 0
        stage = .configure
        reloadSources()
        statusMessage = "Choose two or three qualified building blocks."
    }

    func start(maximumFramesPerSecond: Int) {
        if inspection.isActive, inspection.requestedFramesPerSecond != maximumFramesPerSecond {
            cancelAttempt(instructionForNextTest)
        }
        inspection.request(maximumFramesPerSecond: maximumFramesPerSecond)
        if !inspection.isActive { isInspecting = false }
        startIfAvailable()
    }

    func armNextTest() {
        guard isInspecting, !isArmed, nextExpectation != nil else { return }
        guard let candidate = compiledCandidate,
            let evaluator = GestureLiveAttemptEvaluator(
                candidate: candidate,
                competitors: existingGestures,
                generation: UInt64(max(appModel.revision, 0))
            )
        else {
            statusMessage = "The sequence could not be compiled safely."
            return
        }
        self.evaluator = evaluator
        liveState = "Waiting"
        liveProgress = 0
        requiresReleaseBeforeAttempt = snapshot?.phase == .active
        isArmed = true
        statusMessage =
            requiresReleaseBeforeAttempt
            ? "Lift every finger. The next contact starts the test."
            : instructionForNextTest
    }

    func stop() {
        if isArmed { cancelAttempt(instructionForNextTest) }
        inspection.withdraw()
        clearLiveTouch()
    }

    /// Releases input while the Studio window is in the background, so the
    /// rest of KeyFlow keeps working, and resumes when it returns.
    func setWindowActive(_ isActive: Bool) {
        if !isActive, isArmed {
            cancelAttempt("Test paused while Gesture Studio is in the background. Start it again.")
        }
        inspection.setWindowActive(isActive)
        if isActive {
            startIfAvailable()
        } else if inspection.isRequested {
            clearLiveTouch()
        }
    }

    func finishSave(_ definition: CustomGestureDefinition) {
        qualifiedDefinition = definition
        attempts.removeAll(keepingCapacity: false)
        trails = [:]
        snapshot = nil
        stage = .saved
        statusMessage = "Sequence saved. Qualification evidence was destroyed."
    }

    private func sanitizeSelections(preferredIndex: Int? = nil) {
        for index in 0..<selectedSourceIDs.count where index >= stageCount {
            selectedSourceIDs[index] = nil
        }
        var used: Set<UUID> = []
        var fingerRange: CustomGestureFingerRange?
        var orderedIndices = Array(0..<stageCount)
        if let preferredIndex {
            orderedIndices.removeAll { $0 == preferredIndex }
            orderedIndices.insert(preferredIndex, at: 0)
        }
        for index in orderedIndices {
            guard let id = selectedSourceIDs[index],
                let source = sources.first(where: { $0.id == id }),
                let primitive = source.stages.first?.primitive,
                primitive.supportsCompoundStage(at: index, isFinal: index == stageCount - 1),
                !used.contains(id),
                fingerRange == nil || fingerRange == source.fingerRange
            else {
                selectedSourceIDs[index] = nil
                continue
            }
            used.insert(id)
            fingerRange = fingerRange ?? source.fingerRange
        }
    }

    private func startIfAvailable() {
        guard inspection.isRequested, !inspection.isActive else { return }
        guard inspection.isInputAvailable else {
            statusMessage = Self.unavailableMessage
            return
        }
        switch inspection.begin() {
        case .started:
            isInspecting = true
            // A reason input could not start is stale once it has.
            if [Self.unavailableMessage, Self.backgroundMessage, Self.busyMessage].contains(statusMessage) {
                statusMessage = instructionForNextTest
            }
        case .suspended:
            statusMessage = Self.backgroundMessage
        case .busy:
            statusMessage = Self.busyMessage
        }
    }

    private func receive(_ snapshot: GestureLiveTouchSnapshot) {
        self.snapshot = snapshot
        if snapshot.phase == .active {
            trails = trailAccumulator.update(with: snapshot)
        } else if snapshot.isTerminal {
            trailAccumulator.reset()
            trails = [:]
        }
        if snapshot.phase == .cancelled {
            cancelAttempt("The contact sequence was rejected safely. Lift and retry.")
            return
        }
        if requiresReleaseBeforeAttempt, snapshot.phase == .released {
            requiresReleaseBeforeAttempt = false
            statusMessage = instructionForNextTest
            return
        }
        guard isArmed, !requiresReleaseBeforeAttempt, var evaluator else { return }
        guard let features = snapshot.features else {
            if snapshot.phase == .released, evaluator.arbitratedFingerCount > 0 {
                cancelAttempt("The contacts changed before release, so the test was not counted. Retry.")
            }
            return
        }
        evaluator.update(features)
        self.evaluator = evaluator
        liveState = evaluator.liveState
        liveProgress = evaluator.liveProgress
        if snapshot.phase == .released { finishAttempt() }
    }

    /// The runtime ended input. Only a test in progress is reported, so a
    /// save message stays visible while input reconnects.
    private func handleInterruption() {
        if isArmed { cancelAttempt("Touch input was interrupted. Start the test again.") }
        clearLiveTouch()
    }

    private func finishAttempt() {
        guard let expectation = nextExpectation, let evaluator else { return }
        // A test that never reached the sequence's finger count says nothing
        // about it, so it is retried instead of counting as evidence.
        guard evaluator.reachedCandidateFingerCount else {
            let count = evaluator.candidate.fingerCountRange.lowerBound
            cancelAttempt("Not counted: use exactly \(count) finger\(count == 1 ? "" : "s") for every test. Retry.")
            return
        }
        let attempt = CompoundGestureQualificationAttempt(
            expectation: expectation,
            didMatch: evaluator.didMatch,
            wasAmbiguous: evaluator.wasAmbiguous
        )
        attempts.append(attempt)
        isArmed = false
        self.evaluator = nil
        guard attempt.passed else {
            stage = .needsRefinement
            statusMessage = "This test failed. Reset qualification and refine the stage sequence."
            return
        }
        if positivePassCount < CompoundGestureComposer.requiredPositiveTestCount {
            statusMessage = "Positive test passed. \(positivePassCount) of 5 complete."
            return
        }
        if negativePassCount < CompoundGestureComposer.requiredNegativeTestCount {
            statusMessage =
                negativePassCount == 0
                ? "Positive tests passed. Now perform three near misses."
                : "Near-miss test passed. \(negativePassCount) of 3 complete."
            return
        }
        completeQualification()
    }

    private func completeQualification() {
        guard let draft, let candidate = compiledCandidate else {
            stage = .needsRefinement
            statusMessage = "The sequence could not be qualified safely."
            return
        }
        let report = GestureConflictAnalyzer.analyze(
            candidate,
            customGestures: existingGestures,
            reservations: appModel.gestureStudioReservations
        )
        guard
            let qualified = CompoundGestureComposer.qualify(
                draft,
                positivePassCount: positivePassCount,
                negativePassCount: negativePassCount,
                conflictReport: report
            )
        else {
            stage = .needsRefinement
            statusMessage =
                report.conflicts.first?.explanation
                ?? "The sequence needs refinement before it can be saved."
            return
        }
        qualifiedDefinition = qualified
        stage = .qualified
        statusMessage = "Sequence qualified. Assign an action or save it disabled."
    }

    private func cancelAttempt(_ message: String) {
        isArmed = false
        requiresReleaseBeforeAttempt = false
        evaluator = nil
        liveState = "Cancelled"
        liveProgress = 0
        statusMessage = message
    }

    private func clearLiveTouch() {
        isInspecting = false
        snapshot = nil
        trailAccumulator.reset()
        trails = [:]
    }

    /// Physical clicks are consumed only while an armed test of a sequence
    /// containing a click is waiting for its exact finger count.
    private func syncPhysicalClickCapture() {
        guard let draft, isArmed, !requiresReleaseBeforeAttempt,
            draft.fingerRange.minimum == draft.fingerRange.maximum,
            draft.stages.contains(where: \.primitive.isPhysicalClick)
        else {
            inspection.setPhysicalClickCapture(fingerCount: nil)
            return
        }
        inspection.setPhysicalClickCapture(fingerCount: draft.fingerRange.minimum)
    }
}

import Foundation
import KeyFlowCore

enum SavedGestureTestExpectation: String, CaseIterable, Identifiable {
    case shouldMatch
    case shouldNotMatch

    var id: Self { self }
    var title: String { self == .shouldMatch ? "Should Match" : "Should Not Match" }
}

struct SavedGestureTestAttempt: Identifiable, Equatable {
    let id: UUID
    let expectation: SavedGestureTestExpectation
    let didMatch: Bool
    let wasAmbiguous: Bool
    let peakProgress: Double
    let shapeAssessment: GestureShapeMatcher.Assessment?

    var passed: Bool {
        !wasAmbiguous && (expectation == .shouldMatch ? didMatch : !didMatch)
    }
}

@MainActor
final class SavedGestureTestModel: ObservableObject {
    static let maximumAttemptCount = 20
    static let idleMessage = "Choose an expectation, then start a test."
    static let unavailableMessage = "Trackpad inspection is unavailable. Check Permissions and resume KeyFlow."
    static let backgroundMessage = "Paused while Gesture Studio is in the background."
    static let busyMessage = "Close the other gesture tool, then try Test Lab again."

    @Published private(set) var definition: CustomGestureDefinition?
    @Published private(set) var snapshot: GestureLiveTouchSnapshot?
    @Published private(set) var trails: [Int: [NormalizedPoint]] = [:]
    @Published private(set) var attempts: [SavedGestureTestAttempt] = []
    @Published private(set) var statusMessage = SavedGestureTestModel.idleMessage
    @Published private(set) var liveState = "Idle"
    @Published private(set) var liveProgress = 0.0
    @Published private(set) var liveShapeAssessment: GestureShapeMatcher.Assessment?
    @Published private(set) var isInspecting = false
    @Published private(set) var isArmed = false {
        didSet { syncPhysicalClickCapture() }
    }
    @Published private(set) var requalificationPositivePasses = 0
    @Published private(set) var requalificationNegativePasses = 0

    private let appModel: AppModel
    private let definitionID: UUID
    /// The conflicts the gesture already had when Test Lab opened it. Only
    /// conflicts beyond these block its requalification.
    private let conflictsBeforeRequalification: GestureConflictReport?
    let inspection: GestureStudioInspectionController
    private(set) var pendingRequalification: Task<Void, Never>?
    private var evaluator: GestureLiveAttemptEvaluator?
    private var trailAccumulator = GestureLiveTouchTrailAccumulator()
    private var expectation: SavedGestureTestExpectation?
    private var requiresReleaseBeforeAttempt = false {
        didSet { syncPhysicalClickCapture() }
    }
    private var shapePath: [NormalizedPoint] = []

    init(appModel: AppModel, definitionID: UUID) {
        self.appModel = appModel
        self.definitionID = definitionID
        inspection = GestureStudioInspectionController(appModel: appModel)
        let definition = appModel.gestureSettings.customGestures.first { $0.id == definitionID }
        self.definition = definition
        conflictsBeforeRequalification = definition.flatMap {
            $0.needsRequalification ? appModel.gestureConflictReport(for: $0) : nil
        }
        inspection.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        inspection.onInterrupted = { [weak self] in self?.handleInterruption() }
        inspection.onResumeOpportunity = { [weak self] in self?.startIfAvailable() }
    }

    var accessibilityDescription: String {
        guard let snapshot, snapshot.phase == .active else { return statusMessage }
        if usesReleaseTimeShapeEvaluation {
            return "\(snapshot.contacts.count) contacts. Tracing shape; similarity is evaluated after lift."
        }
        return
            "\(snapshot.contacts.count) contacts. \(liveState), "
            + "\(Int(liveProgress * 100)) percent activation progress."
    }

    var usesReleaseTimeShapeEvaluation: Bool {
        guard let definition, let first = definition.stages.first else { return false }
        if case .shape = first.primitive { return true }
        return false
    }

    /// Test Lab runs for qualified gestures and for saved gestures waiting
    /// for a retest, which it can qualify again.
    var canRunTests: Bool {
        guard let definition else { return false }
        return definition.isQualifiedForCurrentRecognizer || definition.needsRequalification
    }

    func start(maximumFramesPerSecond: Int) {
        guard canRunTests else {
            statusMessage = "This gesture must be qualified before Test Lab can run."
            return
        }
        if inspection.isActive, inspection.requestedFramesPerSecond != maximumFramesPerSecond {
            cancelAttempt(Self.idleMessage)
        }
        inspection.request(maximumFramesPerSecond: maximumFramesPerSecond)
        if !inspection.isActive { isInspecting = false }
        startIfAvailable()
    }

    func arm(_ expectation: SavedGestureTestExpectation) {
        guard isInspecting, !isArmed else { return }
        guard let candidate = compiledCandidate,
            let evaluator = GestureLiveAttemptEvaluator(
                candidate: candidate,
                competitors: competingGestures,
                generation: UInt64(max(appModel.revision, 0))
            )
        else {
            statusMessage = "Not evaluated: the saved definition could not be compiled safely."
            return
        }
        self.expectation = expectation
        self.evaluator = evaluator
        shapePath.removeAll(keepingCapacity: true)
        liveShapeAssessment = nil
        liveProgress = 0
        liveState = "Waiting"
        requiresReleaseBeforeAttempt = snapshot?.phase == .active
        isArmed = true
        statusMessage =
            requiresReleaseBeforeAttempt
            ? "Lift every finger. The next contact starts the test."
            : "Ready — perform the test gesture."
    }

    func clearAttempts() {
        attempts.removeAll(keepingCapacity: true)
        resetRequalificationEvidence()
    }

    func stop() {
        cancelAttempt(Self.idleMessage)
        inspection.withdraw()
        clearLiveTouch()
        liveState = "Idle"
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
                statusMessage = Self.idleMessage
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
            statusMessage = "Ready — perform the test gesture."
            return
        }
        guard isArmed, !requiresReleaseBeforeAttempt, var evaluator else { return }
        guard let features = snapshot.features else {
            if snapshot.phase == .released, evaluator.arbitratedFingerCount > 0 {
                cancelAttempt("The contacts changed before release, so the test was not evaluated. Retry.")
            }
            return
        }
        evaluator.update(features)
        self.evaluator = evaluator
        liveState = evaluator.liveState
        liveProgress = evaluator.liveProgress
        if evaluator.reachedCandidateFingerCount, features.contactCount == evaluator.arbitratedFingerCount {
            appendShapePoint(features.centroid)
        }
        if snapshot.phase == .released {
            liveShapeAssessment = assessShapePath()
            finishAttempt()
        }
    }

    private func finishAttempt() {
        guard let expectation, let evaluator else { return }
        // An attempt that never reached the gesture's finger count says
        // nothing about it; counting it would be a vacuous pass or failure.
        guard evaluator.reachedCandidateFingerCount else {
            let count = evaluator.candidate.fingerCountRange.lowerBound
            cancelAttempt("Not evaluated: use exactly \(count) finger\(count == 1 ? "" : "s") for every test. Retry.")
            return
        }
        let attempt = SavedGestureTestAttempt(
            id: UUID(),
            expectation: expectation,
            didMatch: evaluator.didMatch,
            wasAmbiguous: evaluator.wasAmbiguous,
            peakProgress: evaluator.peakProgress,
            shapeAssessment: liveShapeAssessment
        )
        attempts.append(attempt)
        if attempts.count > Self.maximumAttemptCount {
            attempts.removeFirst(attempts.count - Self.maximumAttemptCount)
        }
        statusMessage =
            attempt.passed
            ? "Test passed. Choose another expectation to continue." : "Test failed. Review the result and retry."
        isArmed = false
        self.expectation = nil
        self.evaluator = nil
        shapePath.removeAll(keepingCapacity: true)
        recordRequalificationEvidence(attempt)
    }

    private func cancelAttempt(_ message: String) {
        isArmed = false
        requiresReleaseBeforeAttempt = false
        expectation = nil
        evaluator = nil
        statusMessage = message
        liveState = "Cancelled"
        liveProgress = 0
        liveShapeAssessment = nil
        shapePath.removeAll(keepingCapacity: true)
    }

    private func handleInterruption() {
        if isArmed { cancelAttempt("Touch input was interrupted. Start the test again.") }
        clearLiveTouch()
    }

    private func clearLiveTouch() {
        isInspecting = false
        snapshot = nil
        trailAccumulator.reset()
        trails = [:]
        liveProgress = 0
    }

    /// Physical clicks are consumed only while an armed test of a click
    /// gesture is waiting for its exact finger count.
    private func syncPhysicalClickCapture() {
        guard let definition, isArmed, !requiresReleaseBeforeAttempt,
            definition.fingerRange.minimum == definition.fingerRange.maximum,
            definition.stages.contains(where: \.primitive.isPhysicalClick)
        else {
            inspection.setPhysicalClickCapture(fingerCount: nil)
            return
        }
        inspection.setPhysicalClickCapture(fingerCount: definition.fingerRange.minimum)
    }

    private var compiledCandidate: CompiledGesture? {
        definition.flatMap {
            CustomGestureCompiler.compileRecognition(
                of: $0,
                generation: UInt64(max(appModel.revision, 0))
            )
        }
    }

    private var competingGestures: [CompiledGesture] {
        RuntimeSnapshot(configuration: appModel.currentConfiguration())
            .compiledCustomGestures.snapshot.gestures.filter { $0.id != definitionID }
    }

    private func assessShapePath() -> GestureShapeMatcher.Assessment? {
        guard let candidate = compiledCandidate,
            case let .shape(template, _) = candidate.primitive
        else { return nil }
        return GestureShapeMatcher.assess(path: shapePath, template: template)
    }

    private func appendShapePoint(_ point: NormalizedPoint) {
        if let last = shapePath.last,
            hypot(point.x - last.x, point.y - last.y) < 0.001
        {
            return
        }
        if shapePath.count == ShapeGestureRecognizer.maximumCapturedPointCount {
            shapePath = shapePath.enumerated().compactMap {
                $0.offset.isMultiple(of: 2) ? $0.element : nil
            }
        }
        shapePath.append(point)
    }
}

extension SavedGestureTestModel {
    var needsRequalification: Bool { definition?.needsRequalification == true }

    /// Intended tests that must pass in a row before Test Lab qualifies an
    /// edited gesture again: three for one gesture, as the Creator requires,
    /// and the full sequence proof for a staged gesture.
    var requiredRequalificationPositives: Int {
        isStaged ? CompoundGestureComposer.requiredPositiveTestCount : GestureTestLabEvaluator.requiredPositiveCount
    }

    var requiredRequalificationNegatives: Int {
        isStaged ? CompoundGestureComposer.requiredNegativeTestCount : 0
    }

    private var isStaged: Bool { (definition?.stages.count ?? 0) > 1 }

    private func resetRequalificationEvidence() {
        requalificationPositivePasses = 0
        requalificationNegativePasses = 0
    }

    /// Any failed test restarts the evidence, so qualification always rests
    /// on an unbroken run of passing attempts.
    private func recordRequalificationEvidence(_ attempt: SavedGestureTestAttempt) {
        guard needsRequalification, pendingRequalification == nil else { return }
        guard attempt.passed else {
            resetRequalificationEvidence()
            return
        }
        switch attempt.expectation {
        case .shouldMatch: requalificationPositivePasses += 1
        case .shouldNotMatch: requalificationNegativePasses += 1
        }
        guard requalificationPositivePasses >= requiredRequalificationPositives,
            requalificationNegativePasses >= requiredRequalificationNegatives
        else { return }
        pendingRequalification = Task { [weak self] in
            await self?.persistRequalification()
        }
    }

    /// Writes the new qualification by compare-and-swap on the tested
    /// revision, so a gesture edited meanwhile is never qualified blindly.
    /// An enabled gesture keeps conflicts it already had when Test Lab opened
    /// it, since requalifying restores its earlier state; a blocking conflict
    /// that appeared since, such as a fixed KeyFlow gesture enabled meanwhile,
    /// still refuses it.
    private func persistRequalification() async {
        defer { pendingRequalification = nil }
        let positives = requalificationPositivePasses
        let negatives = requalificationNegativePasses
        resetRequalificationEvidence()
        var definitions = appModel.gestureSettings.customGestures
        guard let tested = definition,
            let index = definitions.firstIndex(where: { $0.id == definitionID }),
            definitions[index].revision == tested.revision,
            definitions[index].hasSameRecognition(as: tested)
        else {
            statusMessage = "This gesture changed while it was being tested. Reopen Test Lab to requalify it."
            return
        }
        definitions[index].qualification = CustomGestureQualification(
            state: .qualified,
            testedSampleCount: positives + negatives,
            verificationLevel: negatives >= GestureTestLabEvaluator.recommendedSafetyCheckCount
                ? .safetyTested : .positiveExamplesOnly,
            qualifiedAt: .now
        )
        definitions[index].revision += 1
        if definitions[index].isEnabled {
            guard
                let report = appModel.gestureConflictReport(for: definitions[index])?
                    .introduced(comparedTo: conflictsBeforeRequalification),
                report.outcome < .needsChange
            else {
                statusMessage =
                    "Tests passed, but this enabled gesture now conflicts with another gesture. Disable it in My Gestures, then requalify it."
                return
            }
        }
        do {
            try await appModel.persistCustomGestures(definitions, expectedRevision: appModel.revision)
            definition = definitions[index]
            statusMessage =
                definitions[index].isEnabled
                ? "Gesture requalified. It is running again."
                : "Gesture requalified. Enable it in My Gestures to use it."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

extension CustomGesturePrimitive {
    var isPhysicalClick: Bool {
        if case .physicalClick = self { return true }
        return false
    }
}

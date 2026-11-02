import Combine
import Foundation

/// Routes live-touch snapshots to the Studio screen that owns each inspection
/// session. Ending one screen's session therefore never detaches another
/// screen that started its own session during the same tab switch.
///
/// Every entry holds its owner weakly. A screen freed without `stop()` never
/// leaves an entry behind: its controller prunes the router once it is gone,
/// and every registration and dispatch prunes entries of freed owners too.
@MainActor
enum GestureLiveTouchSnapshotRouter {
    private struct Entry<Callback> {
        weak var owner: AnyObject?
        let callback: Callback
    }

    private static var handlers: [UUID: Entry<(GestureLiveTouchSnapshot) -> Void>] = [:]
    private static var releaseObservers: [ObjectIdentifier: Entry<() -> Void>] = [:]

    static func route(_ snapshot: GestureLiveTouchSnapshot) {
        pruneFreedOwners()
        handlers[snapshot.sessionID]?.callback(snapshot)
    }

    static func register(
        sessionID: UUID,
        owner: AnyObject,
        handler: @escaping (GestureLiveTouchSnapshot) -> Void
    ) {
        pruneFreedOwners()
        handlers[sessionID] = Entry(owner: owner, callback: handler)
    }

    /// Removes one session's handler and lets screens that were refused the
    /// exclusive lease try again now that it may be free.
    static func unregister(sessionID: UUID) {
        guard handlers.removeValue(forKey: sessionID) != nil else { return }
        notifyRelease()
    }

    static func observeRelease(by owner: AnyObject, _ observer: @escaping () -> Void) {
        pruneFreedOwners()
        releaseObservers[ObjectIdentifier(owner)] = Entry(owner: owner, callback: observer)
    }

    static func stopObservingRelease(by owner: AnyObject) {
        releaseObservers[ObjectIdentifier(owner)] = nil
    }

    /// Whether a handler is registered for `sessionID`. Entries of freed
    /// owners are not pruned first, so this reports exactly what is stored.
    static func hasHandler(for sessionID: UUID) -> Bool {
        handlers[sessionID] != nil
    }

    /// Drops the entries of owners freed without ending their session. Such
    /// a session's lease ended with its owner, so screens waiting for the
    /// lease may try again.
    static func pruneFreedOwners() {
        if releaseObservers.values.contains(where: { $0.owner == nil }) {
            releaseObservers = releaseObservers.filter { $0.value.owner != nil }
        }
        guard handlers.values.contains(where: { $0.owner == nil }) else { return }
        handlers = handlers.filter { $0.value.owner != nil }
        notifyRelease()
    }

    private static func notifyRelease() {
        for observer in Array(releaseObservers.values) where observer.owner != nil {
            observer.callback()
        }
    }
}

/// Owns one Studio screen's exclusive, non-executing inspection session.
///
/// The session exists only while its screen is shown in the frontmost Studio
/// window. While it exists, KeyFlow's gestures are paused, so the controller
/// releases it as soon as the window moves to the background and lets the
/// owner restart it later. It also offers a restart when KeyFlow is resumed
/// or the trackpad provider returns to running. Physical clicks pass through
/// unless the owner has armed an attempt that expects one.
@MainActor
final class GestureStudioInspectionController {
    enum BeginOutcome: Equatable {
        case started
        case suspended
        case busy
    }

    /// Automatic restarts allowed after interruptions with no touch input in
    /// between, so a runtime that keeps ending sessions cannot loop.
    static let maximumConsecutiveRestarts = 3

    private let appModel: AppModel
    private var session: (any GestureInspectionSessionControlling)?
    private var availabilityObservations: Set<AnyCancellable> = []
    private(set) var requestedFramesPerSecond: Int?
    private var clickCaptureFingerCount: Int?
    private var consecutiveInterruptions = 0
    private(set) var isWindowActive = true
    private(set) var pendingResume: Task<Void, Never>?
    /// KeyFlow's provider status and paused state as last published. Owners
    /// read these, not `AppModel`, whose values change only after observers
    /// were notified.
    private(set) var multitouchStatus: MultitouchProviderStatus
    private(set) var isPaused: Bool

    /// Receives snapshots of the active session only.
    var onSnapshot: ((GestureLiveTouchSnapshot) -> Void)?
    /// Called when the runtime ended the session without the owner asking.
    var onInterrupted: (() -> Void)?
    /// Called when the owner may be able to start a session again.
    var onResumeOpportunity: (() -> Void)?
    /// Called after KeyFlow is paused or resumed, or the provider status
    /// changes, before any restart it allows.
    var onAvailabilityChanged: (() -> Void)?

    init(appModel: AppModel) {
        self.appModel = appModel
        multitouchStatus = appModel.multitouchStatus
        isPaused = appModel.isPaused
        appModel.$multitouchStatus
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] status in self?.updateAvailability(multitouchStatus: status) }
            .store(in: &availabilityObservations)
        appModel.$isPaused
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] paused in self?.updateAvailability(isPaused: paused) }
            .store(in: &availabilityObservations)
    }

    /// A screen freed without `stop()` leaves its router entries behind. They
    /// hold this controller weakly, so the main actor prunes them once it is
    /// gone.
    deinit {
        Task { @MainActor in GestureLiveTouchSnapshotRouter.pruneFreedOwners() }
    }

    var isActive: Bool { session != nil }
    var isRequested: Bool { requestedFramesPerSecond != nil }
    var isInputAvailable: Bool { multitouchStatus == .running && !isPaused }

    /// Records that the owner wants live input at `maximumFramesPerSecond`.
    /// A running session at another rate is replaced by the next `begin()`.
    func request(maximumFramesPerSecond: Int) {
        if let requestedFramesPerSecond, requestedFramesPerSecond != maximumFramesPerSecond {
            end()
        }
        requestedFramesPerSecond = maximumFramesPerSecond
    }

    /// Ends the session and forgets the request until the owner asks again.
    func withdraw() {
        requestedFramesPerSecond = nil
        consecutiveInterruptions = 0
        pendingResume?.cancel()
        pendingResume = nil
        GestureLiveTouchSnapshotRouter.stopObservingRelease(by: self)
        end()
    }

    /// Starts the requested session. Callers check provider availability.
    func begin() -> BeginOutcome {
        if session != nil { return .started }
        guard let requestedFramesPerSecond, isWindowActive else { return .suspended }
        let sessionID = UUID()
        appModel.setGestureLiveTouchSnapshotHandler(sessionID: sessionID, owner: self) { [weak self] snapshot in
            self?.receive(snapshot)
        }
        do {
            let started = try appModel.beginGestureInspection(
                sessionID: sessionID,
                maximumFramesPerSecond: requestedFramesPerSecond
            )
            session = started
            GestureLiveTouchSnapshotRouter.stopObservingRelease(by: self)
            if let clickCaptureFingerCount {
                started.setPhysicalClickCapture(fingerCount: clickCaptureFingerCount)
            }
            return .started
        } catch {
            appModel.removeGestureLiveTouchSnapshotHandler(sessionID: sessionID)
            GestureLiveTouchSnapshotRouter.observeRelease(by: self) { [weak self] in
                self?.scheduleResumeOpportunity()
            }
            return .busy
        }
    }

    /// Ends the session the owner holds, if any. The resulting `.stopped`
    /// snapshot is not reported as an interruption.
    func end() {
        guard let session else { return }
        self.session = nil
        session.finish()
        appModel.removeGestureLiveTouchSnapshotHandler(sessionID: session.sessionID)
    }

    /// Releases input while the Studio window is in the background. The owner
    /// restarts the session when the window returns to the front.
    func setWindowActive(_ isActive: Bool) {
        isWindowActive = isActive
        if isActive {
            consecutiveInterruptions = 0
        } else {
            end()
        }
    }

    /// Consumes physical clicks with exactly `fingerCount` contacts while an
    /// armed attempt expects one; nil lets every native click through.
    func setPhysicalClickCapture(fingerCount: Int?) {
        guard clickCaptureFingerCount != fingerCount else { return }
        clickCaptureFingerCount = fingerCount
        session?.setPhysicalClickCapture(fingerCount: fingerCount)
    }

    private func receive(_ snapshot: GestureLiveTouchSnapshot) {
        guard let session, snapshot.sessionID == session.sessionID else { return }
        guard snapshot.phase == .stopped else {
            if snapshot.phase == .active { consecutiveInterruptions = 0 }
            onSnapshot?(snapshot)
            return
        }
        self.session = nil
        clickCaptureFingerCount = nil
        appModel.removeGestureLiveTouchSnapshotHandler(sessionID: session.sessionID)
        onSnapshot?(snapshot)
        onInterrupted?()
        consecutiveInterruptions += 1
        if consecutiveInterruptions <= Self.maximumConsecutiveRestarts {
            scheduleResumeOpportunity()
        }
    }

    /// Input that becomes available is offered to the owner at once, but only
    /// while it is shown in the frontmost window. Resuming KeyFlow is the
    /// user's own request, like bringing the window forward, so it clears the
    /// interruption count; a provider that returns to running restarts input
    /// only within `maximumConsecutiveRestarts`, so a provider that fails
    /// whenever inspection starts cannot loop.
    private func updateAvailability(
        multitouchStatus: MultitouchProviderStatus? = nil,
        isPaused: Bool? = nil
    ) {
        let wasAvailable = isInputAvailable
        if let multitouchStatus { self.multitouchStatus = multitouchStatus }
        if let isPaused {
            if self.isPaused, !isPaused { consecutiveInterruptions = 0 }
            self.isPaused = isPaused
        }
        onAvailabilityChanged?()
        guard isInputAvailable, !wasAvailable, isRequested, isWindowActive, session == nil,
            consecutiveInterruptions <= Self.maximumConsecutiveRestarts
        else { return }
        onResumeOpportunity?()
    }

    /// Restarting from inside the runtime's stop callback would race its
    /// teardown, so resumption always waits for the next main-actor turn.
    private func scheduleResumeOpportunity() {
        guard isRequested, pendingResume == nil else { return }
        pendingResume = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            pendingResume = nil
            guard isRequested, isWindowActive, session == nil else { return }
            onResumeOpportunity?()
        }
    }
}

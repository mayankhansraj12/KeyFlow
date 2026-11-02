import Foundation
import KeyFlowCore

@MainActor
final class GestureStudioModel: ObservableObject {
    static let readyMessage = "Place one to five fingers on the trackpad."

    @Published private(set) var snapshot: GestureLiveTouchSnapshot?
    @Published private(set) var trails: [Int: [NormalizedPoint]] = [:]
    @Published private(set) var isInspecting = false
    @Published private(set) var statusMessage = GestureStudioModel.readyMessage

    let inspection: GestureStudioInspectionController
    private var trailAccumulator = GestureLiveTouchTrailAccumulator()

    init(appModel: AppModel) {
        inspection = GestureStudioInspectionController(appModel: appModel)
        inspection.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        inspection.onInterrupted = { [weak self] in self?.handleInterruption() }
        inspection.onResumeOpportunity = { [weak self] in self?.startIfAvailable() }
        inspection.onAvailabilityChanged = { [weak self] in self?.showUnavailableReason() }
    }

    var providerStatusDescription: String {
        switch inspection.multitouchStatus {
        case .starting: "Trackpad input is starting…"
        case .running: "Live input ready"
        case let .unavailable(issue), let .failed(issue): issue.userFacingDescription
        }
    }

    var accessibilityDescription: String {
        guard let snapshot, snapshot.phase == .active else { return statusMessage }
        let direction = snapshot.features?.principalAxis.displayName ?? "stationary"
        return String(snapshot.contacts.count) + " contacts, movement " + direction
            + ", engine " + snapshot.engineState.rawValue + "."
    }

    /// Live Touch only observes: it never asks the runtime to consume a
    /// physical click, so every click reaches macOS while it is open.
    func start(maximumFramesPerSecond: Int) {
        inspection.request(maximumFramesPerSecond: maximumFramesPerSecond)
        startIfAvailable()
    }

    func stop() {
        inspection.withdraw()
        clearTransientState()
        isInspecting = false
    }

    /// Releases input while the Studio window is in the background, so the
    /// rest of KeyFlow keeps working, and resumes when it returns.
    func setWindowActive(_ isActive: Bool) {
        inspection.setWindowActive(isActive)
        if isActive {
            startIfAvailable()
        } else if inspection.isRequested {
            clearTransientState()
            isInspecting = false
            statusMessage = "Paused while Gesture Studio is in the background."
        }
    }

    private var unavailableReason: String? {
        if inspection.multitouchStatus != .running { return providerStatusDescription }
        return inspection.isPaused ? "Resume KeyFlow before opening Live Touch." : nil
    }

    /// Keeps the reason current while Live Touch waits for input; the
    /// controller restarts input once it becomes available.
    private func showUnavailableReason() {
        guard inspection.isRequested, inspection.isWindowActive, !inspection.isActive,
            let unavailableReason
        else { return }
        statusMessage = unavailableReason
    }

    private func startIfAvailable() {
        guard inspection.isRequested, !inspection.isActive else { return }
        if let unavailableReason {
            statusMessage = unavailableReason
            return
        }
        switch inspection.begin() {
        case .started:
            isInspecting = true
            statusMessage = Self.readyMessage
        case .suspended:
            statusMessage = "Paused while Gesture Studio is in the background."
        case .busy:
            statusMessage = "Close the other gesture tool, then try Live Touch again."
        }
    }

    private func receive(_ snapshot: GestureLiveTouchSnapshot) {
        self.snapshot = snapshot

        switch snapshot.phase {
        case .active:
            statusMessage = "Live — mapped actions are temporarily disabled."
            trails = trailAccumulator.update(with: snapshot)
        case .released:
            statusMessage = "Released. Place one to five fingers to inspect again."
            clearTrails()
        case .cancelled:
            statusMessage = "That contact sequence was rejected safely. Lift every finger and retry."
            clearTrails()
        case .stopped:
            break
        case .waiting:
            statusMessage = Self.readyMessage
        }
    }

    private func handleInterruption() {
        isInspecting = false
        snapshot = nil
        clearTrails()
        statusMessage = "Touch input was interrupted. Live Touch reconnects automatically."
    }

    private func clearTransientState() {
        snapshot = nil
        statusMessage = Self.readyMessage
        clearTrails()
    }

    private func clearTrails() {
        trailAccumulator.reset()
        trails = [:]
    }
}

struct GestureLiveTouchTrailAccumulator {
    private struct TimedPoint {
        let timestamp: TimeInterval
        let position: NormalizedPoint
    }

    static let sampleInterval: TimeInterval = 1 / 30
    static let lifetime: TimeInterval = 2
    static let maximumPointCount = 60

    private var storage: [Int: [TimedPoint]] = [:]
    private var lastSampleTime: TimeInterval = -.infinity

    mutating func update(
        with snapshot: GestureLiveTouchSnapshot
    ) -> [Int: [NormalizedPoint]] {
        guard snapshot.phase == .active else {
            reset()
            return [:]
        }
        guard snapshot.timestamp - lastSampleTime + 0.000_000_001 >= Self.sampleInterval else {
            return visiblePoints
        }
        lastSampleTime = snapshot.timestamp
        let cutoff = snapshot.timestamp - Self.lifetime
        let activeOrdinals = Set(snapshot.contacts.map(\.ordinal))
        for contact in snapshot.contacts {
            var points = storage[contact.ordinal, default: []]
            points.append(TimedPoint(timestamp: snapshot.timestamp, position: contact.position))
            points.removeAll { $0.timestamp < cutoff }
            if points.count > Self.maximumPointCount {
                points.removeFirst(points.count - Self.maximumPointCount)
            }
            storage[contact.ordinal] = points
        }
        storage = storage.filter { activeOrdinals.contains($0.key) }
        return visiblePoints
    }

    mutating func reset() {
        storage.removeAll(keepingCapacity: true)
        lastSampleTime = -.infinity
    }

    private var visiblePoints: [Int: [NormalizedPoint]] {
        storage.mapValues { $0.map(\.position) }
    }
}

private extension GesturePrincipalAxis {
    var displayName: String {
        switch self {
        case .stationary: "stationary"
        case .horizontal: "horizontal"
        case .vertical: "vertical"
        case .diagonal: "diagonal"
        }
    }
}

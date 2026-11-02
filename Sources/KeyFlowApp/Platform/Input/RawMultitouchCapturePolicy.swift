import Foundation
import KeyFlowCore

/// Which contact counts cross the native boundary, and how often. Movement counts
/// forward rate-limited moving frames; stationary counts also forward still
/// frames; boundary counts forward only a lifecycle's first frame, its
/// contact-count changes and its release.
struct RawMultitouchCapturePolicy: Equatable, Sendable {
    private static let supportedContactCounts = Set(GestureFrame.supportedContactCounts)

    let movementContactMask: UInt32
    let stationaryContactMask: UInt32
    let boundaryContactMask: UInt32

    init(movementContactMask: UInt32, stationaryContactMask: UInt32, boundaryContactMask: UInt32 = 0) {
        self.movementContactMask = movementContactMask
        self.stationaryContactMask = stationaryContactMask & movementContactMask
        self.boundaryContactMask = boundaryContactMask & ~movementContactMask
    }

    static func normal(
        movementContactCounts: Set<Int>? = nil,
        stationaryContactCounts: Set<Int> = [],
        boundaryContactCounts: Set<Int> = []
    ) -> Self {
        let movement = (movementContactCounts ?? [3, 4, 5]).intersection(supportedContactCounts)
        return Self(
            movementContactMask: mask(for: movement),
            stationaryContactMask: mask(for: stationaryContactCounts),
            boundaryContactMask: mask(for: boundaryContactCounts)
        )
    }

    /// Normal-route demand for a snapshot. Every count a custom definition or a
    /// non-click built-in mapping uses captures movement. Hold and physical-click
    /// stages also capture still frames: a Hold needs them to measure time, and a
    /// predicted click consumption is judged against how fresh recognition is.
    /// A count whose only consumers are built-in click mappings captures just its
    /// lifecycle boundaries, because the event tap needs only the contact count.
    static func normal(
        snapshot: CompiledGestureSnapshot,
        fixedGestureContactCounts: Set<Int>,
        fixedGestureTriggers: Set<TriggerKind>
    ) -> Self {
        var customCounts: Set<Int> = []
        var stationaryCounts: Set<Int> = []
        for gesture in snapshot.gestures {
            let needsStillFrames = gesture.stages.contains { stage in
                switch stage.primitive {
                case .hold, .physicalClick: true
                default: false
                }
            }
            for fingerCount in gesture.fingerCountRange {
                customCounts.insert(fingerCount)
                if needsStillFrames { stationaryCounts.insert(fingerCount) }
            }
        }
        let clickOnlyCounts = fixedGestureContactCounts.subtracting(customCounts).filter { fingerCount in
            let triggers = fixedGestureTriggers.filter { $0.fingerCount == fingerCount }
            return !triggers.isEmpty && triggers.allSatisfy(\.isClickGesture)
        }
        return normal(
            movementContactCounts: fixedGestureContactCounts.subtracting(clickOnlyCounts).union(customCounts),
            stationaryContactCounts: stationaryCounts,
            boundaryContactCounts: clickOnlyCounts
        )
    }

    // Studio forwards rate-limited stationary frames so a recorded Hold sees the
    // same still frames the runtime's Hold capture receives.
    static let inspection = Self(
        movementContactMask: mask(for: supportedContactCounts),
        stationaryContactMask: mask(for: supportedContactCounts)
    )
    static let calibration = Self(
        movementContactMask: mask(for: supportedContactCounts),
        stationaryContactMask: mask(for: supportedContactCounts)
    )
    /// While paused nothing new is captured; a lifecycle already in progress still
    /// receives its count changes and final release from the bridge.
    static let suspended = Self(movementContactMask: 0, stationaryContactMask: 0)

    var movementContactCounts: Set<Int> { Self.counts(in: movementContactMask) }
    var stationaryContactCounts: Set<Int> { Self.counts(in: stationaryContactMask) }
    var boundaryContactCounts: Set<Int> { Self.counts(in: boundaryContactMask) }

    func capturesMovement(contactCount: Int) -> Bool {
        Self.contains(contactCount, in: movementContactMask)
    }

    func capturesStationary(contactCount: Int) -> Bool {
        Self.contains(contactCount, in: stationaryContactMask)
    }

    private static func mask(for counts: Set<Int>) -> UInt32 {
        counts.reduce(0) { mask, count in
            guard supportedContactCounts.contains(count) else { return mask }
            return mask | (UInt32(1) << UInt32(count))
        }
    }

    private static func counts(in mask: UInt32) -> Set<Int> {
        Set(supportedContactCounts.filter { contains($0, in: mask) })
    }

    private static func contains(_ count: Int, in mask: UInt32) -> Bool {
        guard supportedContactCounts.contains(count) else { return false }
        return mask & (UInt32(1) << UInt32(count)) != 0
    }
}

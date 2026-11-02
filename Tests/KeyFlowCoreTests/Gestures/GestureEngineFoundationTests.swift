import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Extensible gesture engine foundation")
struct GestureEngineFoundationTests {
    @Test("Frames reject duplicate, non-finite, out-of-range, and excess contacts")
    func frameValidation() {
        #expect(throws: GestureFrameValidationError.duplicateContactIdentifier) {
            try frame(
                sequence: 1,
                contacts: [contact(1, 0.4, 0.4), contact(1, 0.5, 0.5)]
            )
        }
        #expect(throws: GestureFrameValidationError.invalidPosition) {
            try frame(sequence: 1, contacts: [contact(1, .nan, 0.5)])
        }
        #expect(throws: GestureFrameValidationError.invalidPosition) {
            try frame(sequence: 1, contacts: [contact(1, 1.1, 0.5)])
        }
        #expect(throws: GestureFrameValidationError.tooManyContacts(6)) {
            try frame(
                sequence: 1,
                contacts: (0..<6).map { contact(Int32($0), 0.5, 0.5) }
            )
        }
    }

    @Test("Feature extraction deterministically derives translation, scale, rotation, and zones")
    func featureExtraction() throws {
        let initial = try frame(
            sequence: 1,
            timestamp: 1,
            contacts: [
                contact(1, 0.4, 0.5),
                contact(2, 0.6, 0.5),
                contact(3, 0.5, 0.6),
                contact(4, 0.5, 0.4),
            ]
        )
        var extractor = try GestureFeatureExtractor(initialFrame: initial)
        let transformed = try frame(
            sequence: 2,
            timestamp: 1.1,
            contacts: [
                contact(1, 0.55, 0.3),
                contact(2, 0.55, 0.7),
                contact(3, 0.35, 0.5),
                contact(4, 0.75, 0.5),
            ]
        )

        let vector = try extractor.update(with: transformed)

        #expect(abs(vector.translation.x - 0.05) < 0.000_001)
        #expect(abs(vector.translation.y) < 0.000_001)
        #expect(abs(vector.scale - 2) < 0.000_001)
        #expect(abs(vector.rotationRadians - .pi / 2) < 0.000_001)
        #expect(vector.principalAxis == .horizontal)
        #expect(vector.initialZone == .center)
        #expect(vector.currentZone == .center)
        #expect(vector.bounds.width == 0.4)
        #expect(vector.placementOrder == [1, 2, 3, 4])
    }

    @Test("Feature sessions support one and two contacts including staggered release")
    func lowContactFeatureSessions() throws {
        let oneInitial = try frame(sequence: 1, contacts: [contact(1, 0.4, 0.5)])
        var one = try GestureSession(generation: 1, initialFrame: oneInitial)
        let oneMoved = try frame(
            sequence: 2,
            timestamp: 0.1,
            contacts: [contact(1, 0.5, 0.5)]
        )
        guard case let .possible(oneFeatures) = one.update(with: oneMoved) else {
            Issue.record("One-contact session did not remain possible")
            return
        }
        #expect(oneFeatures.placementOrder == [1])
        #expect(oneFeatures.translation.x > 0.09)

        let twoInitial = try frame(
            sequence: 1,
            contacts: [contact(10, 0.4, 0.5), contact(20, 0.6, 0.5)]
        )
        var two = try GestureSession(generation: 2, initialFrame: twoInitial)
        guard
            case let .possible(partial) = two.update(
                with: try frame(
                    sequence: 2,
                    timestamp: 0.1,
                    contacts: [contact(20, 0.6, 0.5)]
                )
            )
        else {
            Issue.record("Two-contact partial release did not remain possible")
            return
        }
        #expect(partial.releaseOrder == [1])
        guard
            case let .ended(released) = two.update(
                with: try frame(sequence: 3, timestamp: 0.2, contacts: [])
            )
        else {
            Issue.record("Two-contact session did not end")
            return
        }
        #expect(released.releaseOrder == [1, 2])
    }

    @Test("Identity replacement cancels once and locks the session until release")
    func identityReplacement() throws {
        let initial = try frame(
            sequence: 1,
            contacts: [contact(1, 0.4, 0.5), contact(2, 0.5, 0.5), contact(3, 0.6, 0.5)]
        )
        var session = try GestureSession(generation: 1, initialFrame: initial)
        let replaced = try frame(
            sequence: 2,
            timestamp: 0.1,
            contacts: [contact(1, 0.4, 0.5), contact(2, 0.5, 0.5), contact(4, 0.6, 0.5)]
        )

        #expect(session.update(with: replaced) == .cancelled(.extractionFailed(.identityChanged)))
        #expect(session.update(with: replaced) == .lockedUntilRelease)
        #expect(
            session.update(with: try frame(sequence: 3, timestamp: 0.2, contacts: []))
                == .lockedUntilRelease
        )
        #expect(session.state == .cancelled)
    }

    @Test("The disabled compatibility adapter preserves every fixed recognizer event")
    func compatibilityAdapter() {
        var fixed = MultifingerGestureRecognizer()
        var adapter = GestureEngineCompatibilityAdapter()
        let frames: [(TimeInterval, [TouchSample])] = [
            (0, samples(x: 0.4)),
            (0.05, samples(x: 0.42)),
            (0.10, samples(x: 0.45)),
            (0.15, []),
        ]

        for (timestamp, points) in frames {
            let adapted = adapter.process(points: points, timestamp: timestamp)
            let established = fixed.process(points: points, timestamp: timestamp)
            #expect(eventsAreEquivalent(adapted, established))
        }
    }

    private func frame(
        sequence: UInt64,
        timestamp: TimeInterval = 0,
        contacts: [GestureFrameContact]
    ) throws -> GestureFrame {
        try GestureFrame(sequence: sequence, timestamp: timestamp, contacts: contacts)
    }

    private func contact(
        _ identifier: Int32,
        _ x: Double,
        _ y: Double
    ) -> GestureFrameContact {
        GestureFrameContact(
            identifier: identifier,
            position: NormalizedPoint(x: x, y: y)
        )
    }

    private func samples(x: Double) -> [TouchSample] {
        (0..<4).map { index in
            TouchSample(
                identifier: Int32(index + 1),
                x: x + Double(index) * 0.02,
                y: 0.5
            )
        }
    }

    private func eventsAreEquivalent(
        _ lhs: [GestureRecognitionEvent],
        _ rhs: [GestureRecognitionEvent]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { left, right in
            switch (left, right) {
            case let (.horizontalBegan(lx, ly), .horizontalBegan(rx, ry)),
                let (.horizontalChanged(lx, ly), .horizontalChanged(rx, ry)),
                let (.horizontalEnded(lx, ly), .horizontalEnded(rx, ry)):
                abs(lx - rx) < 0.000_000_001 && abs(ly - ry) < 0.000_000_001
            default: left == right
            }
        }
    }
}

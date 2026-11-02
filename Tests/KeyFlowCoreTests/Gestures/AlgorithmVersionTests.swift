import Foundation
import KeyFlowCore
import Testing

@Suite("Custom gesture algorithm version")
struct AlgorithmVersionTests {
    @Test("Qualifications from the previous recognition algorithm stop compiling")
    func previousAlgorithmQualificationIsRejected() {
        let current = definition(algorithmVersion: CustomGestureQualification.currentAlgorithmVersion)
        let previous = definition(algorithmVersion: 1)

        let result = CustomGestureCompiler.compile([current, previous], generation: 1)

        #expect(CustomGestureQualification.currentAlgorithmVersion == 2)
        #expect(result.snapshot.gestures.map(\.id) == [current.id])
        #expect(result.rejections[previous.id] == .qualificationVersionMismatch)
    }

    private func definition(algorithmVersion: Int) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: "Four-Finger Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right,
                        activationDistance: 0.06,
                        minimumDirectionalAlignment: 0.88
                    ),
                    initialZone: .center,
                    maximumDuration: 1.5
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(
                state: .qualified,
                algorithmVersion: algorithmVersion,
                testedSampleCount: 6,
                qualifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
            ),
            revision: 3
        )
    }
}

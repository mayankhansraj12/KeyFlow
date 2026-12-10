import AppKit
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@Suite("Gesture feature presentation")
struct GestureFeaturePresentationTests {
    @Test("Every fixed feature has a distinct description and a symbol that exists on macOS 15")
    func featuresAreDescribed() {
        let features = GestureFeature.allCases
        #expect(Set(features.map(GestureFeaturePresentation.detail(for:))).count == features.count)
        for feature in features {
            let symbol = GestureFeaturePresentation.systemImage(for: feature)
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test("A zero response delay reads as None and speeds use two decimals")
    func labels() {
        #expect(GestureFeaturePresentation.responseDelayLabel(milliseconds: 0) == "None")
        #expect(GestureFeaturePresentation.responseDelayLabel(milliseconds: 120) == "120 ms")
        #expect(GestureFeaturePresentation.speedLabel(1.25) == "1.25×")
        #expect(GestureFeaturePresentation.conflictMessage.contains("Choose a different one"))
    }
}

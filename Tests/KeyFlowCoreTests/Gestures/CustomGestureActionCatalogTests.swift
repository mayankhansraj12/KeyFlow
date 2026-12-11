import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Custom gesture action compatibility")
struct CustomGestureActionCatalogTests {
    @Test("Discrete and staged gestures expose the action library in menu order")
    func discreteCatalog() {
        let expected: [ActionKind] = [
            .launchApplication,
            .openFile,
            .openLink,
            .sendKeystroke,
            .insertText,
            .windowLayout,
            .playPause,
            .mediaControl,
            .toggleMute,
            .volumeUp,
            .volumeDown,
            .systemControl,
            .captureScreenshot,
            .captureSelectionScreenshot,
            .runShortcut,
            .runSequence,
        ]

        #expect(CustomGestureActionCatalog.compatibleActions(for: .discrete) == expected)
        #expect(CustomGestureActionCatalog.compatibleActions(for: .staged) == expected)
        #expect(!expected.contains(.openURL))
        #expect(!expected.contains(.typeText))
        #expect(!expected.contains(.windowSwitcher))
    }

    @Test("Action validation rejects unsafe, incompatible, and incomplete assignments")
    func actionValidation() {
        #expect(
            CustomGestureActionCatalog.validate(
                ActionDefinition(kind: .openURL, value: "https://example.com"),
                activation: .discrete
            ) == .unsupportedAction(.openURL)
        )
        #expect(
            CustomGestureActionCatalog.validate(
                ActionDefinition(kind: .windowSwitcher, value: ""),
                activation: .discrete
            ) == .incompatibleActivation(action: .windowSwitcher, activation: .discrete)
        )
        #expect(
            CustomGestureActionCatalog.validate(
                ActionDefinition(kind: .launchApplication, value: "  "),
                activation: .staged
            ) == .missingApplication
        )
        #expect(
            CustomGestureActionCatalog.validate(
                ActionDefinition(kind: .toggleMute, value: ""),
                activation: .staged
            ) == nil
        )
        #expect(
            CustomGestureActionCatalog.compatibleActions(for: .continuousOneAxis)
                == [.volumeUp, .volumeDown]
        )
        #expect(
            CustomGestureActionCatalog.compatibleActions(for: .continuousTwoAxis)
                == [.windowSwitcher]
        )
    }
}

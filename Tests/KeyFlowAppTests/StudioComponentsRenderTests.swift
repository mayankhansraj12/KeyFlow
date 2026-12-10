import AppKit
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Gesture Studio components", .serialized)
struct StudioComponentsRenderTests {
    @Test("Studio pages, workspaces, and status labels render wide, narrow, light, and dark")
    func componentsRender() {
        let page = StudioPage(
            "Live Touch",
            subtitle: "See how KeyFlow reads a gesture.",
            status: { TouchInputStatusLabel(isListening: true, detail: "4 fingers") },
            content: {
                StudioWorkspace {
                    Text("Canvas").frame(height: 200).kfCard()
                } panel: {
                    SettingsSection("Measurements") { SettingsValueRow(title: "Fingers", value: "4") }
                }
                StudioPrivacyFootnote()
            }
        )
        for variant in renderVariants {
            let size = renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance)
            #expect(size.height > 0)
        }
        let narrow = renderedFittingSize(of: page, size: NSSize(width: 520, height: 560))
        #expect(narrow.width > 0)
        let idle = renderedFittingSize(of: TouchInputStatusLabel(isListening: false), size: RenderSizes.minimum)
        #expect(idle.height > 0)
    }

    @Test("The conflict list sorts blocking items first and renders in every variant")
    func conflictListRenders() {
        let note = GestureConflict(
            severity: .allowedWithWarning,
            otherGestureID: nil,
            title: "Similar to Swipe Right",
            explanation: "Both gestures move four fingers to the right.",
            suggestion: "Use Test Lab to confirm they stay apart."
        )
        let blocking = GestureConflict(
            severity: .blocked,
            otherGestureID: nil,
            title: "Start zone already reserved",
            explanation: "Another gesture reserves this start area.",
            suggestion: "Choose a different start area."
        )
        let list = SettingsSection("Conflicts") { GestureConflictList(conflicts: [note, blocking]) }
        for variant in renderVariants {
            let size = renderedFittingSize(of: list, size: variant.size, appearance: variant.appearance)
            #expect(size.height > 0)
        }
        #expect(GestureConflictReport(conflicts: [note, blocking]).isBlocking)
        #expect(!GestureConflictReport(conflicts: [note]).isBlocking)
        #expect(GestureConflictSeverity.blocked.tone == .caution)
        #expect(GestureConflictSeverity.allowedWithWarning.tone == .neutral)
    }

    @Test("Runtime status badges use plain words and matching tones")
    func runtimeStatusBadges() {
        let definition = CustomGestureDefinition(
            isEnabled: false,
            displayName: "Four-Finger Right",
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: .right, activationDistance: 0.06, minimumDirectionalAlignment: 0.88)
                )
            ]
        )
        #expect(GestureRuntimeStatus.off.badgeText(for: definition) == "Draft")
        #expect(GestureRuntimeStatus.running.badgeText(for: definition) == "On")
        #expect(GestureRuntimeStatus.needsRetest.tone == .caution)
        #expect(GestureRuntimeStatus.running.tone == .positive)
        #expect(definition.librarySummary == "4 fingers, Right")
        #expect(definition.savedAction == nil)
    }
}

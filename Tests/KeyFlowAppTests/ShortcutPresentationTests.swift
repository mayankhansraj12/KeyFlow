import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Shortcut presentation")
struct ShortcutPresentationTests {
    private func shortcut(
        keyCode: UInt16? = 1,
        modifiers: ModifierKeys = [.control, .option],
        application: String = "com.apple.Safari",
        isEnabled: Bool = true
    ) -> Mapping {
        var mapping = Mapping.newMapping()
        mapping.trigger.keyCode = keyCode
        mapping.trigger.modifiers = modifiers
        mapping.action.value = application
        mapping.isEnabled = isEnabled
        return mapping
    }

    @Test("A shortcut without an app or keys is still being set up, not an error")
    func incompleteIsNeutral() {
        let new = Mapping.newMapping()
        #expect(ShortcutPresentation.status(for: new, hasConflict: false) == .incomplete)
        #expect(ShortcutPresentation.status(for: shortcut(application: ""), hasConflict: true) == .incomplete)
        #expect(ShortcutStatus.incomplete.tone == .neutral)
        #expect(ShortcutStatus.incomplete.badgeText == "Set Up")
        #expect(ShortcutPresentation.shortcutText(for: new) == nil)
    }

    @Test("Complete shortcuts report on, off, conflict, or the validation problem")
    func completeStatuses() {
        #expect(ShortcutPresentation.status(for: shortcut(), hasConflict: false) == .on)
        #expect(ShortcutPresentation.status(for: shortcut(isEnabled: false), hasConflict: false) == .off)
        #expect(ShortcutPresentation.status(for: shortcut(), hasConflict: true) == .conflict)
        let noModifier = ShortcutPresentation.status(for: shortcut(modifiers: []), hasConflict: false)
        guard case let .invalid(reason) = noModifier else {
            Issue.record("A plain letter shortcut must be invalid")
            return
        }
        #expect(reason.contains("⌘"))
        #expect(noModifier.tone == .caution)
    }

    @Test("Open Now is available only for valid shortcuts without a conflict")
    func openNowAvailability() {
        #expect(ShortcutPresentation.canOpenNow(shortcut(), hasConflict: false))
        #expect(!ShortcutPresentation.canOpenNow(shortcut(), hasConflict: true))
        #expect(!ShortcutPresentation.canOpenNow(Mapping.newMapping(), hasConflict: false))
    }

    @Test("Every status has a badge, and only problems carry a message")
    func statusCopy() {
        let statuses: [ShortcutStatus] = [.incomplete, .conflict, .invalid("Fix it."), .off, .on]
        #expect(Set(statuses.map(\.badgeText)).count == statuses.count)
        #expect(ShortcutStatus.on.message == nil)
        #expect(ShortcutStatus.off.message == nil)
        #expect(ShortcutStatus.invalid("Fix it.").message == "Fix it.")
        #expect(ShortcutStatus.conflict.message == "Another shortcut that is turned on uses the same keys.")
    }
}

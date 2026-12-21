import AppKit
import Testing

@testable import KeyFlowApp

@Suite("Main window sections")
struct MainSectionTests {
    @Test("Sections have unique identifiers, titles, and symbols that exist on macOS 15")
    func sectionsAreDistinct() {
        let sections = MainSection.allCases
        #expect(Set(sections.map(\.id)).count == sections.count)
        #expect(Set(sections.map(\.title)).count == sections.count)
        for section in sections {
            #expect(
                NSImage(systemSymbolName: section.systemImage, accessibilityDescription: nil) != nil,
                "\(section.systemImage)"
            )
        }
    }

    @Test("Sidebar groups list every section once, in order")
    func groupsCoverEverySection() {
        let grouped = MainSection.Group.allCases.flatMap(MainSection.sections(in:))
        #expect(Set(grouped) == Set(MainSection.allCases))
        #expect(grouped.count == MainSection.allCases.count)
        #expect(MainSection.sections(in: .none) == [.overview])
        #expect(MainSection.sections(in: .keyboard) == [.shortcuts, .hyperKey, .windowLayouts, .sequences])
    }

    @Test("Only the first nine pages get ⌘1–⌘9")
    func keyboardShortcuts() {
        #expect(MainSection.overview.keyboardShortcutDigit == "1")
        #expect(MainSection.customGestures.keyboardShortcutDigit == "9")
        #expect(MainSection.permissions.keyboardShortcutDigit == nil)
        #expect(MainSection.activity.keyboardShortcutDigit == nil)
        #expect(MainSection.about.keyboardShortcutDigit == nil)
    }

    @Test("Configuration editors are unavailable while the configuration is read-only")
    func readOnlyPages() {
        let locked = MainSection.allCases.filter(\.requiresEditableConfiguration)
        #expect(locked == [.shortcuts, .hyperKey, .windowLayouts, .sequences, .gestures, .soundBar, .windowSwitcher])
    }

    @MainActor
    @Test("The navigator starts on Overview and the default navigate action does nothing")
    func navigation() {
        let navigator = MainWindowNavigator()
        #expect(navigator.selection == .overview)
        navigator.show(.updates)
        #expect(navigator.selection == .updates)
        KeyFlowNavigateAction.none(.permissions)
        #expect(navigator.selection == .updates)
    }
}

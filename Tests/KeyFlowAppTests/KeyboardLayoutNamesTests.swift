import Carbon.HIToolbox
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Key names from the keyboard layout")
struct KeyboardLayoutNamesTests {
    @MainActor
    private final class FakeLayout {
        var characters: [UInt16: String] = [0: "Q"]
        var reads = 0

        func read() -> [UInt16: String] {
            reads += 1
            return characters
        }
    }

    @Test("Names are US until started, then follow the layout as it changes")
    func followsLayout() {
        let layout = FakeLayout()
        let names = KeyboardLayoutNames(read: layout.read)
        let center = NotificationCenter()
        #expect(names.name(for: 0) == "A")
        #expect(layout.reads == 0)
        names.start(center: center)
        names.start(center: center)
        #expect(names.name(for: 0) == "Q")
        #expect(layout.reads == 1)
        layout.characters = [0: "Ф"]
        center.post(name: SystemKeyboardLayout.changeNotification, object: nil)
        #expect(names.name(for: 0) == "Ф")
        #expect(layout.reads == 2)
        layout.characters = [:]
        names.refresh()
        #expect(names.name(for: 0) == "A")
    }

    @Test("macOS's own French, German, and US layouts give the characters printed on their keys")
    func systemLayouts() throws {
        let expected: [(String, [UInt16: String])] = [
            ("com.apple.keylayout.French", [0: "Q", 12: "A", 6: "W", 18: "&", 19: "É", 40: "K"]),
            ("com.apple.keylayout.German", [6: "Y", 16: "Z", 27: "ß", 41: "Ö", 18: "1"]),
            ("com.apple.keylayout.US", [0: "A", 12: "Q", 27: "-", 41: ";", 18: "1"]),
        ]
        for (identifier, characters) in expected {
            let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
            let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
            let layout = SystemKeyboardLayout.characters(of: try #require(sources?.first))
            for (keyCode, character) in characters {
                #expect(layout[keyCode] == character, "\(identifier), key \(keyCode)")
            }
            #expect(Set(layout.keys).isSubset(of: KeyCodeNames.layoutDependentKeyCodes))
        }
    }

    @Test("The current layout can be read, and only for keys that depend on it")
    func currentLayout() {
        let current = SystemKeyboardLayout.characters()
        #expect(Set(current.keys).isSubset(of: KeyCodeNames.layoutDependentKeyCodes))
        #expect(current.values.allSatisfy { KeyCodeNames.displayCharacter($0) == $0 })
    }
}

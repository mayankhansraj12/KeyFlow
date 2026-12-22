import Foundation

/// What keys are called. Keys that type a character take their name from the
/// user's layout when the app provides it; the rest have fixed names.
public enum KeyCodeNames {
    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 10: "§", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`",
        51: "⌫", 53: "Esc", 96: "F5", 97: "F6", 98: "F7", 99: "F3",
        100: "F8", 101: "F9", 103: "F11", 109: "F10", 111: "F12", 118: "F4",
        120: "F2", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑",
        64: "F17", 79: "F18", 80: "F19", 90: "F20", 105: "F13", 106: "F16", 107: "F14", 113: "F15",
        93: "¥", 94: "_",
        115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
        65: "Keypad .", 67: "Keypad *", 69: "Keypad +", 71: "Clear", 75: "Keypad /", 76: "⌤",
        78: "Keypad -", 81: "Keypad =", 82: "Keypad 0", 83: "Keypad 1", 84: "Keypad 2", 85: "Keypad 3",
        86: "Keypad 4", 87: "Keypad 5", 88: "Keypad 6", 89: "Keypad 7", 91: "Keypad 8", 92: "Keypad 9",
    ]

    /// Keys whose character depends on the keyboard layout: letters, digits,
    /// punctuation, and the extra keys of ISO and JIS keyboards.
    public static let layoutDependentKeyCodes: Set<UInt16> =
        Set(0...50).subtracting([36, 48, 49]).union([93, 94])

    /// The key's name on the US layout.
    public static func name(for keyCode: UInt16) -> String {
        names[keyCode] ?? "Key \(keyCode)"
    }

    /// The key's name on a layout given as the character of each printable key.
    /// Keys the layout doesn't describe keep their US name.
    public static func name(for keyCode: UInt16, layout: [UInt16: String]) -> String {
        guard layoutDependentKeyCodes.contains(keyCode), let character = layout[keyCode] else {
            return name(for: keyCode)
        }
        return character
    }

    /// A key's character as printed on the key, or nil when it shows nothing.
    /// Letters are uppercase unless that changes their length, as for ß.
    public static func displayCharacter(_ character: String) -> String? {
        let hidden = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard !character.isEmpty, character.unicodeScalars.allSatisfy({ !hidden.contains($0) }) else { return nil }
        let uppercase = character.uppercased()
        return uppercase.count == character.count ? uppercase : character
    }
}

import Carbon.HIToolbox
import Foundation
import KeyFlowCore
import Observation

/// What the keys are called on the keyboard layout in use, for display only:
/// shortcuts are stored and matched by key code, so changing the layout never
/// changes which physical key runs one.
///
/// Views that show a key name read it from here and redraw when the layout
/// changes. Until `start()` runs, names are those of the US layout.
@MainActor
@Observable
final class KeyboardLayoutNames {
    static let shared = KeyboardLayoutNames()

    private(set) var characters: [UInt16: String] = [:]
    @ObservationIgnored private let read: @MainActor () -> [UInt16: String]
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(read: @escaping @MainActor () -> [UInt16: String] = SystemKeyboardLayout.characters) {
        self.read = read
    }

    /// Reads the current layout and follows changes to it.
    func start(center: NotificationCenter = DistributedNotificationCenter.default()) {
        guard observer == nil else { return }
        refresh()
        observer = center.addObserver(
            forName: SystemKeyboardLayout.changeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let current = read()
        if current != characters { characters = current }
    }

    func name(for keyCode: UInt16) -> String {
        KeyCodeNames.name(for: keyCode, layout: characters)
    }
}

/// Reads key names from macOS. Text Input Sources must be used on the main
/// thread; elsewhere they can crash.
@MainActor
enum SystemKeyboardLayout {
    static let changeNotification = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

    /// The unmodified character on each printable key. While an input method
    /// or a layout without Latin letters is active, macOS answers with the last
    /// Latin layout used, which is also what its own shortcuts show. Empty when
    /// the layout can't be read.
    static func characters() -> [UInt16: String] {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else {
            return [:]
        }
        return characters(of: source)
    }

    static func characters(of source: TISInputSource) -> [UInt16: String] {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return [:] }
            let keyboardType = UInt32(LMGetKbdType())
            var characters: [UInt16: String] = [:]
            for keyCode in KeyCodeNames.layoutDependentKeyCodes {
                characters[keyCode] = character(for: keyCode, layout: layout, keyboardType: keyboardType)
            }
            return characters
        }
    }

    private static func character(
        for keyCode: UInt16,
        layout: UnsafePointer<UCKeyboardLayout>,
        keyboardType: UInt32
    ) -> String? {
        var deadKeyState: UInt32 = 0
        var units = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDisplay), 0, keyboardType,
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, units.count, &length, &units)
        guard status == noErr, length > 0 else { return nil }
        return KeyCodeNames.displayCharacter(String(decoding: units.prefix(length), as: UTF16.self))
    }
}

@MainActor
extension TriggerDefinition {
    /// The trigger as shown to the user, with key names from their layout.
    var localizedName: String { displayName(keyName: KeyboardLayoutNames.shared.name(for:)) }
}

@MainActor
extension KeyStroke {
    /// The keys as shown to the user, with key names from their layout.
    var localizedName: String { displayName(keyName: KeyboardLayoutNames.shared.name(for:)) }
}

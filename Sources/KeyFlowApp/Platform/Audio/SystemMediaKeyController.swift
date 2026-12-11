import AppKit
import CoreGraphics
import IOKit
import KeyFlowCore

@MainActor
protocol MediaKeyControlling: AnyObject {
    func pressPlayPause() -> Bool
    func press(_ command: MediaCommand) -> Bool
}

extension MediaKeyControlling {
    func press(_: MediaCommand) -> Bool { false }
}

@MainActor
final class SystemMediaKeyController: MediaKeyControlling {
    enum Key {
        case playPause
        case next
        case previous
        case brightnessUp
        case brightnessDown

        var nxKeyType: Int32 {
            switch self {
            case .playPause: Int32(NX_KEYTYPE_PLAY)
            case .next: Int32(NX_KEYTYPE_NEXT)
            case .previous: Int32(NX_KEYTYPE_PREVIOUS)
            case .brightnessUp: Int32(NX_KEYTYPE_BRIGHTNESS_UP)
            case .brightnessDown: Int32(NX_KEYTYPE_BRIGHTNESS_DOWN)
            }
        }
    }

    func pressPlayPause() -> Bool {
        press(key: .playPause)
    }

    func press(_ command: MediaCommand) -> Bool {
        switch command {
        case .nextTrack: press(key: .next)
        case .previousTrack: press(key: .previous)
        case .brightnessUp: press(key: .brightnessUp)
        case .brightnessDown: press(key: .brightnessDown)
        }
    }

    private func press(key: Key) -> Bool {
        guard post(key, isDown: true) else { return false }
        return post(key, isDown: false)
    }

    private func post(_ key: Key, isDown: Bool) -> Bool {
        let state = isDown ? 0xA : 0xB
        let modifierFlags = NSEvent.ModifierFlags(rawValue: UInt(state << 8))
        let data1 = Int((key.nxKeyType << 16) | Int32(state << 8))
        guard
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: modifierFlags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ),
            let cgEvent = event.cgEvent
        else { return false }
        cgEvent.post(tap: CGEventTapLocation.cghidEventTap)
        return true
    }
}

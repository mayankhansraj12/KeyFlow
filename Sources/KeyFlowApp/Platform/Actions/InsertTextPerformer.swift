import Carbon.HIToolbox
import CoreGraphics
import Foundation
import KeyFlowCore

/// Types text as Unicode key events: never through the clipboard, and never
/// while Secure Input is on.
@MainActor
protocol TextInserting: AnyObject {
    func insert(_ text: String) async throws
}

enum InsertTextError: LocalizedError, Equatable {
    case secureInput
    case eventCreationFailed

    var errorDescription: String? {
        switch self {
        case .secureInput: "Text can't be inserted while another app's Secure Input is on."
        case .eventCreationFailed: "macOS could not create the typing events."
        }
    }
}

@MainActor
final class SystemTextInserter: TextInserting {
    static let chunkInterval: Duration = .milliseconds(8)

    private let syntheticMarker: Int64
    private let isSecureInputOn: () -> Bool

    init(syntheticMarker: Int64, isSecureInputOn: @escaping () -> Bool = { IsSecureEventInputEnabled() }) {
        self.syntheticMarker = syntheticMarker
        self.isSecureInputOn = isSecureInputOn
    }

    func insert(_ text: String) async throws {
        for chunk in InsertTextChunker.chunks(of: text) {
            try Task.checkCancellation()
            guard !isSecureInputOn() else { throw InsertTextError.secureInput }
            try post(chunk)
            try await Task.sleep(for: Self.chunkInterval)
        }
    }

    private func post(_ chunk: String) throws {
        let units = Array(chunk.utf16)
        guard let source = CGEventSource(stateID: .privateState),
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else { throw InsertTextError.eventCreationFailed }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
            units.withUnsafeBufferPointer { buffer in
                event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            }
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}

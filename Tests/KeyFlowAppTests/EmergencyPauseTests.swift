import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

private final class PauseSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func fire() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

@MainActor
@Suite("Emergency pause", .serialized)
struct EmergencyPauseTests {
    private func escape(down: Bool) throws -> CGEvent {
        try #require(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down))
    }

    @Test("Five Escapes through the tap signal once when enabled, and never when disabled")
    func tapSignals() async throws {
        let engine = KeyboardEngine(
            syntheticMarker: 9_810, onMatch: { _ in }, onStatus: { _ in }, onGestureClick: { _, _ in false })
        let signal = PauseSignal()
        engine.setEmergencyPauseHandler { signal.fire() }
        engine.update(snapshot: RuntimeSnapshot(configuration: .init()))
        for _ in 0..<5 {
            #expect(engine.handle(type: .keyDown, event: try escape(down: true)) != nil)
            #expect(engine.handle(type: .keyUp, event: try escape(down: false)) != nil)
        }
        let deadline = ContinuousClock.now + .seconds(10)
        while signal.value == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(signal.value == 1)

        var preferences = ApplicationPreferences.default
        preferences.emergencyPauseEnabled = false
        engine.update(snapshot: RuntimeSnapshot(configuration: .init(applicationPreferences: preferences)))
        for _ in 0..<5 { _ = engine.handle(type: .keyDown, event: try escape(down: true)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(signal.value == 1)
    }

    @Test("The model pauses, records it in Activity, and honours the setting")
    func modelPauses() async {
        let model = await makeRenderModel()
        #expect(model.applicationPreferences.emergencyPauseEnabled)
        model.handleEmergencyPause()
        #expect(model.isPaused)
        #expect(model.activities.first?.mappingName == AppModel.emergencyPauseActivityTitle)

        model.setPaused(false)
        model.setEmergencyPauseEnabled(false)
        #expect(!model.applicationPreferences.emergencyPauseEnabled)
        model.handleEmergencyPause()
        #expect(!model.isPaused)
        model.installEmergencyPause()
    }

    @Test("Older preferences decode with the emergency pause on")
    func decodingDefault() throws {
        let decoded = try JSONDecoder().decode(
            ApplicationPreferences.self, from: Data(#"{"hideFromDock":false,"menuBarIconStyle":"touch"}"#.utf8))
        #expect(decoded.emergencyPauseEnabled)
        let round = try JSONDecoder().decode(
            ApplicationPreferences.self,
            from: JSONEncoder().encode(ApplicationPreferences(emergencyPauseEnabled: false)))
        #expect(!round.emergencyPauseEnabled)
    }
}

import CoreGraphics
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

private final class ScriptedSecureInputProbe: SecureInputProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set(_ isOn: Bool) { lock.withLock { value = isOn } }
    func isSecureInputEnabled() -> Bool { lock.withLock { value } }
}

@MainActor
@Suite("Secure Input monitor", .serialized)
struct SecureInputMonitorTests {
    @Test("Each time Secure Input turns on the monitor publishes it and resets once")
    func risingEdgeResetsOnce() {
        let probe = ScriptedSecureInputProbe()
        let monitor = SecureInputMonitor(probe: probe, interval: .seconds(60))
        var resets = 0
        monitor.onActivated = { resets += 1 }

        monitor.poll()
        #expect(!monitor.isSecureInputOn)
        probe.set(true)
        monitor.poll()
        monitor.poll()
        #expect(monitor.isSecureInputOn)
        #expect(resets == 1)
        probe.set(false)
        monitor.poll()
        #expect(!monitor.isSecureInputOn)
        probe.set(true)
        monitor.poll()
        #expect(resets == 2)
    }

    @Test("Starting checks immediately, and stopping clears the published state")
    func startAndStop() {
        let probe = ScriptedSecureInputProbe()
        probe.set(true)
        let monitor = SecureInputMonitor(probe: probe, interval: .seconds(60))
        monitor.start()
        #expect(monitor.isRunning)
        #expect(monitor.isSecureInputOn)
        monitor.start()
        monitor.stop()
        #expect(!monitor.isRunning)
        #expect(!monitor.isSecureInputOn)
    }

    @Test("The monitor keeps polling on its interval")
    func pollsOnInterval() async {
        let probe = ScriptedSecureInputProbe()
        let monitor = SecureInputMonitor(probe: probe, interval: .milliseconds(20))
        monitor.start()
        probe.set(true)
        let deadline = ContinuousClock.now + .seconds(10)
        while !monitor.isSecureInputOn, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.isSecureInputOn)
        monitor.stop()
    }

    @Test("Resetting transient input lets the release of a swallowed chord reach the app")
    func runtimeResetReleasesChord() throws {
        let runtime = AppRuntimeController(syntheticMarker: 9_705)
        let mapping = Mapping(
            name: "Open Safari",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari")
        )
        runtime.keyboardEngine.update(snapshot: RuntimeSnapshot(configuration: .init(mappings: [mapping])))
        let down = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 40, keyDown: true))
        down.flags = [.maskCommand, .maskAlternate]
        let up = try #require(CGEvent(keyboardEventSource: nil, virtualKey: 40, keyDown: false))
        #expect(runtime.keyboardEngine.handle(type: .keyDown, event: down) == nil)
        runtime.resetTransientInput()
        #expect(runtime.keyboardEngine.handle(type: .keyUp, event: up) != nil)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Secure Input rendering", .serialized)
struct SecureInputRenderTests {
    @Test("The Overview banner and General row render on and off, and Overview renders with a monitor")
    func statusViewsRender() async {
        let probe = ScriptedSecureInputProbe()
        let monitor = SecureInputMonitor(probe: probe, interval: .seconds(60))
        let off = renderedFittingSize(of: SecureInputStatusRow(monitor: monitor), size: RenderSizes.minimum)
        #expect(off.height > 0)
        probe.set(true)
        monitor.poll()
        for variant in renderVariants {
            let banner = renderedFittingSize(
                of: SecureInputBanner(monitor: monitor),
                size: variant.size,
                appearance: variant.appearance
            )
            #expect(banner.height > 0)
        }
        let model = await makeRenderModel()
        let overview = OverviewView()
            .environmentObject(model)
            .environmentObject(SoftwareUpdateController.unavailable("Not used in tests."))
            .environment(\.secureInputMonitor, monitor)
        #expect(renderedFittingSize(of: overview, size: RenderSizes.production).height > 0)
    }
}

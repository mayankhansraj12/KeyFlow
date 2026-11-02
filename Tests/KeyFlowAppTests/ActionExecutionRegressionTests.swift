import AppKit
import Foundation
import KeyFlowCore
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Action execution regressions")
struct ActionExecutionRegressionTests {
    private func makeExecutor(
        audio: any AudioControlling,
        hud: ActionAreaVolumeHUD,
        screenshots: ActionAreaScreenshotSystem? = nil
    ) -> ActionExecutor {
        let system =
            screenshots
            ?? ActionAreaScreenshotSystem(
                configuration: SystemScreenshotSettings.configuration(location: "/nonexistent-keyflow-tests")
            )
        return ActionExecutor(
            syntheticMarker: 42,
            audioController: audio,
            mediaKeyController: ActionAreaMediaKeys(),
            volumeHUD: hud,
            screenshots: ScreenshotActionExecutor(system: system)
        )
    }

    @Test("KB-15: retired and continuous-only kinds throw a clear unsupported-action error")
    func retiredKindsAreUnsupported() async {
        let hardware = ActionAreaAudioHardware(volume: 0.5, isMuted: false)
        let hud = ActionAreaVolumeHUD()
        let executor = makeExecutor(audio: SystemAudioController(hardware: hardware), hud: hud)
        let retired: [ActionDefinition] = [
            .init(kind: .openURL, value: "https://example.com"),
            .init(kind: .typeText, value: "hello"),
            .init(kind: .volumeUp, value: ""),
            .init(kind: .volumeDown, value: ""),
        ]

        for action in retired {
            await #expect(throws: ActionExecutionError.unsupportedAction(action.kind)) {
                try await executor.execute(action)
            }
        }

        #expect(hardware.volumeWrites.isEmpty)
        #expect(hud.levels.isEmpty)
        #expect(ActionExecutionError.unsupportedAction(.typeText).errorDescription?.contains("Type Text") == true)
    }

    @Test("KB-15: legacy action kinds still decode from stored configurations")
    func retiredKindsStayDecodable() throws {
        let json = Data(#"[{"kind":"openURL","value":"https://example.com"},{"kind":"typeText","value":"hi"}]"#.utf8)
        let actions = try JSONDecoder().decode([ActionDefinition].self, from: json)

        #expect(actions.map(\.kind) == [.openURL, .typeText])
    }

    @Test("KB-13: lowering the volume while muted keeps showing the muted state")
    func volumeDownWhileMutedShowsMuted() throws {
        let hardware = ActionAreaAudioHardware(volume: 0.5, isMuted: true)
        let hud = ActionAreaVolumeHUD()
        let executor = makeExecutor(audio: SystemAudioController(hardware: hardware), hud: hud)

        try executor.executeContinuousVolume(.init(kind: .volumeDown, value: ""), stepCount: 1, stepPercentage: 2)
        #expect(hud.levels == [0])
        #expect(hardware.isMuted == true)
        #expect(hardware.muteWrites.isEmpty)
        #expect(abs(hardware.volume - 0.48) < 0.0001)

        try executor.executeContinuousVolume(.init(kind: .volumeUp, value: ""), stepCount: 1, stepPercentage: 2)
        #expect(hardware.muteWrites == [false])
        #expect(abs((hud.levels.last ?? 0) - 0.5) < 0.0001)
    }

    @Test("KB-13: HUD layer colours are re-resolved when the effective appearance changes")
    func hudColorsFollowAppearance() throws {
        let view = SystemVolumeHUDView(frame: NSRect(origin: .zero, size: SystemVolumeHUDLayout.preferredSize))
        view.applyAppearance(.default)

        view.appearance = NSAppearance(named: .aqua)
        let light = view.resolvedLayerColors
        view.appearance = NSAppearance(named: .darkAqua)
        let dark = view.resolvedLayerColors

        let lightTint = try #require(light.tint)
        let darkTint = try #require(dark.tint)
        let lightTrack = try #require(light.track)
        let darkTrack = try #require(dark.track)
        #expect(lightTint != darkTint)
        #expect(lightTrack != darkTrack)
        #expect(luminance(lightTint) > luminance(darkTint))
    }

    private func luminance(_ color: CGColor) -> CGFloat {
        guard
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let components = color.converted(to: space, intent: .defaultIntent, options: nil)?.components,
            components.count >= 3
        else { return color.components?.first ?? 0 }
        return 0.2126 * components[0] + 0.7152 * components[1] + 0.0722 * components[2]
    }
}

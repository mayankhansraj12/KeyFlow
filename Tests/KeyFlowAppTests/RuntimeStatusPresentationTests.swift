import AppKit
import Testing

@testable import KeyFlowApp

@Suite("Runtime status presentation")
struct RuntimeStatusPresentationTests {
    private func status(
        configuration: ConfigurationStatus = .ready,
        paused: Bool = false,
        recording: Bool = false,
        engine: KeyboardEngineStatus = .running,
        trackpad: MultitouchProviderStatus = .running
    ) -> RuntimeStatusPresentation {
        RuntimeStatusPresentation(
            .init(
                configurationStatus: configuration,
                isPaused: paused,
                isRecording: recording,
                engineStatus: engine,
                multitouchStatus: trackpad
            )
        )
    }

    @Test("A healthy runtime is active and positive")
    func active() {
        let active = status()
        #expect(active.kind == .active)
        #expect(active.tone == .positive)
        #expect(active.shortTitle == "Active")
        #expect(active.canTogglePause)
    }

    @Test("States are checked in priority order")
    func priority() {
        #expect(status(configuration: .loading, paused: true).kind == .loading)
        #expect(status(configuration: .readOnly(.changedByAnotherProcess), paused: true).kind == .readOnly)
        #expect(status(paused: true, recording: true).kind == .paused)
        #expect(status(recording: true, engine: .failed("x")).kind == .recordingShortcut)
        #expect(status(engine: .permissionRequired("Accessibility")).kind == .permissionRequired("Accessibility"))
        #expect(status(engine: .failed("Tap rejected.")).kind == .keyboardFailed("Tap rejected."))
        #expect(status(engine: .starting).kind == .starting)
        #expect(status(engine: .stopped).kind == .starting)
    }

    @Test("A missing trackpad keeps KeyFlow active with a caution")
    func trackpadUnavailable() {
        let noTrackpad = status(trackpad: .unavailable(.defaultDeviceUnavailable))
        #expect(
            noTrackpad.kind
                == .activeWithoutTrackpad(MultitouchProviderIssue.defaultDeviceUnavailable.userFacingDescription))
        #expect(noTrackpad.tone == .caution)
        #expect(noTrackpad.shortTitle == "Active")
        #expect(status(trackpad: .starting).kind == .active)
    }

    @Test("Every state has a title and detail; pause applies only when it can")
    func copy() {
        let all = [
            status(configuration: .loading), status(configuration: .readOnly(.changedByAnotherProcess)),
            status(paused: true), status(recording: true), status(engine: .permissionRequired("Accessibility")),
            status(engine: .failed("Tap rejected.")), status(engine: .starting),
            status(trackpad: .failed(.startFailed)), status(),
        ]
        for state in all {
            #expect(!state.title.isEmpty)
            #expect(!state.detail.isEmpty)
            #expect(!state.shortTitle.isEmpty)
        }
        #expect(status(paused: true).title == "KeyFlow is paused")
        #expect(!status(recording: true).canTogglePause)
        #expect(!status(configuration: .loading).canTogglePause)
        #expect(status(paused: true).canTogglePause)
    }

    @Test("The menu status line uses Title Case and the paused icon exists on macOS 15")
    func menuTitles() {
        #expect(status().menuTitle == "KeyFlow Is Active")
        #expect(status(trackpad: .unavailable(.defaultDeviceUnavailable)).menuTitle == "KeyFlow Is Active")
        #expect(status(paused: true).menuTitle == "KeyFlow Is Paused")
        #expect(status(recording: true).menuTitle == "Paused While Recording a Shortcut")
        #expect(status(engine: .permissionRequired("Accessibility")).menuTitle == "Needs Accessibility Permission")
        #expect(status(engine: .failed("x")).menuTitle == "Shortcuts Unavailable")
        #expect(status(configuration: .readOnly(.changedByAnotherProcess)).menuTitle == "Settings Can't Be Saved")
        #expect(status(configuration: .loading).menuTitle == "Starting…")
        #expect(
            NSImage(systemSymbolName: RuntimeStatusPresentation.pausedMenuBarSymbol, accessibilityDescription: nil)
                != nil
        )
    }
}

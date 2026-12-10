import Testing

@testable import KeyFlowApp

@Suite("Feature requirement banners")
struct FeatureRequirementPresentationTests {
    private func requirement(
        _ section: MainSection,
        engine: KeyboardEngineStatus = .running,
        trackpad: MultitouchProviderStatus = .running,
        screenRecording: Bool = true
    ) -> FeatureRequirement? {
        FeatureRequirementPresentation.requirement(
            for: section,
            engineStatus: engine,
            multitouchStatus: trackpad,
            screenRecordingGranted: screenRecording
        )
    }

    @Test("Healthy input shows no banner on any page")
    func healthy() {
        for section in MainSection.allCases {
            #expect(requirement(section) == nil, "\(section)")
        }
    }

    @Test("Shortcuts explain missing Accessibility, Input Monitoring, and engine failure")
    func shortcutsBanners() {
        #expect(requirement(.shortcuts, engine: .permissionRequired("Accessibility"))?.title == "Shortcuts Are Off")
        #expect(
            requirement(.shortcuts, engine: .permissionRequired("Input Monitoring"))?.title
                == "macOS Is Blocking Shortcuts"
        )
        let failed = requirement(.shortcuts, engine: .failed("Tap rejected."))
        #expect(failed?.message == "Tap rejected.")
        #expect(failed?.action == nil)
        #expect(
            requirement(.shortcuts, engine: .permissionRequired("Accessibility"))?.actionTitle == "Open Permissions")
        #expect(requirement(.gestures, engine: .permissionRequired("Accessibility")) == nil)
    }

    @Test("Every trackpad page reports an unavailable trackpad; other pages do not")
    func trackpadBanners() {
        let trackpadPages: [MainSection] = [.gestures, .soundBar, .windowSwitcher, .customGestures, .calibration]
        for section in MainSection.allCases {
            let banner = requirement(section, trackpad: .unavailable(.defaultDeviceUnavailable))
            #expect((banner?.title == "Trackpad Gestures Are Unavailable") == trackpadPages.contains(section))
        }
    }

    @Test("The switcher offers Screen Recording only when the trackpad works")
    func screenRecordingBanner() {
        let previews = requirement(.windowSwitcher, screenRecording: false)
        #expect(previews?.title == "Window Previews Are Off")
        #expect(previews?.actionTitle == "Grant Access…")
        #expect(requirement(.gestures, screenRecording: false) == nil)
        let trackpadFirst = requirement(.windowSwitcher, trackpad: .failed(.startFailed), screenRecording: false)
        #expect(trackpadFirst?.title == "Trackpad Gestures Are Unavailable")
    }
}

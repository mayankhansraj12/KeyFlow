import AppKit
import Foundation
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
final class InMemoryOnboardingState: OnboardingStateStoring {
    var hasCompleted: Bool

    init(hasCompleted: Bool = false) {
        self.hasCompleted = hasCompleted
    }
}

@MainActor
@Suite("First-run welcome guide", .serialized)
struct OnboardingTests {
    @Test("The guide appears only for an untouched configuration, once it has loaded")
    func policy() {
        #expect(
            OnboardingPolicy.decision(hasCompleted: false, configurationIsReady: false, isUntouchedConfiguration: true)
                == .undecided
        )
        #expect(
            OnboardingPolicy.decision(hasCompleted: false, configurationIsReady: true, isUntouchedConfiguration: true)
                == .present
        )
        #expect(
            OnboardingPolicy.decision(hasCompleted: false, configurationIsReady: true, isUntouchedConfiguration: false)
                == .markCompleted
        )
        #expect(
            OnboardingPolicy.decision(hasCompleted: true, configurationIsReady: true, isUntouchedConfiguration: true)
                == .none
        )
    }

    @Test("Completion persists in the app's own defaults")
    func persistence() throws {
        let suite = "app.keyflow.tests.onboarding.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = UserDefaultsOnboardingState(defaults: defaults)
        #expect(!state.hasCompleted)
        state.hasCompleted = true
        #expect(UserDefaultsOnboardingState(defaults: defaults).hasCompleted)
        #expect(defaults.bool(forKey: UserDefaultsOnboardingState.completedKey))
    }

    @Test("Every step renders, with and without a trackpad and with Accessibility missing")
    func stepsRender() async {
        let ready = await makeRenderModel()
        let missing = await makeRenderModel(
            permissions: ScriptedPermissionService(accessibility: false, postEvent: false),
            runtime: MockRuntimeController()
        )
        for model in [ready, missing] {
            for step in OnboardingView.steps.indices {
                for variant in renderVariants {
                    let size = renderedFittingSize(
                        of: OnboardingView(initialStep: step, finish: {}, addShortcut: {}).environmentObject(model),
                        size: variant.size,
                        appearance: variant.appearance
                    )
                    #expect(size.height > 0)
                }
            }
        }
        #expect(OnboardingView.steps == ["Welcome", "Permissions", "Features"])
    }

    @Test("A fresh install shows the guide in the main window; an existing setup is marked done")
    func mainWindowDecision() async {
        let fresh = await makeRenderModel()
        let freshState = InMemoryOnboardingState()
        let size = renderedFittingSize(
            of: MainWindowView(onboardingState: freshState)
                .environmentObject(fresh)
                .environmentObject(SoftwareUpdateController.unavailable("Tests."))
                .environmentObject(MainWindowNavigator())
                .environmentObject(GestureCalibrationLaunchContext())
                .environmentObject(GestureStudioLaunchContext()),
            size: RenderSizes.minimum
        )
        #expect(size.height > 0)
        #expect(!freshState.hasCompleted)

        let existing = await makeRenderModel()
        existing.addKeyboardMapping()
        let existingState = InMemoryOnboardingState()
        _ = renderedFittingSize(
            of: MainWindowView(onboardingState: existingState)
                .environmentObject(existing)
                .environmentObject(SoftwareUpdateController.unavailable("Tests."))
                .environmentObject(MainWindowNavigator())
                .environmentObject(GestureCalibrationLaunchContext())
                .environmentObject(GestureStudioLaunchContext()),
            size: RenderSizes.minimum
        )
        #expect(existingState.hasCompleted)
    }
}

import Testing

@testable import KeyFlowCore

@Suite("Trigger explainer")
struct TriggerExplainerTests {
    private func rule(
        _ name: String, enabled: Bool = true, app: String = "com.apple.Safari", _ condition: ApplicationCondition? = nil
    ) -> Mapping {
        Mapping(
            name: name, isEnabled: enabled,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: app), applicationCondition: condition)
    }

    private func explain(_ mappings: [Mapping], state: TriggerExplainer.State = .init(), suspended: [String] = [])
        -> [TriggerExplainer.Step]
    {
        var preferences = ApplicationPreferences.default
        preferences.suspendedApplications = suspended
        return TriggerExplainer.explain(
            keyCode: 40, modifiers: [.command, .option],
            configuration: KeyFlowConfiguration(mappings: mappings, applicationPreferences: preferences), state: state)
    }

    @Test("A working shortcut would run, and blocking conditions come first")
    func blockers() {
        #expect(explain([rule("Safari")]) == [.wouldRun("Safari")])
        let state = TriggerExplainer.State(
            accessibilityGranted: false, secureInputOn: true, isPaused: true,
            frontmostBundleIdentifier: "com.example.Game")
        #expect(
            explain([rule("Safari")], state: state, suspended: ["COM.example.game"]) == [
                .accessibilityMissing, .secureInput, .paused, .suspendedInApp, .wouldRun("Safari"),
            ])
        #expect(explain([]) == [.noRule])
        #expect(TriggerExplainer.Step.noRule.isBlocking)
        #expect(!TriggerExplainer.Step.wouldRun("x").isBlocking)
    }

    @Test("Turned-off, invalid, conflicting, wrong-app, and overridden rules are each explained")
    func ruleProblems() {
        #expect(explain([rule("Off", enabled: false)]) == [.disabled("Off")])
        let invalid = explain([rule("Broken", app: "")])
        guard case .invalid("Broken", _)? = invalid.first else {
            Issue.record("Expected an invalid step, got \(invalid)")
            return
        }
        #expect(explain([rule("A"), rule("B")]) == [.conflicting("A"), .conflicting("B")])
        let terminal = ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Terminal"])
        #expect(explain([rule("Terminal", terminal)]) == [.wrongApp("Terminal")])
        #expect(
            explain(
                [rule("Global"), rule("Terminal", terminal)],
                state: .init(frontmostBundleIdentifier: "com.apple.Terminal"))
                == [.overridden("Global", by: "Terminal"), .wouldRun("Terminal")])
    }
}

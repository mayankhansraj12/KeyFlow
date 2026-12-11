import AppKit
import CoreGraphics
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Per-app rules and suspension", .serialized)
struct PerApplicationRulesTests {
    private func key(_ code: CGKeyCode, down: Bool) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
        event.flags = [.maskCommand, .maskAlternate]
        return event
    }

    private func configuration(suspended: [String] = []) -> KeyFlowConfiguration {
        var preferences = ApplicationPreferences.default
        preferences.suspendedApplications = suspended
        return KeyFlowConfiguration(
            mappings: [
                Mapping(
                    name: "Terminal only", isEnabled: true,
                    trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
                    action: .init(kind: .launchApplication, value: "com.apple.Safari"),
                    applicationCondition: ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Terminal"])
                )
            ],
            applicationPreferences: preferences
        )
    }

    @Test("A rule fires only in its app, and a swallowed key stays swallowed across a switch")
    func frontmostRules() throws {
        let engine = KeyboardEngine(
            syntheticMarker: 9_820, onMatch: { _ in }, onStatus: { _ in }, onGestureClick: { _, _ in false })
        engine.update(snapshot: RuntimeSnapshot(configuration: configuration(suspended: ["com.example.Game"])))
        engine.setFrontmostApplication("com.apple.Safari")
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) != nil)
        #expect(engine.setFrontmostApplication("com.apple.terminal") == false)
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) == nil)
        engine.setFrontmostApplication("com.apple.Safari")
        #expect(engine.handle(type: .keyUp, event: try key(40, down: false)) == nil)
        #expect(engine.setFrontmostApplication("com.example.Game"))
        #expect(engine.isSuspendedHere)
        engine.setFrontmostApplication("com.apple.Terminal")
        #expect(!engine.isSuspendedHere)
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) == nil)
        engine.setFrontmostApplication("com.example.Game")
        #expect(engine.handle(type: .keyUp, event: try key(40, down: false)) != nil)
        #expect(engine.handle(type: .keyDown, event: try key(40, down: true)) != nil)
    }

    @Test("The runtime pauses gestures in a suspended app, and the monitor reports app switches")
    func runtimeAndMonitor() {
        let runtime = AppRuntimeController(syntheticMarker: 9_821)
        runtime.update(snapshot: RuntimeSnapshot(configuration: configuration(suspended: ["com.example.Game"])))
        runtime.setFrontmostApplication("com.example.Game")
        #expect(runtime.keyboardEngine.isSuspendedHere)
        runtime.setFrontmostApplication(nil)
        #expect(!runtime.keyboardEngine.isSuspendedHere)

        let center = NotificationCenter()
        var current: String? = "com.apple.Finder"
        let monitor = FrontmostApplicationMonitor(center: center, currentApplication: { current })
        var reported: [String?] = []
        monitor.onChange = { reported.append($0) }
        monitor.start()
        monitor.start()
        current = "com.apple.Terminal"
        monitor.update("com.apple.Terminal")
        monitor.update("com.apple.Terminal")
        monitor.stop()
        #expect(reported == ["com.apple.Finder", "com.apple.Terminal"])
        #expect(monitor.bundleIdentifier == "com.apple.Terminal")
    }

    @Test("The model saves the pause list without duplicates and labels conditions")
    func modelAndLabels() async {
        let model = await makeRenderModel()
        model.setSuspendedApplications(["com.example.Game", "com.example.Remote"])
        #expect(model.applicationPreferences.suspendedApplications.count == 2)
        let label = ApplicationConditionPresentation.label(
            for: ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.example.unknown", "com.example.other"]))
        #expect(label == "Only in com.example.unknown +1")
        #expect(
            ApplicationConditionPresentation.label(for: ApplicationCondition(mode: .exceptIn, bundleIdentifiers: ["x"]))
                == "Not in x")
        #expect(ApplicationConditionPresentation.label(for: nil) == nil)
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Per-app rules rendering", .serialized)
struct PerApplicationRulesRenderTests {
    @Test("The Works in row, app chips, and the pause list render in every variant")
    func renders() async {
        let model = await makeRenderModel()
        model.setSuspendedApplications(["com.example.Game"])
        let rows = [
            nil, ApplicationCondition(mode: .onlyIn, bundleIdentifiers: ["com.apple.Terminal"]),
            ApplicationCondition(mode: .exceptIn, bundleIdentifiers: []),
        ].map { condition in
            SettingsSection { ApplicationConditionRow(condition: condition, onChange: { _ in }) }
        }
        let section = SuspendedApplicationsSection().environmentObject(model)
        for variant in renderVariants {
            for row in rows {
                #expect(renderedFittingSize(of: row, size: variant.size, appearance: variant.appearance).height > 0)
            }
            #expect(renderedFittingSize(of: section, size: variant.size, appearance: variant.appearance).height > 0)
        }
    }

    @Test("The Activity page with the Trigger Inspector renders in every variant")
    func activityRenders() async {
        let model = await makeRenderModel()
        let page = ActivityView().environmentObject(model)
        for variant in renderVariants {
            #expect(renderedFittingSize(of: page, size: variant.size, appearance: variant.appearance).height > 0)
        }
        let steps: [TriggerExplainer.Step] = [
            .accessibilityMissing, .secureInput, .paused, .suspendedInApp, .noRule, .disabled("A"),
            .invalid("A", "why"),
            .conflicting("A"), .wrongApp("A"), .overridden("A", by: "B"), .wouldRun("A"),
        ]
        #expect(Set(steps.map(TriggerInspectorPresentation.title)).count == steps.count)
    }
}

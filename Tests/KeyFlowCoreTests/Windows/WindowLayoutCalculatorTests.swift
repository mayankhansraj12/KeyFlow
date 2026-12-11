import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Window layout calculator")
struct WindowLayoutCalculatorTests {
    private let screens = [
        LayoutRect(x: 0, y: 25, width: 1440, height: 875),
        LayoutRect(x: 0, y: 38, width: 1512, height: 944),
        LayoutRect(x: -1080, y: -400, width: 1080, height: 1920),
        LayoutRect(x: 200, y: -1080, width: 1920, height: 1055),
    ]

    @Test("Every placed layout is whole points, inside the screen, with the requested gap")
    func everyLayoutFits() throws {
        let placed = WindowLayout.allCases.filter { $0.region != nil }
        for screen in screens {
            for gap in [0.0, 8.0] {
                for layout in placed {
                    let frame = try #require(WindowLayoutCalculator.frame(for: layout, visible: screen, gap: gap))
                    #expect(frame.x == frame.x.rounded() && frame.width == frame.width.rounded())
                    #expect(frame.y == frame.y.rounded() && frame.height == frame.height.rounded())
                    #expect(frame.x >= screen.x + gap - 1 && frame.y >= screen.y + gap - 1)
                    #expect(frame.x + frame.width <= screen.x + screen.width - gap + 1)
                    #expect(frame.y + frame.height <= screen.y + screen.height - gap + 1)
                }
            }
        }
    }

    @Test("Halves meet exactly without a gap and leave an equal gap with one")
    func halvesShareEdges() throws {
        let screen = screens[0]
        let left = try #require(WindowLayoutCalculator.frame(for: .leftHalf, visible: screen))
        let right = try #require(WindowLayoutCalculator.frame(for: .rightHalf, visible: screen))
        #expect(left.x + left.width == right.x)
        #expect(left.width + right.width == screen.width)
        let gappedLeft = try #require(WindowLayoutCalculator.frame(for: .leftHalf, visible: screen, gap: 8))
        let gappedRight = try #require(WindowLayoutCalculator.frame(for: .rightHalf, visible: screen, gap: 8))
        #expect(gappedLeft.x - screen.x == 8)
        #expect(gappedRight.x - (gappedLeft.x + gappedLeft.width) == 8)
        #expect(screen.x + screen.width - (gappedRight.x + gappedRight.width) == 8)
        let maximized = try #require(WindowLayoutCalculator.frame(for: .maximize, visible: screen))
        #expect(maximized == screen)
        let thirds = try [WindowLayout.leftThird, .centerThird, .rightThird].map {
            try #require(WindowLayoutCalculator.frame(for: $0, visible: screen))
        }
        #expect(thirds[0].x + thirds[0].width == thirds[1].x && thirds[1].x + thirds[1].width == thirds[2].x)
        #expect(thirds.map(\.width).reduce(0, +) == screen.width)
    }

    @Test("Repeated halves cycle through one half, two thirds, and one third")
    func cycling() throws {
        let screen = LayoutRect(x: 0, y: 0, width: 1200, height: 900)
        let widths = try (0..<4).map {
            try #require(WindowLayoutCalculator.frame(for: .leftHalf, visible: screen, step: $0)).width
        }
        #expect(widths == [600, 800, 400, 600])
        let right = try #require(WindowLayoutCalculator.frame(for: .rightHalf, visible: screen, step: 1))
        #expect(right.x == 400 && right.width == 800)
        let bottom = try #require(WindowLayoutCalculator.frame(for: .bottomHalf, visible: screen, step: 2))
        #expect(bottom.y == 600 && bottom.height == 300)

        var cycle = WindowLayoutCycle()
        #expect(cycle.step(for: .leftHalf, windowID: 1, at: 0) == 0)
        #expect(cycle.step(for: .leftHalf, windowID: 1, at: 1.5) == 1)
        #expect(cycle.step(for: .leftHalf, windowID: 1, at: 3.5) == 2)
        #expect(cycle.step(for: .leftHalf, windowID: 1, at: 5.51) == 0)
        #expect(cycle.step(for: .leftHalf, windowID: 2, at: 5.6) == 0)
        #expect(cycle.step(for: .rightHalf, windowID: 2, at: 5.7) == 0)
        cycle.reset()
        #expect(cycle.step(for: .rightHalf, windowID: 2, at: 5.8) == 0)
    }

    @Test("Center keeps the window's size; display moves keep relative position")
    func centerAndMove() throws {
        let screen = LayoutRect(x: 0, y: 0, width: 1000, height: 800)
        let centered = try #require(
            WindowLayoutCalculator.frame(
                for: .center, visible: screen, current: LayoutRect(x: 10, y: 10, width: 400, height: 300)))
        #expect(centered == LayoutRect(x: 300, y: 250, width: 400, height: 300))
        #expect(WindowLayoutCalculator.frame(for: .center, visible: screen) == nil)
        #expect(WindowLayoutCalculator.frame(for: .restore, visible: screen) == nil)
        let huge = try #require(
            WindowLayoutCalculator.frame(
                for: .center, visible: screen, gap: 10, current: LayoutRect(x: 0, y: 0, width: 5000, height: 5000)))
        #expect(huge.width == 980 && huge.height == 780)

        let target = LayoutRect(x: 1000, y: 0, width: 2000, height: 1600)
        let moved = WindowLayoutCalculator.move(
            LayoutRect(x: 100, y: 100, width: 500, height: 400), from: screen, to: target)
        #expect(moved == LayoutRect(x: 1200, y: 200, width: 1000, height: 800))
    }

    @Test("Screens are found by the window's centre and ordered left to right")
    func screenSelection() {
        let window = LayoutRect(x: -900, y: 100, width: 400, height: 300)
        #expect(WindowLayoutCalculator.screenIndex(for: window, in: screens) == 2)
        let offScreen = LayoutRect(x: 5000, y: 5000, width: 10, height: 10)
        #expect(WindowLayoutCalculator.screenIndex(for: offScreen, in: screens) == 0)
        #expect(WindowLayoutCalculator.screenIndex(for: window, in: []) == nil)
        #expect(WindowLayoutCalculator.displayOrder(screens) == [2, 0, 1, 3])
    }

    @Test("Settings clamp the gap and decode older files with defaults")
    func settings() throws {
        #expect(WindowManagementSettings(gapPoints: 99).gapPoints == 32)
        #expect(WindowManagementSettings(gapPoints: -4).gapPoints == 0)
        let decoded = try JSONDecoder().decode(
            WindowManagementSettings.self, from: Data(#"{"gapPoints":50,"repeatBehavior":"later"}"#.utf8))
        #expect(decoded == WindowManagementSettings(gapPoints: 32, repeatBehavior: .cycleSizes))
        #expect(WindowLayout.allCases.allSatisfy { !$0.displayName.isEmpty })
        #expect(WindowRepeatBehavior.allCases.allSatisfy { !$0.displayName.isEmpty })
    }
}

@Suite("Recommended window shortcuts")
struct RecommendedWindowShortcutsTests {
    @Test("Free keys are added, matching ones are already set, and used keys are left alone")
    func outcomes() {
        let entries = RecommendedWindowShortcuts.entries
        #expect(entries.count == 11)
        #expect(Set(entries.map(\.keyCode)).count == entries.count)
        let existingLayout = RecommendedWindowShortcuts.mapping(for: entries[0])
        let other = Mapping(
            name: "Open Safari", isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: entries[1].keyCode, modifiers: [.control, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"))
        let results = RecommendedWindowShortcuts.outcomes(for: [existingLayout, other])
        #expect(results[0].outcome == .alreadySet)
        #expect(results[1].outcome == .conflict("Open Safari"))
        #expect(results.dropFirst(2).allSatisfy { $0.outcome == .willAdd })
        #expect(MappingValidator.validate(existingLayout).isEmpty)
        #expect(existingLayout.name == "Move Window: Left Half")
    }
}

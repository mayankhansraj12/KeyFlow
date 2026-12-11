import AppKit
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Calibration and Custom Gestures pages", .serialized)
struct CalibrationAndCustomGesturesRenderTests {
    private func render(_ view: some View, model: AppModel) -> NSSize {
        renderedFittingSize(
            of:
                view
                .environmentObject(model)
                .environmentObject(GestureCalibrationLaunchContext())
                .environmentObject(GestureStudioLaunchContext()),
            size: RenderSizes.minimum
        )
    }

    @Test("Both pages render with nothing set up, paused, and in dark appearance")
    func pagesRender() async {
        let model = await makeRenderModel()
        for page in [AnyView(GestureCalibrationSettingsView()), AnyView(CustomGesturesSettingsView())] {
            #expect(render(page, model: model).height > 0)
            for variant in renderVariants {
                let size = renderedFittingSize(
                    of:
                        page
                        .environmentObject(model)
                        .environmentObject(GestureCalibrationLaunchContext())
                        .environmentObject(GestureStudioLaunchContext()),
                    size: variant.size,
                    appearance: variant.appearance
                )
                #expect(size.width > 0)
            }
        }
        model.setPaused(true)
        #expect(render(GestureCalibrationSettingsView(), model: model).height > 0)
    }

    @Test("The default calibration status reads as KeyFlow defaults and cannot be reset")
    func calibrationStatus() {
        let status = GestureCalibrationStatus(profile: nil, systemVersion: .current)
        #expect(status.summary == "Using KeyFlow defaults")
        #expect(!status.canReset)
        #expect(status.reviewNote == nil)
    }

    @MainActor
    @Test("Studio launch requests carry the section and gesture")
    func studioLaunchRequests() {
        let launch = GestureStudioLaunchContext()
        let firstRequest = launch.requestID
        let gestureID = UUID()
        launch.request(.library, gestureID: gestureID)
        #expect(launch.requestedSection == .library)
        #expect(launch.requestedGestureID == gestureID)
        #expect(launch.requestID != firstRequest)
        launch.request(.creator)
        #expect(launch.requestedGestureID == nil)
        #expect(
            GestureStudioSection.allCases.map(\.title) == [
                "Live Touch", "My Gestures", "New Gesture", "New Sequence", "Test Lab",
            ])
    }
}

import AppKit
import SwiftUI

@main
struct KeyFlowApp: App {
    @NSApplicationDelegateAdaptor(KeyFlowApplicationDelegate.self) private var applicationDelegate
    @StateObject private var gestureCalibrationLaunch = GestureCalibrationLaunchContext()
    @StateObject private var navigator = MainWindowNavigator()
    @StateObject private var studioLaunch = GestureStudioLaunchContext()

    var body: some Scene {
        Window("KeyFlow", id: KeyFlowWindowID.main) {
            MainWindowView()
                .environmentObject(applicationDelegate.model)
                .environmentObject(applicationDelegate.softwareUpdate)
                .environmentObject(navigator)
                .environmentObject(gestureCalibrationLaunch)
                .environmentObject(studioLaunch)
                .environment(\.secureInputMonitor, applicationDelegate.secureInput)
                .environment(\.launchHealth, applicationDelegate.launchHealth)
                .environment(\.frontmostApplication, applicationDelegate.frontmostApplication)
                .environment(\.hyperKeyRemapper, applicationDelegate.hyperKey)
                .environment(\.whatsNew, applicationDelegate.whatsNew)
                .keyFlowWindow(.main, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 1000, height: 680)
        .commands {
            KeyFlowCommands(
                model: applicationDelegate.model,
                navigator: navigator,
                updates: applicationDelegate.softwareUpdate
            )
        }

        Window("Trackpad Calibration", id: KeyFlowWindowID.calibration) {
            GestureCalibrationWindow(
                appModel: applicationDelegate.model,
                mode: gestureCalibrationLaunch.requestedMode
            )
            .id(gestureCalibrationLaunch.requestID)
            .keyFlowWindow(.auxiliary, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 760, height: 600)

        Window("Gesture Studio", id: KeyFlowWindowID.gestureStudio) {
            GestureStudioWindow(appModel: applicationDelegate.model, launch: studioLaunch)
                .environmentObject(applicationDelegate.model)
                .environmentObject(gestureCalibrationLaunch)
                .keyFlowWindow(.auxiliary, alerts: applicationDelegate.windowAlerts)
        }
        .defaultSize(width: 920, height: 640)

        MenuBarExtra {
            KeyFlowMenu(
                model: applicationDelegate.model,
                updates: applicationDelegate.softwareUpdate,
                navigator: navigator,
                whatsNew: applicationDelegate.whatsNew
            )
        } label: {
            KeyFlowMenuBarLabel(model: applicationDelegate.model)
        }
    }
}

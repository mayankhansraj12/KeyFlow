import KeyFlowCore
import SwiftUI

/// Screenshots: the two capture gestures and where an additional copy is saved.
struct ScreenshotSavingSection: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var storage: ScreenshotStorageSettings { model.gestureSettings.screenshotStorage }

    var body: some View {
        SettingsSection("Screenshots", footer: "macOS always saves screenshots where it normally does.") {
            DiscreteGestureRow(feature: .screenshot)
            DiscreteGestureRow(feature: .customScreenshot)
            SettingsValueRow(
                title: "macOS saves to",
                systemImage: "macwindow",
                value: model.macOSScreenshotDestinationDescription
            )
            SettingsToggleRow(
                title: "Additional copy",
                detail: "Also save each screenshot as a PNG file.",
                systemImage: "doc.on.doc",
                isOn: Binding(
                    get: { storage.saveAdditionalCopy },
                    set: { model.setAdditionalScreenshotCopyEnabled($0) }
                )
            )
            if storage.saveAdditionalCopy {
                SettingsRow("Copy location", detail: model.screenshotStorageStatusDescription, systemImage: "folder") {
                    HStack(spacing: KFSpacing.s) {
                        Picker(
                            "Copy location",
                            selection: Binding(
                                get: { storage.mode },
                                set: { model.setScreenshotStorageMode($0) }
                            )
                        ) {
                            ForEach(ScreenshotStorageMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: KFLayout.segmentedMaxWidth)
                        if storage.mode == .customFolder {
                            Button("Choose Folder…") { model.chooseScreenshotFolder() }
                        }
                    }
                }
            }
        }
        .animation(KFMotion.animation(reduceMotion: reduceMotion), value: storage.saveAdditionalCopy)
    }
}

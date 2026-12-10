import AppKit
import KeyFlowCore
import SwiftUI

/// Sound Bar: the on-screen indicator shown while a gesture changes the volume,
/// with a live preview of the real renderer.
struct SoundBarSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isCustomColorPresented = false
    @State private var confirmsRestore = false
    /// Preview-only level; full by default so clipping problems stay visible.
    @State private var previewLevel = 1.0

    private var appearance: OverlayAppearancePreferences {
        model.gestureSettings.volumePreferences.hudAppearance
    }

    var body: some View {
        SettingsPage("Sound Bar", intro: "The Sound Bar appears while you change the volume with a gesture.") {
            PreviewStage {
                SoundBarPreview(
                    level: previewLevel,
                    appearance: appearance,
                    percentageAlignment: model.gestureSettings.volumePreferences.percentageAlignment
                )
                .frame(
                    width: SystemVolumeHUDLayout.preferredSize.width,
                    height: SystemVolumeHUDLayout.preferredSize.height
                )
                .accessibilityLabel("Sound Bar preview at \(Int((previewLevel * 100).rounded())) percent")
            } accessory: {
                Text("Level").font(.kfRowDetail).foregroundStyle(.secondary)
                Slider(value: $previewLevel, in: 0...1)
                    .frame(width: KFLayout.sliderWidth)
                    .accessibilityLabel("Preview level")
                Spacer()
                Button("Show on Screen") { model.previewVolumeHUD() }
            }
            SettingsSection("Appearance", footer: "Styles only the Sound Bar, not the Window Switcher.") {
                OverlayAppearanceEditor(
                    appearance: appearanceBinding,
                    allowsCustomAccent: true,
                    onPickCustomAccent: { isCustomColorPresented = true }
                )
            }
            SettingsSection("Percentage") {
                SettingsPickerRow(
                    title: "Alignment",
                    detail: "Where the volume percentage sits in the Sound Bar.",
                    style: .segmented,
                    selection: Binding(
                        get: { model.gestureSettings.volumePreferences.percentageAlignment },
                        set: { model.setVolumeHUDPercentageAlignment($0) }
                    )
                ) {
                    ForEach(SoundBarPercentageAlignment.allCases) { Text($0.displayName).tag($0) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Restore Defaults") { confirmsRestore = true }
                    .disabled(appearance == .default)
            }
        }
        .confirmationDialog(
            "Restore the Sound Bar's default appearance?",
            isPresented: $confirmsRestore,
            titleVisibility: .visible
        ) {
            Button("Restore Defaults", role: .destructive) { model.resetVolumeHUDAppearance() }
        }
        .sheet(isPresented: $isCustomColorPresented) {
            HueColorPickerSheet(
                initialColor: appearance.appKitAccentColor,
                appearance: appearance.appKitAppearance ?? NSApp.effectiveAppearance
            ) { color in
                model.updateVolumeHUDAppearance { $0.customAccentColor = color }
            }
        }
    }

    private var appearanceBinding: Binding<OverlayAppearancePreferences> {
        Binding(
            get: { appearance },
            set: { value in model.updateVolumeHUDAppearance { $0 = value } }
        )
    }
}
